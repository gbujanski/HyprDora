"""The tester's graphical session in the encrypted test machine, for the tests of a whole system that run in it as root.

Pushed into the machine beside the test that imports it.
"""

import json
import pathlib
import pwd
import subprocess
import sys
import time

USER = "tester"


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
        pid, answer = self.runtime / "test-session-pid", self.runtime / "test-session-answer"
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
        """Types a text and Enter on a virtual keyboard; the text on standard input, as runuser's command line goes
        into the journal."""
        self.run("wtype", "-", input=text)
        self.run("wtype", "-k", "Return")

    def locked(self):
        """Whether the shell says the screen is locked: "true", "false" or nothing."""
        return self.ipc("lock", "isLocked")

    def prompt(self):
        """Whether the administrator prompt is on the screen."""
        return '"hyprdora-polkit"' in self.run("hyprctl", "layers", "-j").stdout

    def sudo(self, password):
        """Whether sudo takes a password, asked once."""
        command = ["sudo", "-k", "-S", "-p", "", "true"]
        return self.run(*command, input=password + "\n").returncode == 0


class Checks:
    """Checks that go on after one fails, and count those that did."""

    def __init__(self):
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


def until(expected, read, seconds=15):
    """Reads a value until it is the one expected, and returns the last one read."""
    end = time.monotonic() + seconds
    while (value := read()) != expected and time.monotonic() < end:
        time.sleep(0.3)
    return value


def screen_sessions():
    """The classes of the sessions at the screen, such as user or greeter."""
    listed = subprocess.run(["loginctl", "list-sessions", "--json=short"], capture_output=True, text=True, check=True)
    return [s["class"] for s in json.loads(listed.stdout) if s["seat"] == "seat0"]
