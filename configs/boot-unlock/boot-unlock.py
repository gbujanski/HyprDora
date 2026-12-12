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

The request is one line of JSON on stdin, so no password is in the arguments. The answer is JSON lines on
stdout: {"recoveryKey": ...} as soon as one exists, then {"result": "done"}, or {"result": "wrong",
"field": "disk" | "password" | "recoveryKey"}, or {"result": "failed", "message": ...}.

The TPM keeps the disk's key sealed to PCR 7, the Secure Boot state, and gives it out only with a PIN, which
is the account's password, so one password typed at start opens the disk, the session and the keyring:
systemd-cryptsetup keeps the PIN in root's kernel keyring as luks2-pin, pam_systemd_loadkey hands it to
SDDM's autologin, pam_unix checks it is the account's password, and pam_gnome_keyring opens the keyring with
it. The disk's other passphrases are removed; a recovery key, shown once, opens it when the TPM refuses.

A PIN reaches systemd-cryptenroll only through its PIN and NEWPIN variables, which it has no other way to
take without a terminal; a root process's environment is readable by root alone. Each PIN is checked first
with cryptsetup, which gives up after one wrong try, where systemd-cryptenroll would ask again and wait.
"""

import ctypes
import errno
import json
import os
import pwd
import re
import secrets
import socket
import subprocess
import sys

CRYPTTAB = "/etc/crypttab"
PAM = "/etc/pam.d/sddm-autologin"
GREETER_PAM = "/etc/pam.d/sddm-greeter"
AUTOLOGIN = "/etc/sddm.conf.d/zz-hyprdora-boot-unlock.conf"
SDDM_DROPIN = "/etc/systemd/system/sddm.service.d/hyprdora-boot-unlock.conf"
# The journal entry that says how the disk was opened at start, for the shell.
MESSAGE_ID = "742a13f111d145a0ba21c36352987ea6"
SESSION = "hyprdora.desktop"
# The names under which systemd-cryptsetup keeps the PIN after unlocking with a TPM token, and a passphrase
# or recovery key; neither is a secret itself.
PIN_KEY = "luks2-pin"
PASSPHRASE_KEY = "cryptsetup"  # noqa: S105
KEY_SPEC_USER_KEYRING = -4

PAM_BEGIN = (
    "# hyprdora boot-unlock: the password typed at start, checked as the account's"
)
PAM_END = "# hyprdora boot-unlock end"
PAM_PERMIT = "auth       required    pam_permit.so"
PAM_LINES = [
    PAM_BEGIN,
    f"auth       required    pam_systemd_loadkey.so keyname={PIN_KEY}",
    # The PIN leaves root's keyring at once: SDDM's greeter shares that keyring and could read it.
    "auth       optional    pam_exec.so quiet /usr/libexec/hyprdora/boot-unlock login",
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
    result = subprocess.run(
        command,
        input=stdin,
        check=False,
        capture_output=True,
        text=True,
        env={**os.environ, **(env or {})},
    )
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


def remove_file(path):
    """Removes a file if it is there."""
    try:
        os.remove(path)
    except FileNotFoundError:
        pass


def opens(device, passphrase):
    """Whether a passphrase or recovery key still opens the disk."""
    try:
        check_passphrase(device, passphrase, "disk")
    except Wrong:
        return False
    return True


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


def check_pin(device, pin):
    """Checks that the TPM gives the disk's key for this PIN, with one try, which its lockout counts.

    Raises:
        Wrong: "pin", when it does not: the TPM refuses since the firmware or Secure Boot changed, or the
        password changed without it.
    """
    try:
        run(
            [
                "cryptsetup",
                "open",
                "--test-passphrase",
                "--token-only",
                "--token-type",
                "systemd-tpm2",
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


def enroll_tpm(device, unlock, pin):
    """Binds the disk's key to the TPM with a PIN, replacing an earlier binding.

    Args:
        device: the encrypted partition.
        unlock: ("key", passphrase or recovery key) or ("pin", the current PIN).
        pin: the new PIN.
    """
    command = [
        "systemd-cryptenroll",
        "--tpm2-device=auto",
        "--tpm2-with-pin=yes",
        "--tpm2-pcrs=7",
        "--wipe-slot=tpm2",
    ]
    cryptenroll(command, device, unlock, {"NEWPIN": pin})
    check_pin(device, pin)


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
    """Makes a recovery key in place of the old one.

    Args:
        device: the encrypted partition.
        unlock: as for enroll_tpm.

    Returns:
        str: the new key.
    """
    command = ["systemd-cryptenroll", "--recovery-key", "--wipe-slot=recovery"]
    output = cryptenroll(command, device, unlock, {})
    match = RECOVERY_KEY.search(output)
    if not match:
        raise Failure("no recovery key in systemd-cryptenroll's output")
    return match.group(0)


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
                if o not in ("none", "") and not o.startswith(("tpm2-device=", "tries="))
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
    lines = read_lines(PAM)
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
    lines = read_lines(GREETER_PAM)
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
                "# Written by /usr/libexec/hyprdora/boot-unlock: the password typed at start logs in.",
                "[Autologin]",
                f"User={user}",
                f"Session={SESSION}",
                "Relogin=false",
            ],
        )
        write_file(
            SDDM_DROPIN,
            [
                "# Written by /usr/libexec/hyprdora/boot-unlock: pam_systemd_loadkey reads root's keyring.",
                "[Service]",
                "KeyringMode=shared",
            ],
        )
    run(["systemctl", "daemon-reload"])


def owner():
    """Returns the login of the account the disk unlocks for, or "" when it is off."""
    for line in read_lines(AUTOLOGIN):
        if line.startswith("User="):
            return line[len("User=") :]
    return ""


def rebuild_initramfs():
    """Writes every kernel's initramfs again, as it carries crypttab: an older kernel would ask for a
    passphrase that is gone."""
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
    """Turns it on: the TPM with the password, a recovery key, the autologin, and the installer's
    passphrase removed last, once all else is in place; a step that fails undoes the rest, so the disk
    opens as before."""
    if owner() not in ("", user):
        raise Failure("it is on for another account")
    disk, password = request["disk"], request["password"]
    check_passphrase(device, disk, "disk")
    check_password(user, password)
    set_pam(False, check=True)
    set_greeter(False, check=True)
    protect_tpm()
    key = None
    rebuilt = False
    try:
        set_crypttab(name, True)
        set_greeter(True)
        set_pam(True)
        enroll_tpm(device, ("key", disk), password)
        key = new_recovery_key(device, ("key", disk))
        set_autologin(user)
        rebuild_initramfs()
        rebuilt = True
        run(
            [
                "systemd-cryptenroll",
                "--wipe-slot=password",
                "--unlock-key-file=/dev/stdin",
                device,
            ],
            stdin=key,
        )
    except (Failure, Wrong, OSError) as error:
        # Once the wipe has begun, undone only while the passphrase still opens the disk: a wipe that removed
        # it and failed after leaves the TPM and the new key as the only ways in, so it counts as done.
        if not rebuilt or opens(device, disk):
            undo_enable(name, device, disk, key is not None, rebuilt)
            # The password was checked before; only the TPM, just bound to it, can have refused it here, and
            # "pin" would have the settings ask for the recovery key.
            if isinstance(error, Wrong):
                raise Failure("the TPM refused the password it was bound to") from error
            raise
    # Shown once the passphrase is gone, so a failure never leaves the switch on with the passphrase kept;
    # should the shell miss it, a new one is a click away.
    answer(recoveryKey=key)
    note_start("tpm")


def undo_enable(name, device, disk, new_key, rebuilt):
    """Puts back what enable changed before it failed, as far as it can; the start images too, when they
    were already rebuilt with the TPM. A recovery key goes only when enable made it: until then, one there
    is the user's own."""
    for step in (
        lambda: set_autologin(None),
        lambda: set_pam(False),
        lambda: set_greeter(False),
        lambda: set_crypttab(name, False),
        lambda: run(
            [
                "systemd-cryptenroll",
                "--wipe-slot=tpm2,recovery" if new_key else "--wipe-slot=tpm2",
                "--unlock-key-file=/dev/stdin",
                device,
            ],
            stdin=disk,
        ),
        lambda: rebuilt and rebuild_initramfs(),
    ):
        try:
            step()
        except (Failure, OSError):
            pass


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
    command = ["systemd-cryptenroll", "--password", "--wipe-slot=tpm2,recovery"]
    cryptenroll(command, device, unlock, {"NEWPASSWORD": disk})
    set_autologin(None)
    set_pam(False)
    set_greeter(False)
    set_crypttab(name, False)
    rebuild_initramfs()


def recovery_key(user, request, name, device):
    """Replaces the recovery key, unlocked through the TPM."""
    password = request["password"]
    check_password(user, password)
    check_pin(device, password)
    answer(recoveryKey=new_recovery_key(device, ("pin", password)))


def recovery_key_from(request):
    """Returns the recovery key as typed, without spaces and in lower case.

    Raises:
        Wrong: for its field, when it is not shaped as one.
    """
    key = re.sub(r"\s+", "", request["recoveryKey"]).lower()
    if not RECOVERY_KEY.fullmatch(key):
        raise Wrong("recoveryKey")
    return key


def rebind(user, request, name, device):
    """Binds the TPM again with the recovery key, after it refused or the password changed elsewhere."""
    password = request["password"]
    key = recovery_key_from(request)
    check_passphrase(device, key, "recoveryKey")
    check_password(user, password)
    enroll_tpm(device, ("key", key), password)
    note_start("tpm")


def change_password(user, request, name, device):
    """Gives the TPM the account's new password; the old one, which the TPM must take, is the proof."""
    current, new = request["current"], request["new"]
    check_pin(device, current)
    check_password(user, new)
    enroll_tpm(device, ("pin", current), new)
    note_start("tpm")


COMMANDS = {
    "enable": enable,
    "disable": disable,
    "recovery-key": recovery_key,
    "rebind": rebind,
    "change-password": change_password,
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
    if len(sys.argv) != 2 or (sys.argv[1] not in COMMANDS and sys.argv[1] != "login"):
        print(__doc__.strip().splitlines()[2], file=sys.stderr)
        return 2
    if os.geteuid() != 0:
        print("boot-unlock: run it as root", file=sys.stderr)
        return 2
    if sys.argv[1] == "login":
        return login()
    if "PKEXEC_UID" not in os.environ:
        print("boot-unlock: run it through pkexec", file=sys.stderr)
        return 2
    user = pwd.getpwuid(int(os.environ["PKEXEC_UID"])).pw_name
    try:
        request = json.loads(sys.stdin.readline())
        if not isinstance(request, dict) or not all(
            isinstance(v, str) for v in request.values()
        ):
            raise ValueError
        if sys.argv[1] != "enable" and owner() != user:
            raise Failure("it is not on for this account")
        name, device = system_disk()
        COMMANDS[sys.argv[1]](user, request, name, device)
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
