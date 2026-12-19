"""A hook of Claude Code and Codex that keeps an agent's work off the author's running system.

It refuses a shell command that would act on the computer or the running session (turn it off, change its
settings, network, sound, packages or services, drive its Hyprland or shell, end its programs), and a write
to a file outside the folders the agent works in. Reading stays allowed, but for keys and passwords. What has to act on a system goes through
tools/nested-test.sh or tools/vm.sh, which can only reach the test's sandbox or the test machine; what they are
given to run there is not looked at.

Reads the hook's JSON on standard input and answers with a refusal and its reason, or says nothing. A command
it cannot read, or a fault of its own, is refused too. It catches mistakes; it is no wall against a program
written to get around it.
"""

import ast
import fnmatch
import json
import os
import re
import sys
from pathlib import Path

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import edited_files

REPO = Path(__file__).resolve().parent.parent
HOME = Path.home()
# Where an agent may write: the repository, Claude's own notes, the author's report files and its scratchpad.
WRITABLE = (REPO, HOME / ".claude" / "projects", Path(f"/tmp/claude-{os.getuid()}"))  # noqa: S108
# Where the author's keys and passwords are, which are not read either.
SECRETS = (HOME / ".ssh", HOME / ".gnupg", HOME / ".local" / "share" / "keyrings")
REPORTS = re.compile(re.escape(str(HOME / "repos")) + r"/HyprDora-[^/]+\.md")
DEVICES = {"/dev/null", "/dev/stdout", "/dev/stderr", "/dev/tty"}
# These reach only the sandbox or the test machine, whatever they are given.
SANDBOXED = {REPO / "tools" / name for name in ("nested-test.sh", "vm.sh", "test-boot-unlock.py", "test-firmware-binding.py")}
# What would lead them out: the author's USB devices, and the sandbox's own mark.
AUTHORS_VARIABLES = {"USB", "NESTED_SANDBOX"}
# The shell's and the package's helpers, which act on the system they run on.
HELPERS = [REPO / "shell" / "scripts", REPO / "configs", REPO / "kickstart", REPO / "bin", Path("/usr/libexec/hyprdora")]
MAKE_DENIED = {"install", "dev", "deps", "deps-lint", "deps-unit", "deps-rpm", "deps-test", "deps-secrets", "deps-iso", "iso"}

SHELLS = {"sh", "bash", "zsh", "dash"}
# Programs that run the command after their own options; the number of plain arguments that come before it.
WRAPPERS = {
    "env": 0, "nohup": 0, "setsid": 0, "time": 0, "timeout": 1, "nice": 0, "ionice": 0, "stdbuf": 0, "exec": 0,
    "command": 0, "builtin": 0, "xargs": 0, "flock": 1, "strace": 0, "noglob": 0,
}
# Their options whose value is the next word.
WRAPPER_VALUES = {
    "env": {"-u", "-C"}, "timeout": {"-k", "-s"}, "nice": {"-n"}, "ionice": {"-c", "-n", "-p"}, "time": {"-f", "-o"},
    "stdbuf": {"-i", "-o", "-e"}, "exec": {"-a"}, "xargs": {"-n", "-I", "-P", "-L", "-d", "-s", "-a", "-E"},
    "strace": {"-o", "-e", "-p", "-s"}, "flock": {"-w", "-E"},
}
KEYWORDS = {"coproc", "if", "then", "else", "elif", "do", "while", "until", "!", "{", "}", "fi", "done", "esac"}

DENIED_NAMES = (
    "poweroff reboot shutdown halt init telinit sudo su doas pkexec run0 systemd-run "
    "wtype ydotool dotool xdotool hyprlock hypridle hyprpaper dbus-send dbus-run-session dbus-launch dbus-daemon "
    "pkill killall secret-tool gnome-keyring-daemon notify-send wl-copy xdg-open "
    "umount rmmod insmod wipefs parted sfdisk sgdisk cryptsetup swapoff "
    "akmods plymouth plymouthd passwd chpasswd chsh chfn usermod useradd userdel groupmod groupadd groupdel "
    "authselect visudo at batch btmgmt setenforce semodule setsebool loadkeys chvt "
    "lpadmin cancel qemu-system-x86_64 qemu-kvm swtpm bwrap hyprdora hyprdora-shell "
    "gtk-launch dex zenity fusermount fusermount3"
)
DENIED = set(DENIED_NAMES.split())
# Programs allowed only with one of these as their first plain argument; "" stands for none.
READS = {
    "systemctl": "help status show cat is-active is-enabled is-failed is-system-running list-units list-unit-files "
    "list-timers list-sockets list-paths list-automounts list-machines list-dependencies list-jobs get-default show-environment",
    "loginctl": " list-sessions list-users list-seats show-session show-user show-seat session-status user-status "
    "seat-status",
    "hyprctl": "version monitors clients binds devices workspaces activewindow activeworkspace layers getoption "
    "configerrors instances systeminfo animations cursorpos splash layouts globalshortcuts rollinglog "
    "workspacerules descriptions locked submap decorations getprop plugin",
    "busctl": " list status tree introspect get-property monitor capture",
    "gdbus": "introspect monitor wait help",
    "bluetoothctl": "show list devices info",
    "wpctl": "status inspect get-volume",
    "pactl": "list info stat subscribe get-default-sink get-default-source get-sink-volume get-sink-mute "
    "get-source-volume get-source-mute",
    "ddcutil": "detect getvcp capabilities environment",
    "brightnessctl": "info get",
    "gsettings": "get list-schemas list-keys list-children list-recursively range describe monitor writable",
    "dconf": "read list dump watch",
    "timedatectl": " status show timesync-status show-timesync list-timezones",
    "localectl": " status list-locales list-keymaps list-x11-keymap-layouts list-x11-keymap-variants",
    "hostnamectl": " status",
    "flatpak": "list info remotes remote-ls remote-info search permissions permission-show history ps documents",
    "udisksctl": "info dump status monitor",
    "snapper": "list list-configs status diff get-config",
    "bootctl": " status list is-installed kernel-identify kernel-inspect",
    "fwupdmgr": "get-devices get-updates get-history get-releases get-remotes security",
    "powerprofilesctl": " get list",
    "cliphist": "list decode",
    "gio": "info list cat tree mime monitor help version",
    "udevadm": "info monitor test",
    "mokutil": "",
    "resolvectl": " status query statistics",
    "amixer": "scontrols scontents controls contents info sget get cget",
    "pw-cli": "ls list-objects info dump",
    "uwsm": "check",
    "rfkill": "list",
    "playerctl": "status metadata",
    "tmux": "ls list-sessions list-windows list-panes has-session show-options capture-pane",
}
DNF_MANAGERS = ("dnf", "dnf5", "yum")
# Verbs that start a transaction, harmless with --assumeno, and the options that only print settings.
DNF_TRANSACTIONS = {"upgrade", "update", "install", "reinstall", "remove", "downgrade", "distro-sync", "swap", "autoremove"}
DNF_DUMPS = {"--dump-main-config", "--dump-repo-config", "--dump-variables"}
for manager in DNF_MANAGERS:
    READS[manager] = (
        "list info search repoquery check-upgrade check-update check provides download advisory changelog repolist "
        "repoinfo history leaves needs-restarting repo group environment module copr offline versionlock"
    )
READS = {name: set(verbs.split(" ")) for name, verbs in READS.items()}
# Of those, the ones that read only with one of these after them.
DNF_SUBVERBS = {
    "history": {"list", "info"}, "repo": {"list", "info"}, "group": {"list", "info"}, "environment": {"list", "info"},
    "module": {"list", "info"}, "copr": {"list"}, "offline": {"status", "log"}, "versionlock": {"list"},
}
# Options of those programs whose value is the next word.
VALUES = {
    "systemctl": {"-p", "-P", "-t", "-n", "-o", "-H", "-M", "--property", "--type", "--state"},
    "loginctl": {"-p", "-n", "-o"},
    "hyprctl": {"-i", "--instance"},
    "busctl": {"--address", "--match", "--timeout"},
    "gdbus": {"--dest", "--object-path"},
    "brightnessctl": {"-d", "-c"},
    "ddcutil": {"--bus", "--display"},
    "bluetoothctl": {"--timeout", "-t"},
    "timedatectl": {"-p"},
    "udisksctl": {"-b", "-p"},
    "snapper": {"-c"},
    "rfkill": {"-o", "--output"},
    "playerctl": {"-p", "--player", "-i", "--ignore-player", "-f", "--format"},
}
for manager in DNF_MANAGERS:
    VALUES[manager] = {"--repo", "--repoid", "--enablerepo", "--disablerepo", "--setopt", "-x", "--exclude", "--releasever"}
# Programs whose harmless calls are told by their options instead.
OPTIONS = {
    "Hyprland": {"--verify-config", "--version", "--help", "--systeminfo"},
    "start-hyprland": {"--version", "--help"},
    "quickshell": {"--version", "--help"},
    "grubby": {"--info", "--default-kernel", "--default-index"},
    "modprobe": {"-n", "--dry-run", "--show-depends", "-c", "--showconfig"},
    "efibootmgr": {"-v"},
    "crontab": {"-l"},
    "mokutil": {"--sb-state", "--list-enrolled", "--list-new"},
    "fwupdmgr": {"--version"},
    "systemd-cryptenroll": {"--version", "--help"},
    "firewall-cmd": {"--state", "--list-all", "--list-all-zones", "--get-active-zones", "--get-zones", "--get-default-zone",
                     "--list-ports", "--list-services", "--list-interfaces", "--list-sources", "--list-rich-rules",
                     "--get-services", "--info-zone", "--info-service", "--permanent"},
    "systemd-inhibit": {"--list"},
    "swapon": {"--show"},
    "dracut": {"--list-modules"},
    "fdisk": {"-l", "--list"},
    "chage": {"-l", "--list"},
    "playerctl": {"-l", "--list-all"},
    "kdeconnect-cli": {"-l", "--list-devices", "-a", "--list-available", "--id-only", "--name-only"},
}

# Of these, one harmless option does not make the others so.
STRICT = {
    "grubby", "efibootmgr", "crontab", "firewall-cmd", "mokutil", "systemd-inhibit", "swapon", "dracut", "fdisk", "chage", "kdeconnect-cli",
    "systemd-cryptenroll",
}
# Programs that change the files they are given; sed and perl only with -i.
WRITERS = {"rm", "rmdir", "mv", "touch", "truncate", "shred", "tee", "chmod", "chown", "cp", "ln", "sed", "perl"}
# Programs that read every file of a folder, with the options that make them do so; rg and ag always do.
RECURSIVE = {
    "grep": r"-[a-zA-Z]*[rR]|--recursive|--dereference-recursive|-d$|-d?recurse$|--directories", "rg": "", "ag": "",
    "zip": r"-[a-zA-Z]*r|--recurse", "cp": r"-[a-zA-Z]*[rRa]|--recursive|--archive",
    "rsync": r"-[a-zA-Z]*[ra]|--recursive|--archive", "scp": r"-[a-zA-Z]*r", "diff": r"-[a-zA-Z]*r|--recursive",
    "tar": r"-[a-zA-Z]*[cru]|--create|--append|--update",
}
RECURSIVE["egrep"] = RECURSIVE["fgrep"] = RECURSIVE["grep"]
SEARCHES = {"grep", "egrep", "fgrep", "rg", "ag"}
# Programs that find or xargs may run on any file, as they do not print what is in it.
NAMES_ONLY = {"ls", "stat", "du", "file", "echo", "printf", "basename", "dirname", "realpath", "readlink", "rpm", "test", "["}
DECLARATIONS = {"export", "declare", "typeset", "readonly", "local"}
GIT_READS = {
    "log", "show", "status", "diff", "ls-files", "ls-tree", "rev-parse", "branch", "remote", "blame", "grep", "describe",
    "cat-file",
}


class Denied(Exception):
    """What a command would do that an agent may not."""


class Unreadable(Exception):
    """The command is not one this file can follow."""


def without_heredocs(text):
    """Takes the bodies of heredocs out of a command.

    Returns:
        The command without them, and [(the line that opens one, its body, whether the shell expands it)].
    """
    kept, bodies = [], []
    lines = text.split("\n")
    i = 0
    while i < len(lines):
        line = lines[i]
        kept.append(line)
        i += 1
        for match in re.finditer(r"(?<!<)<<(-?)\s*(['\"\\]?)([A-Za-z_]\w*)['\"]?", line):
            dash, quote, word = match.groups()
            end = next((j for j in range(i, len(lines)) if (lines[j].lstrip("\t") if dash else lines[j]) == word), None)
            if end is None:
                continue
            bodies.append((line[: match.start()] + line[match.end() :], "\n".join(lines[i:end]), not quote))
            i = end + 1
    return "\n".join(kept), bodies


def closing(text, start):
    """Finds the parenthesis that closes a substitution whose text starts at start."""
    depth, i, quote = 1, start, ""
    while i < len(text):
        c = text[i]
        if c == "\\" and quote != "'":
            i += 1
        elif quote:
            if c == quote:
                quote = ""
            elif quote == '"' and text.startswith("$(", i):
                i = closing(text, i + 2)
        elif c in "'\"":
            quote = c
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise Unreadable("an open substitution")


class Reader:
    """Splits shell text into commands, each a list of words, with the variables it knows filled in."""

    def __init__(self, text, variables):
        self.text = text
        self.variables = variables
        # Commands as [words], redirections into files as [">", path].
        self.commands = []
        self.inner = []

    def variable(self, i):
        """Reads the variable at i.

        Returns:
            Its value, or a "$" where it is not known, and where the text goes on.
        """
        match = re.compile(r"\$(?:\{(\w+)\}|(\w+))").match(self.text, i)
        if match:
            return self.variables.get(match[1] or match[2], "$"), match.end()
        if self.text.startswith("${", i):
            # A default value can run a command of its own.
            while i < len(self.text) and self.text[i] != "}":
                if self.text.startswith("$(", i):
                    end = closing(self.text, i + 2)
                    self.inner.append(self.text[i + 2 : end])
                    i = end
                i += 1
            return "$", i + 1
        return "$", i + 1

    def read(self):
        """Reads all of the text."""
        text, i = self.text, 0
        words, word, started, quote, redirect = [], "", False, "", ""

        def end_word():
            nonlocal word, started, redirect
            if not started:
                return
            if redirect == "text":
                redirect = ""
            elif redirect:
                self.commands.append([">", word])
                redirect = ""
            else:
                words.append(word)
            word, started = "", False

        def end_command():
            nonlocal words
            end_word()
            if words:
                self.commands.append(words)
                match = re.fullmatch(r"(\w+)=(.*)", words[-1], re.DOTALL)
                if match and all(re.match(r"\w+=", w) or w in DECLARATIONS for w in words):
                    for assignment in words:
                        name, _, value = assignment.partition("=")
                        if _:
                            self.variables[name] = value
            words = []

        while i < len(text):
            c = text[i]
            if c == "\\" and quote != "'":
                following = text[i + 1 : i + 2]
                if following != "\n":
                    word += following if not quote or following in '"\\$`' else c + following
                    started = True
                i += 2
                continue
            if quote == "'":
                if c == "'":
                    quote = ""
                else:
                    word += c
            elif text.startswith(("$((", "$("), i):
                end = closing(text, i + 2)
                self.inner.append(text[i + 2 : end])
                word += "$"
                started = True
                i = end
            elif c == "`":
                end = text.find("`", i + 1)
                if end < 0:
                    raise Unreadable("an open backtick")
                self.inner.append(text[i + 1 : end])
                word += "$"
                started = True
                i = end
            elif text.startswith("$'", i) and not quote:
                # C-style quoting, where a backslash hides a quote.
                match = re.compile(r"\$'((?:[^'\\]|\\.)*)'", re.DOTALL).match(text, i)
                if not match:
                    raise Unreadable("an open quote")
                word += match[1]
                started = True
                i = match.end()
                continue
            elif c == "$":
                value, i = self.variable(i)
                word += value
                started = True
                continue
            elif quote == '"':
                if c == '"':
                    quote = ""
                else:
                    word += c
            elif c in "'\"":
                quote = c
                started = True
            elif c == "#" and not started:
                while i < len(text) and text[i] != "\n":
                    i += 1
                continue
            elif c in " \t\r":
                end_word()
            elif text.startswith(("<(", ">("), i):
                end = closing(text, i + 2)
                self.inner.append(text[i + 2 : end])
                word += "$"
                started = True
                i = end
            elif c in "<>" or text.startswith("&>", i):
                if word.isdigit():
                    word, started = "", False
                end_word()
                match = re.compile(r"&?>>?\|?|<+").match(text, i)
                i = match.end()
                if text.startswith("&", i) and re.match(r"&[\d-]", text[i:]):
                    i += 2
                elif ">" in match[0]:
                    redirect = "file"
                elif match[0] == "<<<":
                    redirect = "text"
                continue
            elif c in ";&|()\n":
                end_command()
                if c in "()":
                    self.commands.append([c])
            else:
                word += c
                started = True
            i += 1
        if quote:
            raise Unreadable("an open quote")
        end_command()


class Guard:
    """Checks one command, following the folder it is in and the variables it sets."""

    def __init__(self, cwd):
        self.cwd = Path(cwd)
        self.variables = {"HOME": str(HOME), "PWD": str(cwd)}
        self.depth = 0
        # What the command looked for: processes, and the folders find went through.
        self.looked_up = False
        self.searched = []
        # Whether a heredoc, which is read too, is what a shell gets to run.
        self.shell_heredoc = False
        # Whether a heredoc, checked by itself, is the patch apply_patch gets.
        self.patch_heredoc = False
        # Files a heredoc writes in this command, by name, as they are not there yet when it is checked.
        self.written = {}

    def path(self, word):
        """The file a word names, or None when it holds something not known."""
        if word.startswith("~"):
            word = os.path.expanduser(word)
        if "$" in word:
            return None
        return Path(os.path.realpath(self.cwd / word))

    def read(self, word):
        """Refuses a word that names a place where keys and passwords are, also as an option's value, after curl's
        @ or file://, or by a pattern that matches the place."""
        for name in {word, *re.split(r"file://|[=@:,{}]", word)}:
            if not name:
                continue
            # What comes before an unknown part still tells the place.
            parts = Path(os.path.normpath(self.cwd / os.path.expanduser(name.partition("$")[0]))).parts
            real = self.path(name.partition("$")[0])
            for place in SECRETS:
                if (len(parts) >= len(place.parts) and self.leads(parts, place)) or real == place or place in real.parents:
                    raise Denied(f"{place} is where the author's keys and passwords are")

    @staticmethod
    def leads(parts, place):
        """Whether a path's parts, patterns among them, match a place's, as far as both go."""
        return all(
            fnmatch.fnmatchcase(own, part) and not (own.startswith(".") and part[0] in "*?[")
            for own, part in zip(place.parts, parts, strict=False)
        )

    def read_all(self, folders):
        """Refuses reading every file of a folder that holds keys and passwords further down. An option that leaves
        them out does not count, as whether it does cannot be told for sure."""
        for folder in folders:
            if folder.startswith("$"):
                continue
            # An unknown part may be any name.
            known = os.path.expanduser(folder).replace("$", "*")
            parts = Path(os.path.normpath(self.cwd / known)).parts
            for place in SECRETS:
                if self.leads(parts, place):
                    raise Denied(f"it reads all of {folder}, where {place} holds the author's keys and passwords; take a "
                                 "folder further down")

    def reads_all(self, name, args, plain):
        """Checks the folders a program reads whole."""
        if name == "git":
            if plain[:1] == ["grep"] and "--no-index" in args:
                self.read_all(plain[1:] or ["."])
            return
        # tar takes its first letters without a dash too.
        letters = name == "tar" and re.match(r"[a-zA-Z]*[cru]", "".join(args[:1]))
        if name not in RECURSIVE or not (letters or any(re.match(RECURSIVE[name], a) for a in args)):
            return
        if name in SEARCHES:
            given = any(re.match(r"-[a-zA-Z]*[ef]|--regexp|--file", a) for a in args)
            # The first is what is searched for, unless an option gives it.
            self.read_all(plain[0 if given else 1 :] or ["."])
        elif name in {"cp", "scp", "rsync"} and not any(re.match(r"-t|--target-directory", a) for a in args):
            self.read_all(plain[:-1])
        else:
            self.read_all(plain)

    def patch(self, text):
        """Checks a patch in Codex's format, each file of which has to be one the agent may write."""
        names = edited_files.in_patch(text)
        if not names:
            raise Unreadable("a patch that names no file")
        for name in names:
            self.write(name)

    def write(self, word):
        """Refuses a write to a file outside the folders the agent works in."""
        path = self.path(word)
        if path is None:
            # The folders before the unknown part still tell the place.
            start = re.split(r"\$", word, maxsplit=1)[0]
            if start and (not start.startswith("/tmp/") or start.count("/") > 2):  # noqa: S108
                folder = self.path(start[: start.rfind("/") + 1] or ".")
                if not any(folder == root or root in folder.parents for root in WRITABLE):
                    raise Denied(f"it changes something in {folder}, outside the repository and the scratchpad")
            return
        literal = os.path.normpath(self.cwd / os.path.expanduser(word))
        if literal in DEVICES or literal.startswith("/dev/fd/"):
            return
        if not (any(path == root or root in path.parents for root in WRITABLE) or REPORTS.fullmatch(str(path))):
            raise Denied(f"it changes {path}, outside the repository and the scratchpad")

    def shell(self, text):
        """Checks shell text: every command in it, and every one inside those."""
        self.depth += 1
        if self.depth > 12:
            raise Unreadable("too many commands inside each other")
        text, heredocs = without_heredocs(text)
        reader = Reader(text, self.variables)
        reader.read()
        for opener, body, _ in heredocs:
            for target in re.findall(r">>?\s*['\"]?([^\s;&|'\"]+)", opener):
                self.written[os.path.basename(target)] = body
        folder = self.cwd
        for inner in reader.inner:
            self.shell(inner)
            self.cwd = folder
        around = self.shell_heredoc, self.patch_heredoc
        self.shell_heredoc = any(SHELLS & set(re.split(r"[\s;&|()/]+", opener)) for opener, _, _ in heredocs)
        self.patch_heredoc = any("apply_patch" in re.split(r"[\s;&|()]+", opener) for opener, _, _ in heredocs)
        # A cd inside parentheses ends with them.
        folders = []
        for words in reader.commands:
            if words == ["("]:
                folders.append(self.cwd)
            elif words == [")"]:
                self.cwd = folders.pop() if folders else self.cwd
            else:
                self.command(words)
        self.shell_heredoc, self.patch_heredoc = around
        for opener, body, expanded in heredocs:
            self.heredoc(opener, body, expanded)
        self.depth -= 1

    def heredoc(self, opener, body, expanded):
        """Checks what a heredoc gives a program to run on the computer itself."""
        if expanded:
            for match in re.finditer(r"(?<!\\)\$\((?!\()", body):
                self.shell(body[match.end() : closing(body, match.end())])
        # What opens it may go on over other lines, so it is read leniently.
        words = re.split(r"[\s;&|()]+", re.sub(r"['\"]", "", opener))
        if any(self.sandboxed(w) for w in words):
            return
        names = {os.path.basename(w) for w in words}
        if names & SHELLS:
            self.shell(body)
        elif "apply_patch" in names:
            self.patch(body)
        elif any(re.fullmatch(r"python[\d.]*", n) for n in names):
            self.python(body)

    def sandboxed(self, word):
        """Whether a word is one of the scripts that reach only a sandbox or a test machine."""
        path = self.path(word) if "/" in word else None
        return path in SANDBOXED

    def command(self, words):
        """Checks one command, what it wraps included."""
        while words and (words[0] in KEYWORDS or re.match(r"\w+\+?=", words[0])):
            name = words[0].partition("=")[0]
            if name in AUTHORS_VARIABLES:
                raise Denied(f"{name}= is the author's to set")
            words = words[1:]
        if words and words[0] == "function":
            self.command(words[2:])
            return
        if not words:
            return
        for word in words:
            self.read(word)
        if re.search(r"\s", words[0]) and not self.sandboxed(words[0]):
            # A variable that holds a whole command.
            words = words[0].split() + words[1:]
            if not words:
                return
        if words[0] == ">":
            self.write(words[1])
            return
        name, args = os.path.basename(words[0]), words[1:]
        if name in DECLARATIONS and any(a.partition("=")[0] in AUTHORS_VARIABLES for a in args):
            raise Denied("it sets a variable that is the author's")
        if self.sandboxed(words[0]):
            return
        if name == "cd":
            target = self.path(args[0]) if args else HOME
            if target is not None:
                self.cwd = target
                self.variables["PWD"] = str(target)
            return
        if name in WRAPPERS:
            self.wrapped(name, args)
        elif name in SHELLS or name in {"source", "."}:
            self.script(name, args)
        elif name == "eval":
            self.shell(" ".join(args))
        elif name == "trap":
            self.shell(args[0] if args and not args[0].startswith("-") else "")
        elif name == "watch":
            while args and args[0].startswith("-"):
                args = args[2:] if args[0] in {"-n", "--interval"} else args[1:]
            self.shell(" ".join(args))
        elif re.fullmatch(r"python[\d.]*", name):
            self.python_call(args)
        else:
            self.program(words[0], name, args)

    def wrapped(self, name, args):
        """Checks the command that a program such as timeout runs."""
        i, plain = 0, WRAPPERS[name]
        while i < len(args):
            if name == "env" and re.match(r"\w+=", args[i]):
                i += 1
            elif args[i].startswith("-") and args[i] != "-":
                if name == "env" and args[i] == "-S":
                    self.shell(" ".join(args[i + 1 :]))
                    return
                i += 2 if args[i] in WRAPPER_VALUES.get(name, ()) else 1
            elif plain:
                plain -= 1
                i += 1
            else:
                break
        if name == "flock" and args[i : i + 1] == ["-c"]:
            self.shell(" ".join(args[i + 1 :]))
            return
        if name == "xargs" and self.writes(args[i:]):
            for folder in self.searched:
                self.write(folder)
        if name == "xargs" and os.path.basename("".join(args[i : i + 1]) or "echo") not in NAMES_ONLY:
            self.read_all(self.searched)
        if name == "env" and any(a.partition("=")[0] in AUTHORS_VARIABLES for a in args[:i]):
            raise Denied("it sets a variable that is the author's")
        if name == "command" and args and args[0] in {"-v", "-V"}:
            return
        self.command(args[i:])

    @staticmethod
    def writes(words):
        """Whether a command, such as one find runs on every file, changes the files it is given."""
        name = os.path.basename("".join(words[:1]))
        in_place = any(re.match(r"-[a-zA-Z]*i|--in-place", a) for a in words[1:])
        return name in WRITERS and (name not in {"sed", "perl"} or in_place)

    def script(self, name, args):
        """Checks what a shell is started for: text after -c, or a file."""
        option = False
        for i, arg in enumerate(args):
            if option:
                option = False
                continue
            if re.fullmatch(r"[-+][a-zA-Z]*[oO]", arg):
                option = True
                continue
            if re.fullmatch(r"-[a-z]*c", arg) and name in SHELLS:
                if i + 1 < len(args):
                    self.shell(args[i + 1])
                return
            if not arg.startswith("-"):
                if "n" not in "".join(a for a in args[:i] if re.fullmatch(r"-[a-z]+", a)):
                    self.file(arg)
                return
        if name in SHELLS and not self.shell_heredoc and "--version" not in args:
            raise Denied(f"{name} runs text from elsewhere, which cannot be checked")

    def file(self, word):
        """Checks a script that a command starts."""
        path = self.path(word)
        if path is None or path in SANDBOXED:
            return
        if any(root in path.parents for root in HELPERS):
            raise Denied(f"{path.name} acts on the system it runs on")
        try:
            text = self.written.get(path.name)
            if text is None:
                if path.stat().st_size > 1_000_000:
                    return
                text = path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            return
        first = text.split("\n", 1)[0]
        if path.suffix == ".py" or "python" in first:
            self.python(text)
        elif path.suffix in {".sh", ".bash", ".zsh"} or re.match(r"#!.*\b(ba|z|da)?sh\b", first):
            # A script's own folder and arguments are not known here.
            inner = Guard(self.cwd)
            inner.depth = self.depth
            inner.shell(text)

    def python_call(self, args):
        """Checks what Python is started for."""
        for i, arg in enumerate(args):
            if arg == "-m":
                return
            if re.fullmatch(r"-[A-Za-z]*c", arg):
                self.python(args[i + 1] if i + 1 < len(args) else "")
                return
            if arg in {"-X", "-W"} or (i and args[i - 1] in {"-X", "-W"}):
                continue
            if not arg.startswith("-"):
                self.file(arg)
                return

    def python(self, text):
        """Checks the programs Python text starts, as far as they are written in it, and its way to D-Bus."""
        try:
            tree = ast.parse(text)
        except (SyntaxError, ValueError):
            return
        starts = False
        for call in ast.walk(tree):
            if isinstance(call, ast.Constant) and isinstance(call.value, str) and re.match(r"[~/]\S*$", call.value):
                self.read(call.value)
            if not isinstance(call, ast.Call):
                continue
            function = ast.unparse(call.func).rpartition(".")[2]
            if function in {"bus_get", "bus_get_sync", "new_for_bus", "new_for_bus_sync", "SystemBus", "SessionBus"}:
                raise Denied("its Python talks to the computer's D-Bus")
            texts = [a.value if isinstance(a, ast.Constant) and isinstance(a.value, str) else "" for a in call.args]
            mode = "".join([*texts[1:2], *(str(getattr(k.value, "value", "")) for k in call.keywords if k.arg == "mode")])
            removes = function in {"remove", "unlink", "rmtree", "rmdir", "makedirs"}
            if texts and texts[0] and (removes or (function == "open" and re.search(r"[wax+]", mode))):
                self.write(texts[0])
            if function not in {"run", "Popen", "call", "check_call", "check_output", "system", "popen", "getoutput", "execvp", "execv"}:
                continue
            starts = True
            for arg in [*call.args[:2], *(k.value for k in call.keywords if k.arg == "args")]:
                if isinstance(arg, ast.Constant) and isinstance(arg.value, str) and " " in arg.value.strip():
                    self.shell(arg.value)
                elif isinstance(arg, ast.Constant) and isinstance(arg.value, str):
                    self.command([arg.value])
        # Lists, wherever they are, as a command may be kept in a variable before it is run.
        for words in (n for n in ast.walk(tree) if starts and isinstance(n, ast.List | ast.Tuple)):
            parts = [e.value if isinstance(e, ast.Constant) and isinstance(e.value, str) else "$" for e in words.elts]
            if parts and parts[0] != ">":
                self.command(parts)

    def program(self, word, name, args):
        """Checks a program by what it would do."""
        plain = self.plain(name, args)
        verb = plain[0] if plain else ""
        if "/" in word:
            self.file(word)
        if name.startswith("mkfs") or name in DENIED:
            raise Denied(f"{name} acts on the running system")
        if name in READS or name in OPTIONS:
            if not args and name in OPTIONS and name not in READS and name != "efibootmgr":
                raise Denied(f"{name} acts on the running system")
            asks = any(a.partition("=")[0] in OPTIONS.get(name, ()) for a in args) or set(args) & {"--version", "--help"}
            if name in STRICT:
                options = {a.partition("=")[0] for a in args if a.startswith("-")}
                asks = bool(options) and options <= OPTIONS.get(name, set()) | {"--version", "--help", "--zone"}
            shows = name == "flatpak" and verb == "override" and "--show" in args
            # Told no, dnf shows the transaction and ends before it downloads or changes anything; without a
            # verb, the dump options print the settings and end.
            if name in DNF_MANAGERS:
                shows = (verb in DNF_TRANSACTIONS and "--assumeno" in args
                         and not any(re.fullmatch(r"-[^-]*y.*", a) or "assume" in a.lower() and a != "--assumeno" for a in args)) or (
                    not plain and bool(args) and set(args) <= DNF_DUMPS)
            # Without a verb systemctl lists units, but xargs or Python may add one that is not seen here.
            shows = shows or (name == "systemctl" and not plain and "--failed" in args)
            if not asks and not shows and (name not in READS or verb not in READS[name]) and (args or name not in {"efibootmgr"}):
                raise Denied(f"{name} {verb} changes the running system".replace("  ", " "))
            if name == "hyprctl" and verb == "plugin" and plain[1:2] != ["list"]:
                raise Denied("hyprctl plugin changes the running Hyprland")
            if name == "hyprctl" and any(a.startswith("--batch") for a in args):
                raise Denied("hyprctl --batch drives the running Hyprland")
        self.reads_all(name, args, plain)
        getattr(self, f"check_{name.replace('-', '_')}", lambda *_: None)(args, plain)

    @staticmethod
    def plain(name, args):
        """A program's arguments without its options and their values."""
        values, result, skip = VALUES.get(name, set()), [], False
        for arg in args:
            if skip:
                skip = False
            elif arg in values:
                skip = True
            elif arg and not arg.startswith("-"):
                # An empty word is an empty variable, which the shell leaves out.
                result.append(arg)
        return result

    def check_qs(self, args, _plain):
        """The running shell's IPC answers questions; nothing else of it may be called."""
        if "call" in args:
            function = args[args.index("call") + 2 : args.index("call") + 3]
            if function and re.match(r"(describe|current|list|get|pending)", function[0]):
                return
        elif {"log", "list", "--version", "--help"} & set(args) or ("ipc" in args and "show" in args):
            return
        raise Denied("it drives the running shell, or starts another outside the sandbox")

    def check_apply_patch(self, args, _plain):
        if not self.patch_heredoc:
            self.patch("\n".join(args))

    def check_nmcli(self, args, _plain):
        if any(re.match(r"--?s", a) for a in args):
            raise Denied("nmcli would show the networks' passwords")
        words, skip = [], False
        for arg in args:
            if skip:
                skip = False
            elif arg in {"-f", "--fields", "-g", "--get-values", "-m", "--mode", "-c", "--colors", "-e", "--escape", "-w", "--wait"}:
                skip = True
            elif not arg.startswith("-"):
                words.append(arg)
        verb = words[1] if len(words) > 1 else ""
        wifi = verb and "wifi".startswith(verb) and (len(words) < 3 or "list".startswith(words[2]))
        if words and not "monitor".startswith(words[0]) and verb and not wifi and not any(v.startswith(verb) for v in ("show", "status", "permissions")):
            raise Denied("nmcli would change the network")

    def check_ip(self, _args, plain):
        if set(plain) & {"add", "del", "delete", "set", "flush", "change", "replace", "up", "down", "exec"}:
            raise Denied("ip would change the network")

    def check_rpm(self, args, _plain):
        if any(re.match(r"-[iUFe]|--(install|upgrade|freshen|erase|import|rebuilddb|initdb|restore|set)", a) for a in args):
            raise Denied("rpm would change the installed packages")

    def check_mount(self, args, _plain):
        if args and args != ["-l"]:
            raise Denied("it mounts a file system")

    def check_pgrep(self, _args, _plain):
        self.looked_up = True

    check_pidof = check_pgrep

    def check_kill(self, args, _plain):
        if not args or (self.looked_up and any("$" in a and a != "$!" for a in args)):
            raise Denied("it ends processes found by name, which may be the session's")
        if {"1", "-1"} & set(args[-1:]):
            raise Denied("it ends the session's processes")

    def check_make(self, args, plain):
        named = MAKE_DENIED & set(plain)
        if named and not {"-n", "--dry-run"} & set(args):
            raise Denied(f"make {named.pop()} is the author's")

    def check_find(self, args, _plain):
        folders = []
        for i, arg in enumerate(args):
            if not folders and (arg in {"-H", "-L", "-P", "-D"} or arg.startswith("-O") or args[i - 1 : i] == ["-D"]):
                continue
            if arg.startswith("-") or arg in {"(", "!"}:
                break
            folders.append(arg)
        folders = folders or ["."]
        self.searched += folders
        for i, arg in enumerate(args):
            runs = arg in {"-exec", "-execdir", "-ok", "-okdir"}
            if arg == "-delete" or (runs and self.writes(args[i + 1 :])):
                for folder in folders:
                    self.write(folder)
            if runs and os.path.basename("".join(args[i + 1 : i + 2])) not in NAMES_ONLY:
                self.read_all(folders)
            if runs:
                self.command([a for a in args[i + 1 :] if a not in {"{}", "+", ";"}])

    def check_dd(self, args, _plain):
        for arg in args:
            if arg.startswith("of="):
                self.write(arg[3:])

    def check_sed(self, args, _plain):
        if any(re.match(r"-[a-zA-Z]*i|--in-place", a) for a in args):
            given = {i + 1 for i, a in enumerate(args) if a in {"-e", "-f", "--expression", "--file"}}
            files = [a for i, a in enumerate(args) if i not in given and not a.startswith("-")]
            self.all_written(args, files if given else files[1:])

    def all_written(self, _args, plain):
        """For programs that change every file they are given."""
        for word in plain:
            self.write(word)

    def check_rm(self, args, plain):
        if any(re.match(r"-[a-zA-Z]*[rR]|--recursive", a) for a in args) and any(a.startswith("$") for a in plain):
            raise Denied("it removes a folder whose path is not known here; write the path out")
        self.all_written(args, plain)

    def check_rsync(self, args, plain):
        self.all_written(args, plain[-1:])

    def check_perl(self, args, plain):
        if self.writes(["perl", *args]):
            self.all_written(args, plain[1:])

    def check_tar(self, args, _plain):
        if {"--extract", "--get"} & set(args) or re.match(r"-?[a-zA-Z]*x", args[0] if args else ""):
            self.write(next((args[i + 1] for i, a in enumerate(args[:-1]) if a in {"-C", "--directory"}), "."))

    def check_unzip(self, args, _plain):
        if not {"-l", "-p", "-t", "-v", "-Z"} & set(args):
            self.write(next((args[i + 1] for i, a in enumerate(args[:-1]) if a == "-d"), "."))

    def output(self, args, _plain):
        """For programs that write to the file after an option."""
        for i, arg in enumerate(args[:-1]):
            if arg in {"-o", "-O", "-P", "--output", "--output-dir", "--output-document"} and args[i + 1] != "-":
                self.write(args[i + 1])

    check_wget = check_sort = output

    def check_curl(self, args, plain):
        # Its -O takes no name.
        self.output([a for a in args if a != "-O"], plain)

    def check_git(self, args, _plain):
        folder, rest = (args[1], args[2:]) if args[:1] == ["-C"] and len(args) > 1 else (".", args)
        if "config" in rest[:2] and {"--global", "--system"} & set(rest) and not {"--get", "--list", "-l", "get", "list"} & set(rest):
            raise Denied("it changes the author's git settings")
        if rest and not rest[0].startswith("-") and rest[0] not in GIT_READS | {"config"}:
            self.write(folder)

    def check_dnf(self, _args, plain):
        if plain and plain[0] in DNF_SUBVERBS and not set(plain[1:2]) & DNF_SUBVERBS[plain[0]]:
            raise Denied(f"dnf {' '.join(plain[:2])} may change the running system")

    check_dnf5 = check_yum = check_dnf

    def check_sysctl(self, args, plain):
        # Only what surely reads: settings by their plain names, or all of them.
        options = [a for a in args if a.startswith("-")]
        reads = all(re.fullmatch(r"-[aAXbnNeqr]+|--(all|binary|values|names|ignore|quiet|help|version)", a) for a in options)
        everything = any(re.fullmatch(r"-\w*[aAX]\w*|--(all|help|version)", a) for a in options)
        if not reads or not (plain or everything) or not all(re.fullmatch(r"[\w./-]+", a) for a in plain):
            raise Denied("sysctl may change the kernel's settings")

    def check_journalctl(self, args, _plain):
        if any(re.match(r"--(vacuum|rotate|flush|sync|relinquish)", a) for a in args):
            raise Denied("it changes the system's log")

    def check_iw(self, _args, plain):
        if set(plain) & {"set", "connect", "disconnect", "del", "add", "join", "leave", "trigger"}:
            raise Denied("iw would change the network")

    def check_wlr_randr(self, args, _plain):
        if set(args) - {"--json"}:
            raise Denied("it changes the screens")

    check_rmdir = check_mkdir = check_touch = check_truncate = check_shred = check_tee = check_mv = all_written

    def check_chmod(self, args, plain):
        # A mode such as -x looks like an option.
        self.all_written(args, plain if any(re.fullmatch(r"-[rwxXst]+", a) for a in args) else plain[1:])

    check_chown = check_chmod

    def check_cp(self, args, plain):
        targets = [args[i + 1] for i, a in enumerate(args[:-1]) if a in {"-t", "--target-directory"}]
        targets += [a.partition("=")[2] for a in args if a.startswith("--target-directory=")]
        for word in targets or plain[-1:]:
            self.write(word)

    check_ln = check_install = check_cp


def refusal(call):
    """Says why a tool call is refused.

    Args:
        call: the hook's input.

    Returns:
        The reason, or None when the call may go ahead.
    """
    given = call.get("tool_input") or {}
    guard = Guard(call.get("cwd") or os.getcwd())
    try:
        if call.get("tool_name") == "apply_patch":
            guard.patch(given.get("command", ""))
        elif "command" in given:
            guard.shell(given["command"])
        for path in edited_files.of_call(call):
            guard.write(path)
    except Denied as reason:
        return str(reason)
    except (Unreadable, RecursionError, IndexError) as error:
        return f"it cannot be checked ({error}); write it more simply"
    return None


def main() -> int:
    """Answers the hook.

    Returns:
        0 always: the refusal is in the answer.
    """
    try:
        reason = refusal(json.load(sys.stdin))
    except Exception as error:  # noqa: BLE001 - any fault here has to refuse, as a failed hook lets the call through
        reason = f"tools/host-guard.py failed: {type(error).__name__}: {error}"
    if reason:
        text = (
            f"Refused, as this would act on the author's computer: {reason}. Do it in tools/nested-test.sh or "
            "tools/vm.sh, which cannot reach it. If neither can, add a script that only reaches the sandbox or the "
            "test machine, or ask the author to run it. Do not look for a way around."
        )
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": text,
        }}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
