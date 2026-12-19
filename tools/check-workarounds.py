"""Reports a workaround of another program's fault that is not in the register, or an entry with no code.

docs/workarounds.md lists the workarounds the author chose to keep, each under a heading that is its name;
the code carries a comment with `Workaround: NAME` where the workaround is. Every name in the code has an
entry, every entry is named in the code, and every entry says, in a `<!-- watch: PACKAGE VERSION -->`
comment, which package's fault it works around and the version last checked (tools/check-upstream.py).

Usage: check-workarounds.py REGISTER [FILE...], the files otherwise NUL-separated on standard input, as
`git ls-files -z` gives them; a path that is not a file, one deleted but not yet from git, is skipped.
"""

import os
import re
import sys
from pathlib import Path

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import workarounds

HEADING = re.compile(r"^## ([a-z0-9-]+)\s*$")
WATCH = re.compile(r"<!-- watch: \S+ \S+ -->")


def main() -> int:
    """Checks the register against the code.

    Returns:
        0 when they agree, 1 otherwise.
    """
    register, files = sys.argv[1], sys.argv[2:] or [p for p in sys.stdin.read().split("\0") if p]
    entries: dict[str, str] = {}
    current = ""
    with open(register, encoding="utf-8") as f:
        for line in f:
            heading = HEADING.match(line)
            if heading:
                current = heading.group(1)
                entries[current] = ""
            elif current:
                entries[current] += line
    used: dict[str, list[str]] = {}
    for path in files:
        if not os.path.isfile(path):
            continue
        with open(path, encoding="utf-8", errors="replace") as f:
            for number, line in enumerate(f, 1):
                for name in workarounds.named(line):
                    used.setdefault(name, []).append(f"{path}:{number}")
    failed = False
    for name, places in sorted(used.items()):
        if name not in entries:
            print(f"{places[0]}: workaround {name} is not in {register}")
            failed = True
    for name, text in entries.items():
        if name not in used:
            print(f"{register}: {name} is named nowhere in the code; remove the entry with the workaround")
            failed = True
        if not WATCH.search(text):
            print(f"{register}: {name} has no <!-- watch: PACKAGE VERSION --> line")
            failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
