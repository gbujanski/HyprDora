"""The tester's graphical session in the encrypted test machine, for the tests of a whole system that run in it as root.

Pushed into the machine beside the test that imports it.
"""

import json
import os
import pathlib
import pwd
import subprocess
import sys
import time

USER = "tester"
SHELL = pathlib.Path("/usr/share/hyprdora/shell")
SEARCHED = ("/tmp", "/var", "/run", "/home", "/root")  # noqa: S108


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

    def leaks(self, made_up, allowed=()):
        """Looks for what was made up in this start's journal and in files, and names it by what it is for.

        Args:
            made_up: each made-up text by what it is for.
            allowed: files that may hold them, such as one kept in memory.
        """
        needles = {role: forms(value) for role, value in made_up.items()}
        journal = subprocess.run(["journalctl", "--boot", "--output=export"], capture_output=True, check=True).stdout
        entries = journal.split(b"\n\n")
        found = {role: [] for role in needles}
        for path in files():
            if path not in allowed:
                for role in contained(path, needles):
                    found[role].append(path)
        for role, written in needles.items():
            sources = sorted({source(entry) for entry in entries if any(form in entry for form in written)})
            self.check(f"programs with {role} in the journal", [], lambda sources=sources: sources, 0)
            self.check(f"files with {role}", [], lambda role=role: found[role], 0)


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


def spliced(hook, file):
    """A file of the shell with a hook's handlers before its root item's end and its imports at the top, as
    tools/nested-test.sh puts them."""
    lines, added = file.read_text().splitlines(), hook.read_text().splitlines()
    joined = [line for line in added if line.startswith("import ")] + lines[:-1]
    joined += [line for line in added if not line.startswith("import ")] + ["}"]
    # A pragma comes before any import.
    pragmas = [line for line in joined if line.startswith("pragma ")]
    return "\n".join(pragmas + [line for line in joined if not line.startswith("pragma ")]) + "\n"


def splice(hooks):
    """Puts a folder of tools/test-hooks, pushed into the machine, into its shell, which has them from its next start."""
    for hook in hooks.rglob("*.qml.in"):
        file = SHELL / hook.relative_to(hooks).with_suffix("")
        file.write_text(spliced(hook, file))


def forms(text):
    """A text as files and the journal may hold it: as it is, as Qt keeps it in memory, and in the audit log's hex."""
    return text.encode(), text.encode("utf-16-le"), text.encode().hex().upper().encode()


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
    """The names of the needles a file holds in any of their forms; one that cannot be read holds none."""
    try:
        data = pathlib.Path(path).read_bytes()
    except OSError:
        return []
    return [name for name, written in needles.items() if any(form in data for form in written)]


def source(entry):
    """The program a journal entry, in journalctl's export format, comes from."""
    fields = dict(line.partition(b"=")[::2] for line in entry.splitlines() if b"=" in line)
    return (fields.get(b"SYSLOG_IDENTIFIER") or fields.get(b"_COMM") or b"?").decode(errors="replace")
