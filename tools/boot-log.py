#!/usr/bin/env python3
"""Where the time of a start goes, read from the journal: the stages of the last starts, or one start's silences.

Usage:
  tools/boot-log.py                         when each stage came, in the last 5 starts; -n for more or fewer
  tools/boot-log.py gaps [BOOT]             where nothing was logged for --over seconds, with the lines around it
  tools/boot-log.py lines FROM TO [BOOT]    what was logged between two times, --grep to narrow it

BOOT counts back from this start: 0, -1, -2. Times are seconds since the kernel started, as `journalctl -o
short-monotonic` shows them; where the start waited for a password, that time is in them. Only reads.
"""

import argparse
import itertools
import json
import re
import subprocess

# The stages in their order: a name, and the first line that marks it.
STAGES = {
    "initrd": r"^Reached target sysinit\.target",
    "switch-root": r"^Finished plymouth-switch-root",
    "login": r"^Started sddm\.service",
    "session": r"^Starting Wayland user session",
    "hyprland": r"^Reached target graphical-session-pre\.target",
    "shell": r"^Started hyprdora-portal\.service",
    "finished": r"^Startup finished in .*\(kernel\)",
}
# What fills the journal and says nothing about a start.
NOISE = re.compile(r"^(audit|drm)\b|\[drm:")


def journal(boot):
    """Reads one start.

    Returns:
        [(seconds since the kernel started, program, message)], or nothing where there is no such start.
    """
    command = ["journalctl", "-b", str(boot), "-o", "json", "--no-pager", "--output-fields=MESSAGE,SYSLOG_IDENTIFIER"]
    text = subprocess.run(command, capture_output=True, text=True, check=False).stdout
    entries = []
    for line in text.splitlines():
        entry = json.loads(line)
        message = entry.get("MESSAGE")
        program = entry.get("SYSLOG_IDENTIFIER", "")
        if isinstance(message, str) and program != "audit" and not NOISE.search(message):
            entries.append((int(entry["__MONOTONIC_TIMESTAMP"]) / 1e6, program, message.split("\n")[0]))
    return entries


def show(entry, width=170):
    """Prints one line of the journal."""
    seconds, program, message = entry
    print(f"{seconds:9.2f}  {program}: {message}"[:width])


def stages(count):
    """Prints when each stage came, a line for each start."""
    print("boot " + "".join(f"{name:>12}" for name in STAGES))
    for boot in range(0, -count, -1):
        found = {}
        for seconds, _, message in journal(boot):
            for name, mark in STAGES.items():
                if name not in found and re.search(mark, message):
                    found[name] = seconds
        print(f"{boot:4} " + "".join(f"{found[name]:12.2f}" if name in found else f"{'-':>12}" for name in STAGES))


def gaps(boot, over, until):
    """Prints the silences of a start, each with the line before and after it."""
    entries = [e for e in journal(boot) if e[0] < until]
    for before, after in itertools.pairwise(entries):
        if after[0] - before[0] >= over:
            print(f"--- {after[0] - before[0]:.2f} s")
            show(before)
            show(after)


def main():
    """Reads the arguments and prints what they ask for."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("-n", type=int, default=5, help="how many starts")
    commands = parser.add_subparsers(dest="command")
    silent = commands.add_parser("gaps")
    silent.add_argument("boot", type=int, nargs="?", default=0)
    silent.add_argument("--over", type=float, default=0.3)
    silent.add_argument("--until", type=float, default=60)
    between = commands.add_parser("lines")
    between.add_argument("start", type=float)
    between.add_argument("end", type=float)
    between.add_argument("boot", type=int, nargs="?", default=0)
    between.add_argument("--grep", default="", help="a regular expression, its case ignored")
    given = parser.parse_args()
    if given.command == "gaps":
        gaps(given.boot, given.over, given.until)
    elif given.command == "lines":
        for entry in journal(given.boot):
            if given.start <= entry[0] <= given.end and re.search(given.grep, f"{entry[1]}: {entry[2]}", re.IGNORECASE):
                show(entry)
    else:
        stages(given.n)


if __name__ == "__main__":
    main()
