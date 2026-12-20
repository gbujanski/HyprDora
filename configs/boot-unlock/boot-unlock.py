#!/usr/bin/python3 -I
"""Unlocks the system disk through the TPM with the account's password, then logs in by itself.

Usage: boot-unlock COMMAND, run as root through pkexec by the shell's account settings:
    enable           {"disk": passphrase, "password": account password}
    disable          {"password": ..., "disk": new passphrase}
    recovery-key     {"password": ...}
    rebind           {"recoveryKey": ..., "password": ...}
    change-password  {"current": ..., "new": ...}, after passwd has changed it
or, run by PAM when SDDM logs in by itself:
    login
or, run by the package's removal:
    release
or, run by the package's update:
    refresh          SDDM's autologin as this version writes it, when it is on
or, run by hyprdora's rollback, on the system about to take the running one's place:
    restored DIRECTORY
or, run by offline-update around a firmware update that changes Secure Boot's keys or revocations:
    firmware-ready   nothing on stdin: whether a binding can be predicted, "off" when it is off
    firmware-check   {"password": ...}, before fwupd writes anything
    firmware-bind    {"password": ...}, after it has, before the restart
or, run at start by hyprdora-boot-unlock-settle.service after such a restart:
    settle

The request is one line of JSON on stdin, so no password is in the arguments. The answer is JSON lines on
stdout: {"recoveryKey": ...}, a key that counts only once {"result": "done"} follows; {"leftover": true}
before that "done" when an earlier passphrase or key could not be removed and still opens the disk; or {"result": "wrong",
"field": "disk" | "password" | "recoveryKey" | "pin"}, or {"result": "failed", "message": ...}, or {"result": "off"}.

The TPM keeps the disk's key sealed to PCR 7, the Secure Boot state, and gives it out only with a PIN, which
is the account's password, so one password typed at start opens the disk, the session and the keyring:
systemd-cryptsetup keeps the PIN in root's kernel keyring as luks2-pin, pam_systemd_loadkey hands it to
SDDM's autologin, pam_unix checks it is the account's password, and pam_gnome_keyring opens the keyring with
it. The disk's other passphrases are removed; a recovery key, shown once, opens it when the TPM refuses.

Every command adds the new ways into the disk beside the old ones, tries them, and removes the old ones last,
once nothing else can fail. Until then whatever opened the disk still does, so a failure is undone by
removing what was added, and a power cut at any moment leaves a disk that opens. Only a TPM binding cannot
wait beside its successor: systemd-cryptenroll replaces one to the same PCRs itself, the new one first.

A PIN reaches systemd-cryptenroll only through its PIN and NEWPIN variables, which it has no other way to
take without a terminal; a root process's environment is readable by root alone. Each PIN is checked first
with cryptsetup, which gives up after one wrong try, where systemd-cryptenroll would ask again and wait.

A firmware update that writes Secure Boot's variables changes PCR 7 at the next start, where the TPM would
refuse. Before the restart, PCR 7 as that start will measure it is worked out from the firmware's own log of
this start, with each variable's measurement made again from what it holds now, and a second binding is
added to that value beside the first. The log must give the TPM's PCR 7 and each variable's measurement as
the firmware made it, or nothing is bound and offline-update leaves those updates for later. Nothing of the
value comes from the caller. The first start after it keeps the binding that matches and removes the other.
"""

import contextlib
import ctypes
import errno
import hashlib
import json
import os
import pwd
import re
import secrets
import socket
import struct
import subprocess
import sys
import uuid

CRYPTTAB = "/etc/crypttab"
PAM = "/etc/pam.d/sddm-autologin"
GREETER_PAM = "/etc/pam.d/sddm-greeter"
AUTOLOGIN = "/etc/sddm.conf.d/zz-hyprdora-boot-unlock.conf"
SDDM_DROPIN = "/etc/systemd/system/sddm.service.d/hyprdora-boot-unlock.conf"
# The journal entry that says how the disk was opened at start, for the shell.
MESSAGE_ID = "742a13f111d145a0ba21c36352987ea6"
SESSION = "hyprdora.desktop"
PROGRAM = "/usr/libexec/hyprdora/boot-unlock"
# The names under which systemd-cryptsetup keeps the PIN after unlocking with a TPM token, and a passphrase
# or recovery key; neither is a secret itself.
PIN_KEY = "luks2-pin"
PASSPHRASE_KEY = "cryptsetup"  # noqa: S105
KEY_SPEC_USER_KEYRING = -4
# The files turning it on and off changes.
FILES = (CRYPTTAB, PAM, GREETER_PAM, AUTOLOGIN, SDDM_DROPIN)
# The kinds of key slots: the types of systemd-cryptenroll's tokens, and a passphrase, which has no token.
TPM_SLOT = "systemd-tpm2"
RECOVERY_SLOT = "systemd-recovery"
PASSWORD_SLOT = "password"  # noqa: S105
# Whether rebuild_initramfs has begun, so a failure after it has the images to write again.
images_changed = False
# The firmware's log of what it measured at this start, PCR 7's value now, and the variables as they are.
EVENT_LOG = "/sys/kernel/security/tpm0/binary_bios_measurements"
PCR7 = "/sys/class/tpm/tpm0/pcr-sha256/7"
EFIVARS = "/sys/firmware/efi/efivars"
# The bindings before and after a firmware update, until the start after it settles which one stays.
FIRMWARE_STATE = "/var/lib/hyprdora/boot-unlock-firmware.json"
# The TCG's event types: a Secure Boot variable as the firmware found it, and a key it verified a program with.
EV_EFI_VARIABLE_DRIVER_CONFIG = 0x80000001
EV_EFI_VARIABLE_AUTHORITY = 0x800000E0
TPM_ALG_SHA256 = 0x000B

PAM_BEGIN = (
    "# hyprdora boot-unlock: the password typed at start, checked as the account's"
)
PAM_END = "# hyprdora boot-unlock end"
PAM_PERMIT = "auth       required    pam_permit.so"
PAM_LINES = [
    PAM_BEGIN,
    # The account step then makes the user's file of wrong passwords, which only root can: without it the lock
    # screen, run as the user, counts none until sudo or polkit has made one.
    "auth       required    pam_faillock.so preauth silent",
    f"auth       required    pam_systemd_loadkey.so keyname={PIN_KEY}",
    # The PIN leaves root's keyring at once: SDDM's greeter shares that keyring and could read it.
    f"auth       optional    pam_exec.so quiet {PROGRAM} login",
    "auth       required    pam_unix.so use_first_pass",
    "-auth      optional    pam_gnome_keyring.so",
    PAM_END,
]

GREETER_BEGIN = "# hyprdora boot-unlock: a keyring of its own, not root's, which SDDM shares for the autologin"
GREETER_LINES = [
    GREETER_BEGIN,
    "session    required    pam_keyinit.so force revoke",
    PAM_END,
]

# systemd's recovery keys: eight groups of eight modhex characters.
RECOVERY_KEY = re.compile(r"[cbdefghijklnrtuv]{8}(-[cbdefghijklnrtuv]{8}){7}")


class Failure(Exception):
    """A step that failed, with its reason for the log."""


class Wrong(Exception):
    """A secret that was not right: the field it came from."""


def run(command, stdin=None, env=None):
    """Runs a command and returns its standard output.

    Args:
        command: the argument list.
        stdin: text for its standard input, such as a passphrase.
        env: variables to add, such as NEWPIN.

    Returns:
        str: what it printed.

    Raises:
        Failure: with the last line of its error output, when it fails; never its standard output, which
        may hold a recovery key.
    """
    try:
        result = subprocess.run(
            command,
            input=stdin,
            check=False,
            capture_output=True,
            text=True,
            env={**os.environ, **(env or {})},
            # systemd-cryptenroll asks for a PIN the TPM refused through the password agents, which nobody
            # answers here; a TPM's work takes seconds. Not dracut, which a slow computer may need longer for.
            timeout=300 if command[0] in ("systemd-cryptenroll", "cryptsetup") else None,
        )
    except subprocess.TimeoutExpired:
        raise Failure(f"{command[0]} did not finish") from None
    if result.returncode != 0:
        lines = [line.strip() for line in result.stderr.splitlines() if line.strip()]
        raise Failure(lines[-1] if lines else f"{command[0]} failed")
    return result.stdout


def system_disk():
    """Finds the encrypted partition the root file system is on, from its line in crypttab.

    Returns:
        (name, device): the mapping's name, such as luks-1234, and the partition, such as
        /dev/disk/by-uuid/1234.
    """
    source = run(
        ["findmnt", "--noheadings", "--nofsroot", "--output", "SOURCE", "/"]
    ).strip()
    name = os.path.basename(source)
    for line in read_lines(CRYPTTAB):
        fields = line.split()
        if len(fields) >= 2 and fields[0] == name:
            device = fields[1]
            if device.startswith("UUID="):
                device = "/dev/disk/by-uuid/" + device[len("UUID=") :]
            if run(["cryptsetup", "luksDump", "--dump-json-metadata", device]):
                return name, device
    raise Failure("the root file system is not on a disk in crypttab")


def check_not_replaced():
    """Refuses to turn it on or off between a rollback and its restart: the system that starts next has been
    made to agree with the disk already, and would no longer.

    Raises:
        Failure: when the running system is the one hyprdora's rollback has put aside.
    """
    subvolume = run(["findmnt", "--noheadings", "--output", "FSROOT", "/"]).strip()
    if subvolume.startswith("/root.replaced-"):
        raise Failure("restart first, to finish the return to a snapshot")


def read_lines(path):
    """Returns a file's lines without their line breaks, or none if it is missing."""
    try:
        with open(path) as f:
            return f.read().splitlines()
    except FileNotFoundError:
        return []


def write_file(path, lines, mode=0o644):
    """Writes a file whole, through a new file renamed over the old one, so it is never half written."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    temporary = path + ".hyprdora-new"
    with open(
        os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode), "w"
    ) as f:
        f.write("\n".join(lines) + "\n")
    os.chmod(temporary, mode)
    os.replace(temporary, path)


def read_file(path):
    """Returns a file's lines and mode, for restore_file, or None if it is missing."""
    try:
        return read_lines(path), os.stat(path).st_mode & 0o7777
    except FileNotFoundError:
        return None


def restore_file(path, was):
    """Puts a file back as read_file found it."""
    if was is None:
        remove_file(path)
    else:
        write_file(path, *was)


def remove_file(path):
    """Removes a file if it is there."""
    try:
        os.remove(path)
    except FileNotFoundError:
        pass


def key_slots(device):
    """Reads the disk's key slots. A slot's number is given again once the slot is gone, so two readings are
    compared by their items, which hold the slot's random salt too.

    Returns:
        dict: for each slot's number, (kind, token, salt): the type of its token, such as TPM_SLOT, and the
        token's number, or PASSWORD_SLOT and None for a passphrase, which has none.
    """
    header = json.loads(run(["cryptsetup", "luksDump", "--dump-json-metadata", device]))
    tokens = {
        slot: (about["type"], token)
        for token, about in header["tokens"].items()
        for slot in about["keyslots"]
    }
    return {
        slot: (
            *tokens.get(slot, (PASSWORD_SLOT, None)),
            about.get("kdf", {}).get("salt"),
        )
        for slot, about in header["keyslots"].items()
    }


def wipe_slots(device, slots):
    """Removes key slots, given as key_slots's items; systemd-cryptenroll never removes the last one."""
    if slots:
        numbers = ",".join(number for number, _ in slots)
        run(["systemd-cryptenroll", f"--wipe-slot={numbers}", device])


@contextlib.contextmanager
def replacing(device, kinds):
    """Replaces the disk's slots of some kinds with those the block adds, and removes them as the last step.
    A failure, in the block or before the first of them is removed, is undone by put_back. Once one is
    removed, or may be, there is no way back, so the change counts as done: the rest are tried once more,
    and the answer says when one is left, as it still opens the disk.

    Args:
        device: the encrypted partition.
        kinds: the kinds of slots, as key_slots names them, that the new ones replace.

    Raises:
        Failure: the block's, or the removal's, with what could not be put back.
    """
    global images_changed
    images_changed = False
    before = key_slots(device)
    files = {path: read_file(path) for path in FILES}
    old = set()
    try:
        yield
        old = {
            slot
            for slot in before.items() & key_slots(device).items()
            if slot[1][0] in kinds
        }
        wipe_slots(device, old)
    except (Failure, Wrong, OSError) as error:
        # Empty until the removal begins.
        if old and slots_left(device, old) != old:
            with contextlib.suppress(Failure):
                wipe_slots(device, slots_left(device, old))
            if slots_left(device, old) != set():
                answer(leftover=True)
            return
        left = put_back(device, before, files)
        # A secret the block found wrong is one it has just set, not one the user typed.
        reason = (
            "a new key does not open the disk" if isinstance(error, Wrong) else error
        )
        raise Failure("; not undone: ".join([str(reason), *left])) from error


def slots_left(device, slots):
    """Returns which of these key slots are still there, or None when the disk does not say."""
    try:
        return slots & key_slots(device).items()
    except Failure:
        return None


def put_back(device, before, files):
    """Undoes what a failed change did, each step whether or not another fails: the files as they were, the
    slots it added removed, and the start images written again if it began to. With a slot from before gone,
    the added ones stay, as one of them has taken its place.

    Args:
        device: the encrypted partition.
        before: key_slots before the change.
        files: read_file of each of FILES before the change.

    Returns:
        list: the reasons of the steps that failed.
    """
    changed = [path for path, was in files.items() if read_file(path) != was]
    steps = [lambda path=path: restore_file(path, files[path]) for path in changed]
    if changed:
        steps.append(lambda: run(["systemctl", "daemon-reload"]))
    steps.append(lambda: wipe_added(device, before))
    if images_changed:
        steps.append(rebuild_initramfs)
    left = []
    for step in steps:
        try:
            step()
        except (Failure, OSError) as error:
            left.append(str(error))
    return left


def check_passphrase(device, passphrase, field):
    """Checks that a passphrase or recovery key opens the disk, with one try.

    Raises:
        Wrong: with the field, when it does not.
    """
    try:
        run(
            [
                "cryptsetup",
                "open",
                "--test-passphrase",
                "--tries",
                "1",
                "--key-file",
                "-",
                device,
            ],
            stdin=passphrase,
        )
    except Failure as error:
        raise Wrong(field) from error


def check_pin(device, pin, token=None):
    """Checks that the TPM gives the disk's key for this PIN, with one try, which its lockout counts.

    Args:
        device: the encrypted partition.
        pin: the PIN.
        token: the number of the binding to try, or None for any.

    Raises:
        Wrong: "pin", when it does not: the TPM refuses since the firmware or Secure Boot changed, or the
        password changed without it.
    """
    which = ["--token-type", TPM_SLOT] if token is None else ["--token-id", token]
    try:
        run(
            [
                "cryptsetup",
                "open",
                "--test-passphrase",
                "--token-only",
                *which,
                "--tries",
                "1",
                device,
            ],
            stdin=pin,
        )
    except Failure as error:
        raise Wrong("pin") from error


def is_password(user, password):
    """Tells whether a password is the account's own, through pam_unix's own checker, which SELinux lets
    SDDM run where it may not read /etc/shadow.

    Args:
        user: the login.
        password: the password to check.

    Returns:
        bool: False also for a locked account or one without a password.
    """
    result = subprocess.run(
        ["/usr/sbin/unix_chkpwd", user, "nonull"],
        input=password.encode() + b"\0",
        check=False,
        capture_output=True,
    )
    return result.returncode == 0


def check_password(user, password):
    """Raises Wrong for the password field unless it is the account's."""
    if not is_password(user, password):
        raise Wrong("password")


def wipe_added(device, before):
    """Removes the slots added since key_slots gave before, unless one from then is gone."""
    now = key_slots(device)
    if before.items() <= now.items():
        wipe_slots(device, now.items() - before.items())


def enroll_tpm(device, unlock, pin, pcr7=None):
    """Binds the disk's key to the TPM with a PIN and tries it, beside any earlier binding, which stays.

    Args:
        device: the encrypted partition.
        unlock: ("key", passphrase or recovery key) or ("pin", the current PIN).
        pin: the new PIN.
        pcr7: PCR 7's value at a later start, in hex, to bind to rather than its value now. Such a binding
            cannot be tried before that start.

    Returns:
        the new slot, as one of key_slots's items.
    """
    before = key_slots(device)
    command = [
        "systemd-cryptenroll",
        "--tpm2-device=auto",
        "--tpm2-with-pin=yes",
        "--tpm2-pcrs=7" if pcr7 is None else f"--tpm2-pcrs=7:sha256={pcr7}",
    ]
    cryptenroll(command, device, unlock, {"NEWPIN": pin})
    for slot in key_slots(device).items() - before.items():
        kind, token, _ = slot[1]
        if kind == TPM_SLOT:
            if pcr7 is None:
                check_pin(device, pin, token)
            return slot
    raise Failure("systemd-cryptenroll added no TPM slot")


def rebind_tpm(device, unlock, pin):
    """Binds the TPM with a new PIN in place of every earlier binding; arguments as for enroll_tpm. There is
    nothing to undo: a failure leaves the earlier binding or the new one, and the recovery key."""
    before = key_slots(device)
    enroll_tpm(device, unlock, pin)
    still = before.items() & key_slots(device).items()
    wipe_slots(device, [slot for slot in still if slot[1][0] == TPM_SLOT])


def cryptenroll(command, device, unlock, env):
    """Runs systemd-cryptenroll, unlocked by a passphrase on stdin or the TPM with its PIN.

    Returns:
        str: what it printed on stdout.
    """
    kind, secret = unlock
    if kind == "key":
        return run(
            [*command, "--unlock-key-file=/dev/stdin", device], stdin=secret, env=env
        )
    return run(
        [*command, "--unlock-tpm2-device=auto", device],
        stdin="",
        env={**env, "PIN": secret},
    )


def new_recovery_key(device, unlock):
    """Makes a recovery key, beside an earlier one, and tries it.

    Args:
        device: the encrypted partition.
        unlock: as for enroll_tpm.

    Returns:
        str: the new key.
    """
    command = ["systemd-cryptenroll", "--recovery-key"]
    output = cryptenroll(command, device, unlock, {})
    match = RECOVERY_KEY.search(output)
    if not match:
        raise Failure("no recovery key in systemd-cryptenroll's output")
    key = match.group(0)
    check_passphrase(device, key, "recoveryKey")
    return key


def set_crypttab(name, on):
    """Adds or removes tpm2-device=auto for the disk in crypttab, so the boot asks the TPM first, and
    tries=0, so it asks again until the disk opens. Out of the default three tries, a TPM that refuses
    takes one and the password offered again as a passphrase another, which would leave one for the
    recovery key, a mistake in it ending the start in an emergency shell that a locked root cannot use."""
    lines = []
    for line in read_lines(CRYPTTAB):
        fields = line.split()
        if len(fields) >= 2 and fields[0] == name:
            while len(fields) < 4:
                fields.append("none")
            options = [
                o
                for o in fields[3].split(",")
                if o not in ("none", "")
                and not o.startswith(("tpm2-device=", "tries="))
            ]
            if on:
                options += ["tpm2-device=auto", "tries=0"]
            fields[3] = ",".join(options) or "none"
            line = " ".join(fields)
        lines.append(line)
    write_file(CRYPTTAB, lines, 0o600)


def set_pam(on, check=False):
    """Puts the boot password's lines in place of pam_permit in SDDM's autologin, or takes them out.

    Args:
        on: whether they go in.
        check: only check that they could, writing nothing.

    Raises:
        Failure: when the file has no single pam_permit line to replace, as after a change by hand.
    """
    was = read_lines(PAM)
    lines = list(was)
    if PAM_BEGIN in lines and PAM_END in lines:
        start, end = lines.index(PAM_BEGIN), lines.index(PAM_END)
        lines[start : end + 1] = [PAM_PERMIT]
    permits = [i for i, line in enumerate(lines) if line.split() == PAM_PERMIT.split()]
    if (on or check) and len(permits) != 1:
        raise Failure(f"{PAM} is not as Fedora's sddm package has it")
    if check:
        return
    if on:
        lines[permits[0] : permits[0] + 1] = PAM_LINES
    if lines != was:
        write_file(PAM, lines)


def set_greeter(on, check=False):
    """Gives SDDM's greeter a keyring of its own, ahead of its session modules, or takes that out. SDDM
    shares root's keyring for the autologin to read the password typed at start, and the greeter, run by
    SDDM, would share it too: what root keeps there later, such as another disk's passphrase, it could read.

    Args:
        on: whether the lines go in.
        check: only check that they could, writing nothing.

    Raises:
        Failure: when the file has no session module, as after a change by hand.
    """
    was = read_lines(GREETER_PAM)
    lines = list(was)
    if GREETER_BEGIN in lines and PAM_END in lines:
        start, end = lines.index(GREETER_BEGIN), lines.index(PAM_END)
        del lines[start : end + 1]
    sessions = [i for i, line in enumerate(lines) if line.split()[:1] == ["session"]]
    if (on or check) and not sessions:
        raise Failure(f"{GREETER_PAM} is not as Fedora's sddm package has it")
    if check:
        return
    if on:
        lines[sessions[0] : sessions[0]] = GREETER_LINES
    if lines != was:
        write_file(GREETER_PAM, lines)


def set_autologin(user):
    """Has SDDM log the user in by itself at start, sharing root's kernel keyring; None turns it off."""
    if user is None:
        remove_file(AUTOLOGIN)
        remove_file(SDDM_DROPIN)
    else:
        write_file(
            AUTOLOGIN,
            [
                f"# Written by {PROGRAM}: the password typed at start logs in.",
                "[Autologin]",
                f"User={user}",
                f"Session={SESSION}",
                "Relogin=false",
            ],
        )
        write_file(
            SDDM_DROPIN,
            [
                f"# Written by {PROGRAM}: pam_systemd_loadkey reads root's keyring.",
                "[Service]",
                "KeyringMode=shared",
            ],
        )


def owner():
    """Returns the login of the account the disk unlocks for, or "" when it is off."""
    for line in read_lines(AUTOLOGIN):
        if line.startswith("User="):
            return line[len("User=") :]
    return ""


def rebuild_initramfs():
    """Writes every kernel's initramfs again, as it carries crypttab: an older kernel would ask for a
    passphrase that is gone."""
    global images_changed
    images_changed = True
    run(["dracut", "--force", "--regenerate-all"])


def answer(**fields):
    """Prints one line of JSON for the shell."""
    print(json.dumps(fields), flush=True)


def protect_tpm():
    """Sets how the TPM answers guessing, once: 32 wrong passwords lock it, and one is forgotten every ten
    minutes. Its lockout password, empty as it comes, then gets a random value kept nowhere, so nothing on
    the computer, a live system started on it included, can clear the count; only clearing the TPM in the
    firmware can, which also clears the disk's key. A TPM whose lockout password is already set, by an
    earlier start of this or by its owner, is left as it is."""
    state = run(["tpm2_getcap", "properties-variable"])
    match = re.search(r"lockoutAuthSet:\s*(\d)", state)
    if not match:
        raise Failure("tpm2_getcap does not say whether the lockout password is set")
    if match.group(1) != "0":
        return
    run(
        [
            "tpm2_dictionarylockout",
            "--setup-parameters",
            "--max-tries=32",
            "--recovery-time=600",
            "--lockout-recovery-time=86400",
        ]
    )
    # file:- reads it from standard input, out of the arguments other programs see. A TPM takes at most 32
    # bytes, its hash's size: 32 characters of 6 random bits each.
    run(
        ["tpm2_changeauth", "--object-context=lockout", "file:-"],
        stdin=secrets.token_urlsafe(24),
    )


def enable(user, request, name, device):
    """Turns it on: the TPM with the password, a recovery key and the autologin, in place of the installer's
    passphrase and any recovery key or TPM binding there was."""
    if owner() not in ("", user):
        raise Failure("it is on for another account")
    disk, password = request["disk"], request["password"]
    check_passphrase(device, disk, "disk")
    check_password(user, password)
    set_pam(False, check=True)
    set_greeter(False, check=True)
    protect_tpm()
    with replacing(device, (PASSWORD_SLOT, RECOVERY_SLOT, TPM_SLOT)):
        enroll_tpm(device, ("key", disk), password)
        key = new_recovery_key(device, ("key", disk))
        set_crypttab(name, True)
        rebuild_initramfs()
        set_greeter(True)
        set_pam(True)
        # Last of the files, as it says that it is on.
        set_autologin(user)
        run(["systemctl", "daemon-reload"])
        # Before the old ways in go: with the shell gone, nobody would see the key, and it is undone.
        answer(recoveryKey=key)
    note_start("tpm")


def disable(user, request, name, device):
    """Turns it off: a new passphrase in place of the TPM and the recovery key, and the login screen at
    start again. The recovery key opens the disk when the TPM no longer takes the password."""
    password, disk = request["password"], request["disk"]
    check_password(user, password)
    if "recoveryKey" in request:
        key = recovery_key_from(request)
        check_passphrase(device, key, "recoveryKey")
        unlock = ("key", key)
    else:
        check_pin(device, password)
        unlock = ("pin", password)
    with replacing(device, (RECOVERY_SLOT, TPM_SLOT)):
        command = ["systemd-cryptenroll", "--password"]
        cryptenroll(command, device, unlock, {"NEWPASSWORD": disk})
        check_passphrase(device, disk, "disk")
        set_crypttab(name, False)
        rebuild_initramfs()
        release()
        run(["systemctl", "daemon-reload"])


def release():
    """Takes the autologin and its PAM lines out, which also run this program: on turning it off, and when
    the package is removed. The disk is then left as it is, since without its passphrase nothing else could
    open it: systemd alone still asks the TPM, with the password of that moment, or the recovery key."""
    try:
        set_autologin(None)
    finally:
        set_pam(False)
        set_greeter(False)


def restored(root):
    """Makes a system returned to a snapshot agree with the disk, whose key slots no snapshot holds: on, when
    the snapshot is from before it was turned on, or off, when it was turned off since. The start images, in
    /boot, are not in a snapshot either and agree already. With the TPM bound and the running system without
    the autologin, as once the package is removed, only crypttab follows, the login files stay the snapshot's.

    Args:
        root: the directory of the system to change, not started yet.
    """
    name, device = system_disk()
    bound = any(kind == TPM_SLOT for kind, _, _ in key_slots(device).values())
    user = owner()
    # A binding ahead waiting for the restart, which the other system's start is: no snapshot holds the
    # disk's slots, so the note goes with them, or a binding to the old PCR 7 would stay for good.
    note = read_file(FIRMWARE_STATE)
    asks_tpm = any(
        line.split()[:1] == [name] and "tpm2-device=" in line
        for line in read_lines(CRYPTTAB)
    )
    # From here every path is the other system's, its links too. Nothing is run in it.
    os.chroot(root)
    os.chdir("/")
    # Without it settle keeps both bindings, which setting it up again replaces: no reason to stop here.
    with contextlib.suppress(OSError):
        restore_file(FIRMWARE_STATE, note)
    if bound and asks_tpm:
        set_crypttab(name, True)
    if bound and user:
        accounts = [line.split(":")[0] for line in read_lines("/etc/passwd")]
        # An older snapshot may lack the account or this program, which the autologin runs, or have PAM files
        # changed by hand: the login screen then.
        fits = False
        with contextlib.suppress(Failure):
            set_greeter(True, check=True)
            set_pam(True, check=True)
            fits = user in accounts and os.path.exists(PROGRAM)
        if fits:
            set_greeter(True)
            set_pam(True)
            set_autologin(user)
        else:
            release()
    elif not bound and owner():
        set_crypttab(name, False)
        release()


def recovery_key(user, request, name, device):
    """Replaces the recovery key, unlocked through the TPM."""
    password = request["password"]
    check_password(user, password)
    check_pin(device, password)
    with replacing(device, (RECOVERY_SLOT,)):
        answer(recoveryKey=new_recovery_key(device, ("pin", password)))


def recovery_key_from(request):
    """Returns the recovery key as typed, in lower case, whatever dashes and spaces it was typed with.

    Raises:
        Wrong: for its field, when it is not shaped as one.
    """
    letters = re.sub(r"[\s-]+", "", request["recoveryKey"]).lower()
    key = "-".join(letters[i : i + 8] for i in range(0, len(letters), 8))
    if not RECOVERY_KEY.fullmatch(key):
        raise Wrong("recoveryKey")
    return key


def rebind(user, request, name, device):
    """Binds the TPM again with the recovery key, after it refused or the password changed elsewhere."""
    password = request["password"]
    key = recovery_key_from(request)
    check_passphrase(device, key, "recoveryKey")
    check_password(user, password)
    rebind_tpm(device, ("key", key), password)
    note_start("tpm")


def change_password(user, request, name, device):
    """Gives the TPM the account's new password; the old one, which the TPM must take, is the proof. A
    binding ahead of a firmware update's restart gets it too, as passwd has already changed the account's. A
    failure leaves the old one at start, which is noted as such a start is, so that a shell started later
    offers to set it up again."""
    current, new = request["current"], request["new"]
    try:
        check_pin(device, current)
        check_password(user, new)
        state = read_state()
        ahead = state if state and state["boot"] == boot_id() else None
        if not ahead:
            rebind_tpm(device, ("pin", current), new)
        else:
            # systemd-cryptenroll unlocks with the first TPM binding alone, which may be the one ahead, so that
            # goes first, the old password with it; a failure from here leaves the next start to ask for the
            # recovery key, as the update's warning said, and no binding to the old password.
            if ahead["new"] in key_slots(device).items():
                wipe_slots(device, [ahead["new"]])
            os.remove(FIRMWARE_STATE)
            rebind_tpm(device, ("pin", current), new)
            slots = key_slots(device)
            fresh = enroll_tpm(device, ("pin", new), new, ahead["newPcr"])
            write_state(slots, ahead["oldPcr"], fresh, ahead["newPcr"])
    except (Failure, Wrong, OSError):
        note_start("mismatch")
        raise
    note_start("tpm")


def read_events():
    """Reads the firmware's log of this start, in the TCG's crypto-agile format: a first event in SHA-1's
    layout names the hashes the others carry, each event then its PCR, type, digests and data.

    Returns:
        list: (pcr, type, SHA-256 digest or None, data) for each event.
    """
    with open(EVENT_LOG, "rb") as f:
        log = f.read()
    try:
        size = struct.unpack_from("<I", log, 28)[0]
        spec = log[32 : 32 + size]
        if not spec.startswith(b"Spec ID Event03\0"):
            raise Failure("the firmware's log is not in the TCG's crypto-agile format")
        count = struct.unpack_from("<I", spec, 24)[0]
        sizes = dict(struct.unpack_from("<HH", spec, 28 + 4 * i) for i in range(count))
        events = []
        offset = 32 + size
        while offset < len(log):
            pcr, kind, count = struct.unpack_from("<III", log, offset)
            offset += 12
            digests = {}
            for _ in range(count):
                algorithm = struct.unpack_from("<H", log, offset)[0]
                digests[algorithm] = log[offset + 2 : offset + 2 + sizes[algorithm]]
                offset += 2 + sizes[algorithm]
            size = struct.unpack_from("<I", log, offset)[0]
            data = log[offset + 4 : offset + 4 + size]
            if len(data) != size:
                raise Failure("the firmware's log ends inside an event")
            events.append((pcr, kind, digests.get(TPM_ALG_SHA256), data))
            offset += 4 + size
    except (struct.error, KeyError) as error:
        raise Failure("the firmware's log is unreadable") from error
    return events


def measured_variable(data):
    """Reads a measured variable, UEFI_VARIABLE_DATA: its GUID, the lengths of its name in characters and of
    its contents, its name in UTF-16 and its contents.

    Returns:
        (name, contents): the name as efivarfs has it, such as dbx-d719b2cb-…, and the bytes measured.
    """
    try:
        chars, length = struct.unpack_from("<QQ", data, 16)
        name = data[32 : 32 + 2 * chars].decode("utf-16-le")
    except (struct.error, UnicodeDecodeError) as error:
        raise Failure("a variable in the firmware's log is unreadable") from error
    if len(data) != 32 + 2 * chars + length:
        raise Failure("a variable in the firmware's log is unreadable")
    return f"{name}-{uuid.UUID(bytes_le=data[:16])}", data[32 + 2 * chars :]


def variable_now(name):
    """Returns a variable's contents as the next start will find them; efivarfs puts its attributes first."""
    try:
        with open(os.path.join(EFIVARS, name), "rb") as f:
            return f.read()[4:]
    except FileNotFoundError:
        return b""


def predict_pcr7():
    """Works out PCR 7 for the next start: the firmware's log of this one replayed, each Secure Boot variable
    it measured measured again from what it holds now, as an update writes it at once and the firmware reads
    it at the next start. Shim's own measurements, such as SbatLevel, are taken as they were.

    Returns:
        (now, next): PCR 7's value now and at the next start, in hex; the same when nothing has changed.

    Raises:
        Failure: when the log does not give PCR 7 as the TPM has it, the firmware measures a variable
        otherwise than this does, or db no longer holds the key that verified the boot loader, as no value
        could then be trusted.
    """
    replayed = predicted = bytes(32)
    variables = {}
    for pcr, kind, digest, data in read_events():
        if pcr != 7:
            continue
        if digest is None:
            raise Failure("the firmware's log has no SHA-256 measurements")
        new = digest
        if kind == EV_EFI_VARIABLE_DRIVER_CONFIG:
            if hashlib.sha256(data).digest() != digest:
                raise Failure("the firmware measures Secure Boot's variables otherwise")
            name, contents = measured_variable(data)
            variables[name] = variable_now(name)
            if variables[name] != contents:
                chars = struct.unpack_from("<Q", data, 16)[0]
                header = data[:16] + struct.pack("<QQ", chars, len(variables[name]))
                new = hashlib.sha256(
                    header + data[32 : 32 + 2 * chars] + variables[name]
                ).digest()
        elif kind == EV_EFI_VARIABLE_AUTHORITY:
            name, contents = measured_variable(data)
            if name in variables and contents not in variables[name]:
                raise Failure(f"{name} no longer holds the key that verified the start")
        replayed = hashlib.sha256(replayed + digest).digest()
        predicted = hashlib.sha256(predicted + new).digest()
    with open(PCR7) as f:
        now = f.read().strip().lower()
    if replayed.hex() != now:
        raise Failure("the firmware's log does not give PCR 7")
    return now, predicted.hex()


def check_predictable():
    """Checks, before anything is written, that the prediction gives PCR 7 as it is now: a variable it would
    measure otherwise than the firmware did, as one the firmware sees and efivarfs does not, shows here.

    Raises:
        Failure: when it does not, or cannot be made.
    """
    try:
        now, then = predict_pcr7()
    except (ValueError, struct.error) as error:
        raise Failure(f"the firmware's log is unreadable: {error}") from error
    if then != now:
        raise Failure("Secure Boot's variables differ from what this start measured")


def firmware_ready(user, request, name, device):
    """Says whether PCR 7 can be predicted on this computer, before the password is asked for."""
    if not any(kind == TPM_SLOT for kind, _, _ in key_slots(device).values()):
        raise Failure("the TPM is not bound")
    check_predictable()


def firmware_check(user, request, name, device):
    """Checks, before fwupd writes anything, that a binding could follow: the password is the account's and
    the TPM takes it, which costs one of its tries only when it is the account's, though then also when the
    TPM's PIN has drifted from it, as after passwd outside HyprDora, and PCR 7 can be predicted.
    """
    password = request["password"]
    check_password(user, password)
    check_predictable()
    check_pin(device, password)


def firmware_bind(user, request, name, device):
    """After fwupd has written Secure Boot's variables: binds the TPM to PCR 7 as the next start will measure
    it, beside the binding there is, which the start after it removes once one of them has opened the disk.
    Should that fail, nothing is undone, as the variables are written: the start asks for the recovery key,
    as the user was warned before choosing to install."""
    password = request["password"]
    check_password(user, password)
    try:
        now, then = predict_pcr7()
        if then == now:
            return
        slots = key_slots(device)
        state = read_state()
        if state and state["boot"] == boot_id() and state["newPcr"] == then and state["new"] in slots.items():
            return
        new = enroll_tpm(device, ("pin", password), password, then)
    except (Failure, Wrong, OSError, ValueError, struct.error) as error:
        raise Failure(f"the TPM was not bound for the next start: {error}") from error
    # The binding is made: a note that cannot be written leaves both, which setting it up again replaces.
    with contextlib.suppress(OSError):
        write_state(slots, now, new, then)


def write_state(slots, old_pcr, new, new_pcr):
    """Notes a binding ahead for settle at the next start and for the commands that bind anew before it.

    Args:
        slots: key_slots before it was made, whose TPM bindings are the old ones.
        old_pcr: PCR 7 now, in hex.
        new: its slot, as one of key_slots's items.
        new_pcr: PCR 7 at the next start, in hex.
    """
    old = [slot for slot in slots.items() if slot[1][0] == TPM_SLOT]
    note = {"boot": boot_id(), "old": old, "oldPcr": old_pcr, "new": new, "newPcr": new_pcr}
    write_file(FIRMWARE_STATE, [json.dumps(note)], 0o600)


def boot_id():
    """Returns this start's id, which tells a binding made ahead of the restart still to come."""
    with open("/proc/sys/kernel/random/boot_id") as f:
        return f.read().strip()


def check_no_binding_ahead():
    """Refuses to set it up anew between a binding ahead and its restart: that replaces every binding, the
    one for the next start too, which would then ask for the recovery key. So do turning it off and a new
    recovery key, which unlock with the TPM: systemd-cryptenroll tries only the first binding, which may be
    the one ahead. A password change carries it over.

    Raises:
        Failure: while a binding made at this start waits for the restart.
    """
    state = read_state()
    if state and state["boot"] == boot_id():
        raise Failure("restart first, to finish the firmware update")


def read_state():
    """Returns firmware_bind's note as JSON gives it, with each slot as key_slots's items, or None."""
    try:
        with open(FIRMWARE_STATE) as f:
            state = json.load(f)
        return {
            "boot": state["boot"],
            "old": {(number, tuple(about)) for number, about in state["old"]},
            "oldPcr": state["oldPcr"],
            "new": (state["new"][0], tuple(state["new"][1])),
            "newPcr": state["newPcr"],
        }
    except FileNotFoundError:
        return None
    except (ValueError, KeyError, TypeError, IndexError):
        remove_file(FIRMWARE_STATE)
        return None


def settle():
    """At the first start after firmware_bind: keeps the binding to PCR 7 as it is now and removes the other.
    When neither matches, as after another firmware change, both stay until it is set up again, which
    replaces every binding."""
    state = read_state()
    # Not in the start that made it, as a soft-reboot keeps it: PCR 7 has not changed yet.
    if state is None or state["boot"] == boot_id():
        return
    _, device = system_disk()
    with open(PCR7) as f:
        now = f.read().strip().lower()
    slots = key_slots(device).items()
    # Only with the matching binding still there, so the TPM is never left without one.
    if now == state["newPcr"] and state["new"] in slots:
        wipe_slots(device, state["old"] & slots)
    elif now == state["oldPcr"] and state["old"] & slots:
        wipe_slots(device, {state["new"]} & slots)
    remove_file(FIRMWARE_STATE)


COMMANDS = {
    "enable": enable,
    "disable": disable,
    "recovery-key": recovery_key,
    "rebind": rebind,
    "change-password": change_password,
}
FIRMWARE_COMMANDS = {
    "firmware-ready": firmware_ready,
    "firmware-check": firmware_check,
    "firmware-bind": firmware_bind,
}


def login():
    """At SDDM's autologin, run by pam_exec: takes the password typed at start out of root's keyring and
    notes for the shell what the start was: "tpm"; "mismatch", not the account's password; "none", the TPM
    refused and a recovery key opened the disk; or "expired", the password was kept no longer, as when a
    driver was built before the login, which says nothing of the TPM."""
    keyutils = ctypes.CDLL("libkeyutils.so.1", use_errno=True)
    keyutils.keyctl_search.restype = ctypes.c_long
    keyutils.keyctl_search.argtypes = [
        ctypes.c_int32,
        ctypes.c_char_p,
        ctypes.c_char_p,
        ctypes.c_int32,
    ]
    keyutils.keyctl_read_alloc.restype = ctypes.c_long
    keyutils.keyctl_read_alloc.argtypes = [
        ctypes.c_int32,
        ctypes.POINTER(ctypes.c_void_p),
    ]
    keyutils.keyctl_invalidate.argtypes = [ctypes.c_int32]
    libc = ctypes.CDLL(None)
    libc.free.argtypes = [ctypes.c_void_p]

    pin = None
    # Each key's fate: "kept", "expired" (still known, unreadable) or "missing".
    found = {}
    for description in (PIN_KEY, PASSPHRASE_KEY):
        key = keyutils.keyctl_search(
            KEY_SPEC_USER_KEYRING, b"user", description.encode(), 0
        )
        if key < 0:
            found[description] = (
                "expired" if ctypes.get_errno() == errno.EKEYEXPIRED else "missing"
            )
            continue
        found[description] = "kept"
        if description == PIN_KEY:
            buffer = ctypes.c_void_p()
            length = keyutils.keyctl_read_alloc(key, ctypes.byref(buffer))
            if length >= 0:
                # A NUL-separated list, as pam_systemd_loadkey reads it: the last one counts.
                entries = [
                    entry
                    for entry in ctypes.string_at(buffer, length).split(b"\0")
                    if entry
                ]
                pin = entries[-1].decode(errors="replace") if entries else ""
                libc.free(buffer)
        keyutils.keyctl_invalidate(key)

    # The PIN is kept as soon as it is typed, so a recovery key typed after the TPM refused counts first.
    if found[PASSPHRASE_KEY] != "missing":
        state = "none"
    elif pin is None:
        state = "expired"
    else:
        state = (
            "tpm" if is_password(os.environ.get("PAM_USER", ""), pin) else "mismatch"
        )
    note_start(state)
    return 0


def note_start(state):
    """Writes how the disk was opened to the journal, where the user's shell reads it by MESSAGE_ID; SELinux
    lets SDDM write there, and a member of wheel reads the system journal.

    Args:
        state: "tpm", "mismatch" or "none".
    """
    entry = "\n".join(
        [
            f"MESSAGE_ID={MESSAGE_ID}",
            "SYSLOG_IDENTIFIER=boot-unlock",
            "PRIORITY=6",
            f"HYPRDORA_BOOT_UNLOCK={state}",
            f"MESSAGE=The disk was opened at start: {state}",
        ]
    )
    # Only a note for the shell: a journal that does not take it fails nothing already done.
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as journal:
            journal.sendto(entry.encode() + b"\n", "/run/systemd/journal/socket")
    except OSError:
        pass


def main():
    """Reads the request, runs the command and answers; returns the exit code."""
    arguments = 3 if sys.argv[1:2] == ["restored"] else 2
    if len(sys.argv) != arguments or sys.argv[1] not in (
        *COMMANDS,
        *FIRMWARE_COMMANDS,
        "settle",
        "login",
        "release",
        "refresh",
        "restored",
    ):
        print(__doc__.strip().splitlines()[2], file=sys.stderr)
        return 2
    if os.geteuid() != 0:
        print("boot-unlock: run it as root", file=sys.stderr)
        return 2
    if sys.argv[1] == "login":
        return login()
    if sys.argv[1] == "release":
        if owner():
            release()
            run(["systemctl", "daemon-reload"])
        return 0
    # Not through pkexec: these are for hyprdora's rollback and package, offline-update and the start, run as root.
    if sys.argv[1] in ("restored", "settle", "refresh", *FIRMWARE_COMMANDS) and "PKEXEC_UID" in os.environ:
        print(f"boot-unlock: {sys.argv[1]} is not for pkexec", file=sys.stderr)
        return 2
    if sys.argv[1] in ("restored", "settle", "refresh"):
        try:
            if sys.argv[1] == "restored":
                restored(sys.argv[2])
            elif sys.argv[1] == "refresh":
                if owner():
                    set_pam(on=True)
            else:
                settle()
        except (Failure, OSError) as error:
            print(f"boot-unlock: {error}", file=sys.stderr)
            return 1
        return 0
    if sys.argv[1] in FIRMWARE_COMMANDS:
        if not owner():
            answer(result="off")
            return 0
        user = owner()
    else:
        if "PKEXEC_UID" not in os.environ:
            print("boot-unlock: run it through pkexec", file=sys.stderr)
            return 2
        user = pwd.getpwuid(int(os.environ["PKEXEC_UID"])).pw_name
    try:
        request = json.loads(sys.stdin.readline() or "{}")
        if not isinstance(request, dict) or not all(
            isinstance(v, str) for v in request.values()
        ):
            raise ValueError
        if sys.argv[1] != "enable" and owner() != user:
            raise Failure("it is not on for this account")
        if sys.argv[1] in ("enable", "disable"):
            check_not_replaced()
        if sys.argv[1] in ("enable", "rebind", "disable", "recovery-key"):
            check_no_binding_ahead()
        name, device = system_disk()
        {**COMMANDS, **FIRMWARE_COMMANDS}[sys.argv[1]](user, request, name, device)
    except (ValueError, KeyError):
        answer(result="failed", message="unreadable request")
        return 2
    except Wrong as wrong:
        answer(result="wrong", field=str(wrong))
        return 1
    except (Failure, OSError) as error:
        answer(result="failed", message=str(error))
        return 1
    answer(result="done")
    return 0


if __name__ == "__main__":
    sys.exit(main())
