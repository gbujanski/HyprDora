#!/usr/bin/python3 -I
"""Tests a change of the account's password as a whole system has it: the form in the settings, the lock screen, sudo,
the keyring and one password at start, then a password changed with passwd, outside the settings.

Usage: tools/test-password.py, after make rpm, with the enc machine of tools/vm.sh installed and off and one password
       at start turned on in it, which logs in by itself; about 10 minutes.
       The machine gets that package; it is copied before and put back after.

What it checks, in order:
    the form      a wrong current password and a new one pwquality refuses each leave the account's password as it
                  was, with a reason under the form; then a good one changes it
    the TPM       takes the new password and no longer the old one
    the lock      screen and sudo take the new password and refuse the old one
    the keyring   still gives a secret stored in it before the change
Then, after a restart that types the new password at start:
    the start     the TPM opened the disk with it and logged in by itself, the keyring open with the same secret
    passwd        changes the account's password and leaves the TPM's as it was
Then, after a start that types the old password, which the TPM still takes:
    the greeter   the login screen comes, as the password at start is no longer the account's
    the login     there with the account's password: a notification offers to set one password at start up again,
                  and the keyring opens with the same secret
After each part:
    leaks         none of the passwords made up for the test, nor the secret, is in the journal of this start or in a
                  file under /tmp, /var/tmp, /run, /var/log, /home or /root
"""

import json
import os
import pathlib
import secrets
import shlex
import subprocess
import sys
import time

# Beside this file, here and in the machine, where Python's isolated mode does not look.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_session import USER, Checks, screen_sessions, until

PARTS = ("form", "start", "greeter", "login")
HELPER = "/usr/libexec/hyprdora/boot-unlock"
CHANGER = "/usr/share/hyprdora/shell/scripts/change-password.py"
I18N = pathlib.Path("/usr/share/hyprdora/shell/i18n")
MESSAGE_ID = "742a13f111d145a0ba21c36352987ea6"
SECRET = ("hyprdora-test", "password")
SEARCHED = ("/tmp", "/var/tmp", "/run", "/var/log", "/home", "/root")  # noqa: S108
# QEMU's names for the keys of a made-up password that are not their own.
KEYS = {"-": "minus", "\n": "ret"}


class Test(Checks):
    """The checks, in the order of the description above."""

    def __init__(self, values):
        super().__init__()
        self.values = values
        self.device = subprocess.run(
            ["blkid", "-t", "TYPE=crypto_LUKS", "-o", "device"], capture_output=True, text=True, check=True
        ).stdout.split()[0]

    def form(self, current, new):
        """Types passwords into the form in the user's settings, opened anew, and returns its answer."""
        self.session.ipc("panel", "close")
        self.session.ipc("panel", "settings", "user")
        self.check("the user's settings", "actioncenter", lambda: self.session.ipc("panel", "current"))
        # Opened anew, it has forgotten the answer to the last try.
        self.check("the form's answer before typing", None, self.answer)
        time.sleep(1)
        # From the search field, which has the keyboard, to the current password.
        self.session.run("wtype", "-k", "Tab")
        for text in (current, new, new):
            self.session.type(text)
        return until(True, lambda: self.answer() is not None, 30) and self.answer()

    def answer(self):
        """The form's answer: "changed", the reason it gives for a refusal, or None before either."""
        state = json.loads(self.session.ipc("user", "describe") or "{}")
        if state.get("passwordState") == "changed":
            return "changed"
        return state.get("passwordError") or None

    def tokens(self):
        """The disk's TPM bindings."""
        dump = subprocess.run(
            ["cryptsetup", "luksDump", "--dump-json-metadata", self.device], capture_output=True, text=True, check=True
        )
        return [t for t in json.loads(dump.stdout)["tokens"].values() if t["type"] == "systemd-tpm2"]

    def pin(self, pin):
        """Whether the TPM opens the disk for a password; a wrong one counts towards its lockout."""
        command = ["cryptsetup", "open", "--test-passphrase", "--token-only", "--token-type", "systemd-tpm2"]
        opened = subprocess.run([*command, "--tries", "1", self.device], input=pin, capture_output=True, text=True, check=False)
        return opened.returncode == 0

    def keyring(self):
        """The secret stored in the login keyring, None while it is locked, which a lookup would ask to open."""
        locked = self.session.run(
            "busctl", "--user", "get-property", "org.freedesktop.secrets",
            "/org/freedesktop/secrets/collection/login", "org.freedesktop.Secret.Collection", "Locked",
        ).stdout.strip()
        if locked != "b false":
            return None
        return self.session.run("secret-tool", "lookup", *SECRET).stdout

    def started(self):
        """How the disk was opened at this start, as the shell reads it."""
        command = ["journalctl", "--boot", "--lines=1", "--output=json", f"MESSAGE_ID={MESSAGE_ID}", "_UID=0"]
        listed = subprocess.run(command, capture_output=True, text=True, check=False).stdout
        return json.loads(listed).get("HYPRDORA_BOOT_UNLOCK") if listed.strip() else None

    def unlocks(self, wrong, right):
        """The lock screen and sudo refusing one password and taking another."""
        self.lock()
        self.session.type(wrong)
        time.sleep(4)
        self.check("the lock with the old password", "true", self.session.locked, 0)
        self.session.type(right)
        self.check("the lock with the new password", "false", self.session.locked)
        self.check("sudo with the old password", False, lambda: self.session.sudo(wrong), 0)
        self.check("sudo with the new password", True, lambda: self.session.sudo(right), 0)

    def changed_in_form(self):
        """The form refusing and then changing the password, and what follows it."""
        current, new, secret = self.values["current"], self.values["new"], self.values["secret"]
        self.session.run("secret-tool", "store", "--label=test-password", *SECRET, input=secret)
        bound, before = self.tokens(), shadow()
        answer = self.form(self.values["wrong"], new)
        self.check("the form with a wrong current password", True, lambda: refused(answer), 0)
        answer = self.form(current, self.values["weak"])
        self.check("the form with a weak new password", True, lambda: refused(answer), 0)
        self.check("the account's password after both", before, shadow, 0)
        self.check("the form with a good one", "changed", lambda: self.form(current, new), 0)
        self.check("the account's password after it", True, lambda: shadow() != before, 0)
        self.check("the TPM bound anew", True, lambda: self.tokens() != bound and not helper_runs(), 60)
        self.check("the TPM with the new password", True, lambda: self.pin(new), 0)
        self.check("the TPM with the old one", False, lambda: self.pin(current), 0)
        self.unlocks(current, new)
        self.check("the keyring after the change", secret, self.keyring, 0)

    def changed_by_passwd(self):
        """The start with the new password, then passwd."""
        current, new = self.values["current"], self.values["new"]
        self.check("how the disk opened", "tpm", self.started, 0)
        self.check("the session at the screen", ["user"], screen_sessions, 0)
        self.check("the keyring after the start", self.values["secret"], self.keyring)
        request = json.dumps({"current": current, "new": new, "language": "en"})
        result = self.session.run("python3", "-I", CHANGER, input=request + "\n").stdout.strip()
        self.check("passwd", '{"result": "changed"}', lambda: result, 0)
        time.sleep(5)
        self.check("the TPM with the password before passwd", True, lambda: self.pin(current), 0)

    def logged_in(self):
        """The login at the login screen after a start with an old password."""
        self.check("how the disk opened", "mismatch", self.started, 0)
        self.check("the session at the screen", ["user"], screen_sessions, 0)
        self.check("the notice to set it up again", True, self.notice, 30)
        self.check("the keyring after the login", self.values["secret"], self.keyring)
        self.check("the TPM with the old password", True, lambda: self.pin(self.values["tpm"]), 0)

    def notice(self):
        """Whether the shell shows the notification that the password at start was an old one."""
        texts = {json.loads(f.read_text())["bootUnlock.start.mismatch"] for f in I18N.glob("*.json")}
        history = json.loads(self.session.ipc("notifications", "describe") or "{}").get("history", [])
        return any(n["summary"] in texts and "show" in n["actions"] for n in history)

    def leaks(self):
        """Looks for what was made up in this start's journal and in files, and names it by what it is for."""
        made_up = {role: value.encode() for role, value in self.values["made_up"].items()}
        journal = subprocess.run(["journalctl", "--boot", "--output=export"], capture_output=True, check=True).stdout
        entries = journal.split(b"\n\n")
        found = {role: [] for role in made_up}
        for path in files():
            for role in contained(path, made_up):
                found[role].append(path)
        for role, value in made_up.items():
            sources = sorted({source(entry) for entry in entries if value in entry})
            self.check(f"programs with {role} in the journal", [], lambda sources=sources: sources, 0)
            self.check(f"files with {role}", [], lambda role=role: found[role], 0)


def refused(answer):
    """Whether the form's answer is a refusal with its reason."""
    return answer not in {None, False, "changed"}


def helper_runs():
    """Whether one password at start's helper runs, as for the TPM's part of a change."""
    return subprocess.run(["pgrep", "-f", HELPER], capture_output=True, check=False).returncode == 0


def shadow():
    """The account's password as /etc/shadow keeps it."""
    lines = pathlib.Path("/etc/shadow").read_text().splitlines()
    return next(line.split(":")[1] for line in lines if line.split(":")[0] == USER)


def files():
    """The regular files searched for leaks, but for the one root's script is in, which holds them while it runs."""
    script = pathlib.Path(f"/proc/{os.getppid()}/cmdline").read_bytes().split(b"\0")[-2].decode()
    for top in SEARCHED:
        for folder, _, names in os.walk(top):
            for name in names:
                path = os.path.join(folder, name)
                if path != script and os.path.isfile(path) and not os.path.islink(path):
                    yield path


def contained(path, needles):
    """The names of the needles a file holds; one that cannot be read holds none."""
    try:
        data = pathlib.Path(path).read_bytes()
    except OSError:
        return []
    return [name for name, needle in needles.items() if needle in data]


def source(entry):
    """The program a journal entry, in journalctl's export format, comes from."""
    fields = dict(line.partition(b"=")[::2] for line in entry.splitlines() if b"=" in line)
    return (fields.get(b"SYSLOG_IDENTIFIER") or fields.get(b"_COMM") or b"?").decode(errors="replace")


def in_machine(part):
    """Runs the checks of a part, its values on standard input, and returns an exit code."""
    if os.geteuid() != 0 or subprocess.run(["systemd-detect-virt", "--quiet", "--vm"], check=False).returncode != 0:
        print("only as root in a test machine; see the usage above", file=sys.stderr)
        return 2
    values = json.loads(sys.stdin.readline())
    if part == "greeter":
        failed = 0
        if until(["greeter"], screen_sessions, 60) != ["greeter"]:
            failed += 1
            print(f"BAD the session at the screen: {screen_sessions()!r}, not ['greeter']", flush=True)
        # Its session comes before its theme has loaded and takes keys.
        time.sleep(5)
    else:
        test = Test(values)
        test.check("the shell after its start", "false", test.session.locked, 60)
        if part == "form":
            test.changed_in_form()
        elif part == "start":
            test.changed_by_passwd()
        else:
            test.logged_in()
        test.leaks()
        failed = test.failed
    print(f"{part}: {failed} checks failed" if failed else f"{part}: ok")
    return 1 if failed else 0


def made_up():
    """A password for the test, strong enough for pwquality, of keys QEMU can type."""
    return f"Pw-{secrets.token_hex(8)}"


def main():
    """Copies the machine, tests in it and puts it back; returns an exit code."""
    if len(sys.argv) == 3 and sys.argv[1] == "--in-machine" and sys.argv[2] in PARTS:
        return in_machine(sys.argv[2])
    if sys.argv[1:]:
        print(__doc__)
        return 2
    # Here, but not in the machine, which gets only this file and test_session.py.
    import test_session
    from test_vm import MACHINE, copied, vm

    saved = MACHINE / "password"
    first = saved.read_text().strip() if saved.exists() else USER
    second, third, secret = made_up(), made_up(), made_up()
    wrong, weak = made_up(), secrets.token_hex(2)
    # Not the weak one, which is short enough to turn up by chance in any file.
    made = {"the second password": second, "the third": third, "the secret": secret, "the wrong one": wrong}
    script = f"/var/tmp/{pathlib.Path(__file__).name}"  # noqa: S108

    def part(name, **values):
        # On standard input, so they are in no command's arguments.
        request = shlex.quote(json.dumps({**values, "made_up": made}))
        command = f"printf '%s\\n' {request} | python3 -I {script} --in-machine {name}\n"
        return vm("root", input=command, text=True) == 0

    def typed(*lines):
        # The login screen's compositor has no virtual keyboard: QEMU's own types it, each line ended with Enter.
        keys = [KEYS.get(c) or (f"shift-{c.lower()}" if c.isupper() else c) for c in "\n".join([*lines, ""])]
        return all(vm("mon", f"sendkey {key}", stdout=subprocess.DEVNULL) == 0 for key in keys)

    with copied("test-password"):
        if vm("start") != 0 or vm("packages") != 0 or vm("push", __file__, test_session.__file__) != 0:
            return 1
        if vm("reboot") != 0:
            return 1
        # Each part starts from what the one before left, so the test ends at the first that fails.
        if not part("form", current=first, new=second, wrong=wrong, weak=weak, secret=secret):
            return 1
        # Where root's sudo and the start read it.
        saved.write_text(f"{second}\n")
        if vm("reboot") != 0 or not part("start", current=second, new=third, secret=secret):
            return 1
        # The account's for root, but the TPM's for the start.
        saved.write_text(f"{third}\n")
        if vm("stop") != 0:
            return 1
        saved.write_text(f"{second}\n")
        started = vm("start") == 0
        saved.write_text(f"{third}\n")
        if not started or not part("greeter"):
            return 1
        # The login screen asks for the user's name first.
        if not typed(USER, third):
            return 1
        return 0 if part("login", tpm=second, secret=secret) else 1


if __name__ == "__main__":
    sys.exit(main())
