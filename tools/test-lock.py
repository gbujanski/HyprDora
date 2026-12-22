#!/usr/bin/python3 -I
"""Tests the lock screen and the administrator prompt as a whole system has them: passwords typed at them, the limit
on wrong ones they share with sudo, polkit's rules, and the session's end when the shell stops or crashes behind a lock.

Usage: tools/test-lock.py, after make rpm, with the enc machine of tools/vm.sh installed and off and one password at
       start turned on in it, which logs in by itself; a few minutes.
       The machine gets that package; it is copied before and put back after.

What it checks, in order:
    the file      of wrong passwords is there after the login by itself, before sudo or polkit could make it; without
                  it the lock screen counts none
    the count     a wrong password at the lock screen counts and leaves it locked, the right one unlocks and clears
                  the count
    the limit     ten wrong ones, at the lock screen, sudo and polkit together, lock the account: the lock screen and
                  sudo then refuse the right one
    opening again after the time set the right one unlocks and clears the count. The installer's five minutes are
                  read from the configuration, then shortened for the wait
    a stop        of the shell leaves an unlocked session running
    a full folder of the marker: an unlock takes it away all the same
    a second lock and a stop behind it ends the session, and the login screen comes back
Then, after a restart that logs in again:
    the rules     which administrator actions go through without a password and which ask, as polkit answers for a
                  program of the session
    the prompt    Escape gives up and counts nothing; a wrong password counts and asks again
    a kept one    the password for an install lets the same program install again without asking, but not install a
                  Flatpak or import a key, nor another program install; a request given up keeps nothing
    a crash       of the shell without a lock: it is back within seconds, unlocked, in the same session
    a crash behind a lock ends the session as a stop does; the shell never comes back unlocked in between, which
                  its restart after a crash would do
"""

import json
import os
import pathlib
import pwd
import shlex
import signal
import subprocess
import sys
import time

USER = "tester"
WRONG = "not-the-password"
FAILLOCK = pathlib.Path("/etc/security/faillock.conf")
LIMIT = {"deny": "10", "unlock_time": "300"}
# Long enough for the refusals at the limit, each a few seconds with PAM's delay after a wrong password.
SHORT_LOCK = 45
# Each ends the session, so each runs in a login of its own.
PARTS = ("lock", "crash")
# pkcheck's exit codes.
ALLOWED, ASKS, GIVEN_UP = 0, 2, 3
INSTALL = "org.freedesktop.packagekit.package-install"
RULES = {
    # HyprDora's own rules.
    "org.freedesktop.timedate1.set-timezone": ALLOWED,
    "org.hyprdora.boot-unlock.change-password": ALLOWED,
    INSTALL: ASKS,
    "org.freedesktop.packagekit.system-update": ASKS,
    "org.freedesktop.Flatpak.app-install": ASKS,
    "org.rpm.dnf.v0.rpm.Repo.confirm_key": ASKS,
    # Fedora's, which they leave as they are.
    "org.freedesktop.packagekit.system-sources-refresh": ALLOWED,
    "org.freedesktop.Flatpak.app-update": ALLOWED,
    "org.freedesktop.policykit.exec": ASKS,
    "org.freedesktop.timedate1.set-time": ASKS,
}


class Session:
    """The tester's graphical session, acted on from root's script."""

    def __init__(self):
        self.runtime = pathlib.Path(f"/run/user/{pwd.getpwnam(USER).pw_uid}")
        display = until(True, lambda: (self.runtime / "hypr").is_dir() and self.display() is not None, 60)
        if display is not True:
            sys.exit("no graphical session: is one password at start turned on in the machine?")
        self.env = {
            "XDG_RUNTIME_DIR": str(self.runtime),
            "DBUS_SESSION_BUS_ADDRESS": f"unix:path={self.runtime}/bus",
            "WAYLAND_DISPLAY": self.display(),
            "HYPRLAND_INSTANCE_SIGNATURE": next((self.runtime / "hypr").iterdir()).name,
        }

    def display(self):
        """The name of the session's Wayland socket, None before there is one."""
        return next((p.name for p in sorted(self.runtime.glob("wayland-*")) if p.suffix != ".lock"), None)

    def marker(self):
        """Whether the lock's marker file is there."""
        return (self.runtime / "hyprdora" / f"locked-{self.env['HYPRLAND_INSTANCE_SIGNATURE']}").exists()

    def run(self, *command, **options):
        """Runs a command as the tester and returns its result."""
        env = [f"{name}={value}" for name, value in self.env.items()]
        command = ["runuser", "-u", USER, "--", "env", *env, *command]
        return subprocess.run(command, capture_output=True, text=True, check=False, **options)

    def started(self, command, stays=False):
        """Starts a shell command in the session, as a program of it, and gives a prompt time to take the keyboard.

        Args:
            command: the command, its process id in $$.
            stays: whether its process lives on after it, as the subject of what it asked polkit.

        Returns:
            a function that reads its exit code, None before it ends, and its process id, empty if it did not start.
        """
        pid, answer = self.runtime / "test-lock-pid", self.runtime / "test-lock-answer"
        pid.unlink(missing_ok=True)
        answer.unlink(missing_ok=True)
        # Renamed into place, so that it is never read half written.
        script = f"echo $$ >{pid}; {command}; echo $? >{answer}.new; mv {answer}.new {answer}"
        script += "; exec sleep 600" if stays else ""
        self.run("hyprctl", "dispatch", f"hl.dsp.exec_cmd([[sh -c '{script}']])")
        time.sleep(3)
        until(True, pid.exists)
        started = pid.read_text().strip() if pid.exists() else ""
        return (lambda: answer.read_text().strip() if answer.exists() else None), started

    def pid(self):
        """The shell's process id, empty when it does not run."""
        return self.run("pgrep", "-u", USER, "-x", "hyprdora-shell").stdout.strip()

    def ipc(self, *call):
        """Calls the shell and returns its answer, empty when it does not run."""
        pid = self.pid()
        return self.run("qs", "ipc", "--pid", pid, "call", *call).stdout.strip() if pid else ""

    def type(self, text):
        """Types a text and Enter on a virtual keyboard."""
        self.run("wtype", text)
        self.run("wtype", "-k", "Return")

    def locked(self):
        """Whether the shell says the screen is locked: "true", "false" or nothing."""
        return self.ipc("lock", "isLocked")

    def prompt(self):
        """Whether the administrator prompt is on the screen."""
        return '"hyprdora-polkit"' in self.run("hyprctl", "layers", "-j").stdout


def until(expected, read, seconds=15):
    """Reads a value until it is the one expected, and returns the last one read."""
    end = time.monotonic() + seconds
    while (value := read()) != expected and time.monotonic() < end:
        time.sleep(0.3)
    return value


def wrong_passwords():
    """How many wrong passwords count now.

    Raises:
        CalledProcessError: when the count cannot be read, which is not a count of none.
    """
    listed = subprocess.run(["faillock", "--user", USER], capture_output=True, text=True, check=True).stdout
    return sum(line.split()[-1:] == ["V"] for line in listed.splitlines())


def configured():
    """What faillock's configuration sets of LIMIT."""
    lines = [line.partition("=") for line in FAILLOCK.read_text().splitlines() if not line.startswith("#")]
    return {key.strip(): value.strip() for key, _, value in lines if key.strip() in LIMIT}


def screen_sessions():
    """The classes of the sessions at the screen, such as user or greeter."""
    listed = subprocess.run(["loginctl", "list-sessions", "--json=short"], capture_output=True, text=True, check=True)
    return [s["class"] for s in json.loads(listed.stdout) if s["seat"] == "seat0"]


def end(pid):
    """Ends a program started to stay, if it started."""
    if pid:
        os.kill(int(pid), signal.SIGTERM)


def polkit_answer(action, pid):
    """What polkit answers for an action asked by a process, without asking anyone: one of pkcheck's exit codes."""
    return subprocess.run(["pkcheck", "-a", action, "-p", pid], capture_output=True, check=False).returncode


class Test:
    """The checks, in the order of the description above."""

    def __init__(self, password):
        self.password = password
        self.session = Session()
        self.failed = 0

    def check(self, what, expected, read, seconds=15):
        """Waits for a value and says when it is another."""
        value = until(expected, read, seconds)
        if value != expected:
            self.failed += 1
            print(f"BAD {what}: {value!r}, not {expected!r}", flush=True)

    def lock(self):
        """Locks the screen and waits for it to take the keyboard."""
        self.session.ipc("lock", "lock")
        self.check("the lock", "true", self.session.locked)
        time.sleep(1)

    def sudo(self, password):
        """Whether sudo takes a password, asked once."""
        command = ["sudo", "-k", "-S", "-p", "", "true"]
        return self.session.run(*command, input=password + "\n").returncode == 0

    def polkit(self, password):
        """Whether the shell's administrator prompt takes a password for pkexec, run from the session."""
        answer, _ = self.session.started("pkexec true")
        self.session.type(password)
        # A refusal asks again; Escape gives up.
        if until(True, lambda: answer() is not None, 6) is not True:
            self.session.run("wtype", "-k", "Escape")
        if until(True, lambda: answer() is not None) is not True:
            return None
        return answer() == "0"

    def count(self):
        """The count after wrong passwords and the right one."""
        self.lock()
        for number in (1, 2):
            self.session.type(WRONG)
            self.check(f"the count after wrong password {number}", number, wrong_passwords)
            time.sleep(3)
        self.check("the lock after wrong passwords", "true", self.session.locked)
        self.session.type(self.password)
        self.check("the lock after the right password", "false", self.session.locked)
        self.check("the count after the right password", 0, wrong_passwords)

    def limit(self):
        """The limit the three share, and its end."""
        self.check("the installer's limit", LIMIT, configured, 0)
        text = FAILLOCK.read_text().replace(f"unlock_time = {LIMIT['unlock_time']}", f"unlock_time = {SHORT_LOCK}")
        FAILLOCK.write_text(text)
        # Or its second question, left without an answer, would count as well.
        pathlib.Path("/etc/sudoers.d/test-lock").write_text("Defaults passwd_tries=1\n")
        self.check("polkit with the right password", True, lambda: self.polkit(self.password), 0)
        self.check("polkit with a wrong password", False, lambda: self.polkit(WRONG), 0)
        self.check("the count after polkit", 1, wrong_passwords)
        self.check("sudo with a wrong password", False, lambda: self.sudo(WRONG), 0)
        self.check("the count after sudo", 2, wrong_passwords)
        self.lock()
        for number in range(3, int(LIMIT["deny"]) + 1):
            self.session.type(WRONG)
            self.check(f"the count after wrong password {number}", number, wrong_passwords)
            time.sleep(3)
        reached = time.monotonic()
        self.session.type(self.password)
        time.sleep(4)
        self.check("the lock at the limit, the password right", "true", self.session.locked, 0)
        self.check("sudo at the limit, the password right", False, lambda: self.sudo(self.password), 0)
        if time.monotonic() - reached > SHORT_LOCK:
            self.failed += 1
            print("BAD the refusals took longer than the limit lasts, so they show nothing", flush=True)
        time.sleep(max(0, reached + SHORT_LOCK + 2 - time.monotonic()))
        self.session.type(self.password)
        self.check("the lock after the limit's time", "false", self.session.locked)
        self.check("the count after the limit's time", 0, wrong_passwords)

    def stop(self):
        """The shell stopping, unlocked and then behind a second lock."""
        service = ("systemctl", "--user")
        self.session.run(*service, "stop", "hyprdora-shell.service")
        time.sleep(5)
        self.check("the session after a stop without a lock", ["user"], screen_sessions, 0)
        self.session.run(*service, "start", "hyprdora-shell.service")
        self.check("the shell started again", "false", self.session.locked, 30)
        self.lock()
        self.check("the marker of a lock", True, self.session.marker)
        filling = self.session.runtime / "test-lock-full"
        full = self.session.run("dd", "if=/dev/zero", f"of={filling}", "bs=4k")
        self.check("dd filling the folder", True, lambda: full.returncode != 0, 0)
        self.session.type(self.password)
        self.check("the first unlock", "false", self.session.locked)
        self.check("the marker after it in a full folder", False, self.session.marker)
        filling.unlink()
        self.lock()
        self.session.run(*service, "stop", "hyprdora-shell.service")
        self.check("the session after a stop behind the second lock", ["greeter"], screen_sessions, 30)

    def rules(self):
        """Polkit's answers for a program of the session."""
        _, pid = self.session.started("true", stays=True)
        for action, expected in RULES.items():
            self.check(f"polkit's answer to {action}", expected, lambda action=action: polkit_answer(action, pid), 0)
        end(pid)

    def prompt(self):
        """The administrator prompt given up, and after a wrong password."""
        answer, _ = self.session.started("pkexec true")
        self.check("the prompt for pkexec", True, self.session.prompt, 0)
        self.session.run("wtype", "-k", "Escape")
        self.check("pkexec after Escape", "126", answer)
        self.check("the prompt after Escape", False, self.session.prompt)
        self.check("the count after Escape", 0, wrong_passwords)
        answer, _ = self.session.started("pkexec true")
        self.session.type(WRONG)
        self.check("the count after a wrong password", 1, wrong_passwords)
        time.sleep(3)
        self.check("pkexec after a wrong password", None, answer, 0)
        self.check("the prompt after a wrong password", True, self.session.prompt, 0)
        self.session.run("wtype", "-k", "Escape")
        self.check("pkexec after the wrong password and Escape", "126", answer)
        self.check("the prompt after that Escape", False, self.session.prompt)

    def kept(self):
        """The password for an install kept for its program, and a request given up."""
        answer, program = self.session.started(f"pkcheck -u -a {INSTALL} -p $$", stays=True)
        self.check("the prompt for an install", True, self.session.prompt, 0)
        self.session.type(self.password)
        self.check("the install with the password", str(ALLOWED), answer)
        self.check("the same program's second install", ALLOWED, lambda: polkit_answer(INSTALL, program), 0)
        for action in ("org.freedesktop.Flatpak.app-install", "org.rpm.dnf.v0.rpm.Repo.confirm_key"):
            self.check(f"the same program's {action}", ASKS, lambda action=action: polkit_answer(action, program), 0)
        _, other = self.session.started("true", stays=True)
        self.check("another program's install", ASKS, lambda: polkit_answer(INSTALL, other), 0)
        end(other)
        end(program)
        uninstall = "org.freedesktop.Flatpak.app-uninstall"
        answer, program = self.session.started(f"pkcheck -u -a {uninstall} -p $$", stays=True)
        self.check("the prompt for a Flatpak removal", True, self.session.prompt, 0)
        self.session.run("wtype", "-k", "Escape")
        self.check("a Flatpak removal given up", str(GIVEN_UP), answer)
        self.check("the program's removal after that", ASKS, lambda: polkit_answer(uninstall, program), 0)
        end(program)

    def crash(self):
        """The shell crashing, unlocked and then behind a lock."""
        before = self.session.pid()
        self.session.run("kill", "-SEGV", before)
        self.check("a new shell after a crash without a lock", True, lambda: self.session.pid() not in {"", before}, 30)
        self.check("the lock after it", "false", self.session.locked, 30)
        self.check("the session after it", ["user"], screen_sessions, 0)
        self.lock()
        self.check("the marker of a lock", True, self.session.marker)
        answers = set()

        def ended():
            answers.add(self.session.locked())
            return screen_sessions()

        self.session.run("kill", "-SEGV", self.session.pid())
        self.check("the session after a crash behind a lock", ["greeter"], ended, 30)
        self.check("the shell unlocked after that crash", False, lambda: "false" in answers, 0)


def in_machine(part):
    """Runs the checks of a part, the account's password on standard input, and returns an exit code."""
    if os.geteuid() != 0 or subprocess.run(["systemd-detect-virt", "--quiet", "--vm"], check=False).returncode != 0:
        print("only as root in a test machine; see the usage above", file=sys.stderr)
        return 2
    test = Test(sys.stdin.readline().rstrip("\n"))
    test.check("the shell after its start", "false", test.session.locked, 60)
    if part == "lock":
        test.count()
        test.limit()
        test.stop()
    else:
        test.rules()
        test.prompt()
        test.kept()
        test.crash()
    print(f"{part}: {test.failed} checks failed" if test.failed else f"{part}: ok")
    return 1 if test.failed else 0


# As the tester, so that nothing asks sudo, which would make the file itself.
COUNTED = f"for _ in {{1..60}}; do [ ! -e /run/faillock/{USER} ] || exit 0; sleep 1; done; exit 1"


def main():
    """Copies the machine, tests in it and puts it back; returns an exit code."""
    if len(sys.argv) == 3 and sys.argv[1] == "--in-machine" and sys.argv[2] in PARTS:
        return in_machine(sys.argv[2])
    if sys.argv[1:]:
        print(__doc__)
        return 2
    # Beside this file here, but not in the machine, where this one is alone.
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    from test_vm import MACHINE, copied, vm

    saved = MACHINE / "password"
    password = saved.read_text().strip() if saved.exists() else USER
    with copied("test-lock"):
        if vm("start") != 0 or vm("packages") != 0 or vm("push", __file__) != 0 or vm("reboot") != 0:
            return 1
        counted = vm("ssh", COUNTED) == 0
        if not counted:
            print("BAD the file of wrong passwords after the login by itself: missing", flush=True)
        script = f"/var/tmp/{pathlib.Path(__file__).name}"  # noqa: S108
        passed = counted
        for part in PARTS:
            if part != PARTS[0] and vm("reboot") != 0:
                return 1
            # On standard input, so it is in no command's arguments.
            command = f"printf '%s\\n' {shlex.quote(password)} | python3 -I {script} --in-machine {part}\n"
            passed = vm("root", input=command, text=True) == 0 and passed
        return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
