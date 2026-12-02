"""Checks the commit subjects in a git range, as CI does for a pull request: Conventional Commits with a known
type, at most 72 characters, as GitHub cuts a pull request's title there. A release's comparison on GitHub
lists these subjects, so they stay readable. Merge commits are left out.

Usage: check-commits.py RANGE, such as main..dev
"""

import re
import subprocess
import sys

TYPES = (
    "feat",
    "fix",
    "docs",
    "refactor",
    "perf",
    "test",
    "build",
    "ci",
    "style",
    "chore",
    "revert",
    "release",
)
SUBJECT = re.compile(rf"^(?:{'|'.join(TYPES)})(?:\([a-z0-9-]+\))?!?: \S")
LONGEST = 72


def main():
    if len(sys.argv) != 2:
        print(__doc__.strip(), file=sys.stderr)
        sys.exit(2)
    out = subprocess.run(
        ["git", "log", "--no-merges", "--format=%h%x00%s", sys.argv[1]],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    good = True
    for line in out.splitlines():
        short, subject = line.split("\0", 1)
        if not SUBJECT.match(subject):
            print(
                f"{short}: not 'type(scope): text', type one of {', '.join(TYPES)}: {subject}"
            )
            good = False
        if len(subject) > LONGEST:
            print(f"{short}: {len(subject)} characters, more than {LONGEST}: {subject}")
            good = False
    sys.exit(0 if good else 1)


if __name__ == "__main__":
    main()
