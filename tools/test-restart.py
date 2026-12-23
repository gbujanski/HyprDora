#!/usr/bin/python3 -I
"""Tests what stays when the test machine restarts: what was chosen in the shell, the sound, the time zone, a shortcut
of the user's own and notes, while the clipboard's history is gone.

Usage: tools/test-restart.py, after make rpm, with the enc machine of tools/vm.sh installed and off and one password
       at start turned on in it, which logs in by itself; about 6 minutes.
       The machine gets that package, and its shell the notes' test hooks from tools/test-hooks/notes, which a test
       needs to make and read notes; it is copied before and put back after.

What it checks before the restart, and that it stays after it:
    settings       the touchpad turned off and do not disturb turned on in the shell
    the sound      the second of two sound cards chosen as the output, its volume and its mute, which WirePlumber
                   keeps; the cards are tools/vm.sh cards', added again after the restart
    the zone       a time zone set from the session as the settings set it, without a password
    a shortcut     of the user's own, written to settings.json, bound in Hyprland
    notes          an ordinary note and a secret one, whose text is read from the keyring after the restart
    the clipboard  a text copied is in its history before the restart and gone after it, as the history is kept in
                   memory alone
Before and after the restart:
    leaks          neither the secret note's text nor the text copied is in the journal of that start or in a file
                   under /tmp, /var/tmp, /run, /var/log, /home or /root, but for the clipboard's history in memory
"""

import json
import os
import pathlib
import pwd
import secrets
import shlex
import subprocess
import sys

# Beside this file, here and in the machine, where Python's isolated mode does not look.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_session import USER, Checks, until

PARTS = ("hooks", "before", "after")
SHELL = pathlib.Path("/usr/share/hyprdora/shell")
# Where tools/vm.sh push puts the hooks, and what the test keeps between its parts: no made-up text.
HOOKS = pathlib.Path("/var/tmp/notes")  # noqa: S108
STATE = pathlib.Path("/var/tmp/test-restart.json")  # noqa: S108
ZONE = "Pacific/Auckland"
SHORTCUT = {"keys": "SUPER + F9", "name": "Restart test", "command": "true"}
VOLUME = 0.35


class Test(Checks):
    """The checks, in the order of the description above."""

    def __init__(self, values):
        super().__init__()
        self.values = values
        self.settings = pathlib.Path(pwd.getpwnam(USER).pw_dir) / ".config/hyprdora/settings.json"
        self.history_db = self.session.runtime / "cliphist/db"

    def describe(self, target, key):
        """A value from a shell service's describe."""
        return json.loads(self.session.ipc(target, "describe") or "{}").get(key)

    def saved(self):
        """What settings.json holds, empty before there is one."""
        return json.loads(self.settings.read_text()) if self.settings.exists() else {}

    def bound(self):
        """Whether Hyprland binds the user's own shortcut."""
        binds = json.loads(self.session.run("hyprctl", "binds", "-j").stdout or "[]")
        return any(b.get("key") == "F9" and b.get("modmask") == 64 for b in binds)

    def outputs(self):
        """The sound cards' outputs, by name."""
        sinks = json.loads(self.session.ipc("audio", "describe") or "{}").get("sinks", [])
        return {s["name"]: s for s in sinks if s["name"].startswith("alsa_output.")}

    def output(self, name):
        """An output's volume, to two places, and mute, None while it is missing."""
        sink = self.outputs().get(name)
        return (round(sink["volume"], 2), sink["muted"]) if sink and sink["volume"] is not None else None

    def zone(self):
        """The system's time zone."""
        command = ["timedatectl", "show", "-p", "Timezone", "--value"]
        return subprocess.run(command, capture_output=True, text=True, check=False).stdout.strip()

    def notes(self):
        """The notes as the shell lists them, by id: title and whether it is secret."""
        listed = json.loads(self.session.ipc("notes", "list") or "[]")
        return {str(n["id"]): [n["title"], n["secret"]] for n in listed}

    def secret_text(self, note):
        """A secret note's text, opened and shown as without the account's password."""
        self.session.ipc("notesview", "open", note)
        self.session.ipc("notesview", "unveil")
        return until(self.values["secret"], lambda: self.describe_view().get("text"))

    def describe_view(self):
        """The open note's state."""
        return json.loads(self.session.ipc("notesview", "state") or "{}")

    def secret_note(self):
        """Makes the secret note and returns its id; its text on standard input, as runuser's command line goes into
        the journal."""
        call = 'exec qs ipc --pid "$1" call notes make "$(cat)" true'
        return self.session.run("sh", "-c", call, "sh", self.session.pid(), input=self.values["secret"]).stdout.strip()

    def history(self):
        """The clipboard's history as a terminal's cliphist reads it."""
        return self.session.run("env", f"CLIPHIST_DB_PATH={self.history_db}", "cliphist", "list").stdout

    def chosen(self, notes):
        """The values expected of the notes made before the restart."""
        return {notes["ordinary"]: [self.values["ordinary"], False], notes["secret"]: ["", True]}

    def choose(self):
        """Chooses each thing in the shell and the session, and checks it took."""
        self.session.ipc("input", "setTouchpad", "false")
        self.session.ipc("notifications", "setDnd", "true")
        self.check("the touchpad", False, lambda: self.describe("input", "touchpadOn"))
        self.check("do not disturb", True, lambda: self.describe("notifications", "dnd"))
        self.check("the touchpad in settings.json", False, lambda: self.saved().get("touchpadEnabled"))
        # Written as the settings would be, beside what the shell saved, and renamed into place, as an editor does.
        settings = {**self.saved(), "customShortcuts": [SHORTCUT]}
        written = self.settings.with_name("settings.json.new")
        written.write_text(json.dumps(settings, indent=4) + "\n")
        os.chown(written, pwd.getpwnam(USER).pw_uid, pwd.getpwnam(USER).pw_gid)
        written.replace(self.settings)
        self.check("the shortcut in Hyprland", True, self.bound)

        subprocess.run(["modprobe", "-a", "snd-dummy", "snd-aloop"], check=True)
        until(True, lambda: len(self.outputs()) >= 2, 30)
        sink = self.describe("audio", "sink")
        name = next((n for n in sorted(self.outputs()) if n != sink), "")
        self.check("an output chosen", "true", lambda: self.session.ipc("audio", "selectSink", name), 0)
        self.check("the output", name, lambda: self.describe("audio", "sink"))
        # Each step from the volume the one before has set.
        self.session.ipc("audio", "stepVolume", "-1")
        self.check("its volume at the bottom", 0, lambda: (self.output(name) or [None])[0])
        self.session.ipc("audio", "stepVolume", str(VOLUME))
        self.check("its volume", VOLUME, lambda: (self.output(name) or [None])[0])
        self.session.ipc("audio", "toggleMute")
        self.check("its volume and mute", (VOLUME, True), lambda: self.output(name))

        self.check("the zone before", True, lambda: self.zone() != ZONE, 0)
        answer, _ = self.session.started(f"timedatectl --no-ask-password set-timezone {ZONE}")
        self.check("the zone set without a password", "0", answer)
        self.check("the zone", ZONE, self.zone)

        self.session.ipc("panel", "calendar", "notes")
        notes = {
            "ordinary": self.session.ipc("notes", "make", self.values["ordinary"], "false"),
            "secret": self.secret_note(),
        }
        self.check("the notes", self.chosen(notes), self.notes)
        self.session.ipc("panel", "close")

        self.session.run("sh", "-c", "wl-copy >/dev/null 2>&1", input=self.values["copied"])
        self.check("the text copied in the history", True, lambda: self.values["copied"] in self.history())
        STATE.write_text(json.dumps({"output": name, "notes": notes}))

    def kept(self):
        """Checks that each thing chosen before the restart is still there."""
        state = json.loads(STATE.read_text())
        self.check("the touchpad", False, lambda: self.describe("input", "touchpadOn"))
        self.check("do not disturb", True, lambda: self.describe("notifications", "dnd"))
        self.check("the shortcut in Hyprland", True, self.bound)

        subprocess.run(["modprobe", "-a", "snd-dummy", "snd-aloop"], check=True)
        self.check("the output", state["output"], lambda: self.describe("audio", "sink"), 30)
        self.check("its volume and mute", (VOLUME, True), lambda: self.output(state["output"]))

        self.check("the zone", ZONE, self.zone, 0)

        self.session.ipc("panel", "calendar", "notes")
        self.check("the notes", self.chosen(state["notes"]), self.notes)
        secret = state["notes"]["secret"]
        self.check("the secret note's text", self.values["secret"], lambda: self.secret_text(secret), 0)
        self.session.ipc("panel", "close")

        self.check("the text copied in the history", False, lambda: self.values["copied"] in self.history(), 0)


def spliced(hook, file):
    """A file of the shell with a hook's handlers before its root item's end and its imports at the top, as
    tools/nested-test.sh puts them."""
    lines, added = file.read_text().splitlines(), hook.read_text().splitlines()
    joined = [line for line in added if line.startswith("import ")] + lines[:-1]
    joined += [line for line in added if not line.startswith("import ")] + ["}"]
    # A pragma comes before any import.
    pragmas = [line for line in joined if line.startswith("pragma ")]
    return "\n".join(pragmas + [line for line in joined if not line.startswith("pragma ")]) + "\n"


def in_machine(part):
    """Runs the checks of a part, its values on standard input, and returns an exit code."""
    if os.geteuid() != 0 or subprocess.run(["systemd-detect-virt", "--quiet", "--vm"], check=False).returncode != 0:
        print("only as root in a test machine; see the usage above", file=sys.stderr)
        return 2
    values = json.loads(sys.stdin.readline())
    if part == "hooks":
        for hook in HOOKS.rglob("*.qml.in"):
            file = SHELL / hook.relative_to(HOOKS).with_suffix("")
            file.write_text(spliced(hook, file))
        return 0
    test = Test(values)
    test.check("the shell after its start", "false", test.session.locked, 60)
    if part == "before":
        test.choose()
    else:
        test.kept()
    test.leaks(values["made_up"], allowed={str(test.history_db)})
    print(f"{part}: {test.failed} checks failed" if test.failed else f"{part}: ok")
    return 1 if test.failed else 0


def main():
    """Copies the machine, tests in it and puts it back; returns an exit code."""
    if len(sys.argv) == 3 and sys.argv[1] == "--in-machine" and sys.argv[2] in PARTS:
        return in_machine(sys.argv[2])
    if sys.argv[1:]:
        print(__doc__)
        return 2
    # Here, but not in the machine, which gets only this file, test_session.py and the hooks.
    import test_session
    from test_vm import REPO, copied, vm

    values = {"ordinary": f"note {secrets.token_hex(8)}", "secret": f"sn-{secrets.token_hex(8)}"}
    values["copied"] = f"cp-{secrets.token_hex(8)}"
    values["made_up"] = {"the secret note's text": values["secret"], "the text copied": values["copied"]}
    script = f"/var/tmp/{pathlib.Path(__file__).name}"  # noqa: S108

    def part(name):
        # On standard input, so they are in no command's arguments.
        command = f"printf '%s\\n' {shlex.quote(json.dumps(values))} | python3 -I {script} --in-machine {name}\n"
        return vm("root", input=command, text=True) == 0

    with copied("test-restart"):
        pushed = (__file__, test_session.__file__, REPO / "tools/test-hooks/notes")
        if vm("start") != 0 or vm("packages") != 0 or vm("push", *pushed) != 0:
            return 1
        if not part("hooks") or vm("reboot") != 0:
            return 1
        before = part("before")
        if vm("reboot") != 0:
            return 1
        return 0 if part("after") and before else 1


if __name__ == "__main__":
    sys.exit(main())
