#!/usr/bin/env python3
"""Says what applies to a change: the rules to read, the workarounds it touches and the tests that cover it.

Usage: tools/for-change.py [FILE...]
Without a FILE it takes the files changed since the last commit, new and deleted ones included, and lists them
first; with them it can be asked before the change is made. It prints a line for each of these that there is:
    rules        the files in .claude/rules whose paths match
    workarounds  code in these files kept for another program's fault, with its entry in docs/workarounds.md
    tests        what tools/run-tests.py runs for the change
    by hand      what it does not run: tests that take long, and checks by another program
    no test      files nothing above covers, pages of documentation left out

Which test covers which files stands in tests/covers.toml, where a new test is added.
"""

import argparse
import subprocess
import sys
import tomllib
from pathlib import Path, PurePosixPath

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import workarounds

REPO = Path(__file__).resolve().parent.parent
RULES = ".claude/rules"


def covers():
    """What tests/covers.toml holds: the tests to run and those by hand, each with its patterns."""
    table = tomllib.loads((REPO / "tests/covers.toml").read_text(encoding="utf-8"))
    return table["run"], table["by-hand"]


def matches(file, patterns):
    """Whether a file, its path from the repository's folder, is one the patterns mean."""
    return any(PurePosixPath(file).full_match(pattern) for pattern in patterns)


def covering(table, files):
    """The tests of a table that cover any of the files, or are one of them, each with those files."""
    found = {test: [f for f in files if matches(f, [test.split()[0], *patterns])] for test, patterns in table.items()}
    return {test: covered for test, covered in found.items() if covered}


def uncovered(files):
    """The files no test covers, neither one to run nor one by hand; pages of documentation are left out."""
    run, by_hand = covers()
    return [f for f in files if not f.endswith(".md") and not covering(run | by_hand, [f])]


def rule_paths(rule):
    """The patterns in the head of a file in .claude/rules."""
    head = rule.read_text(encoding="utf-8").split("---\n")[1]
    return [line.strip()[2:].strip("\"'") for line in head.splitlines() if line.strip().startswith("- ")]


def listed(repo, *command):
    """The files a git command lists, given -z."""
    result = subprocess.run(["git", "-C", repo, *command], stdout=subprocess.PIPE, text=True, check=True)
    return [name for name in result.stdout.split("\0") if name]


def changed(repo=REPO):
    """The files changed since the last commit, with new and deleted ones and both names of a renamed one.

    Claude Code's sandbox puts devices where a file it protects is missing, which git takes for new files.
    """
    found = listed(repo, "diff", "--name-only", "--no-renames", "-z", "HEAD")
    new = [Path(repo) / name for name in listed(repo, "ls-files", "--others", "--exclude-standard", "-z")]
    return sorted({*found, *(str(path.relative_to(repo)) for path in new if path.is_file() or path.is_symlink())})


def report(files):
    """The lines to print for the files."""
    run, by_hand = covers()
    rules = [rule for rule in sorted((REPO / RULES).glob("*.md")) if any(matches(f, rule_paths(rule)) for f in files)]
    lines = {
        "rules": [f"{RULES}/{rule.name}" for rule in rules],
        "workarounds": [f"{name} ({file})" for file in files for name in workarounds.held(REPO / file)],
        "tests": covering(run, files),
        "by hand": covering(by_hand, files),
        "no test": uncovered(files),
    }
    return [f"{name}: {', '.join(found)}" for name, found in lines.items() if found]


def main():
    """Prints what applies to the files and returns an exit code."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("files", nargs="*", metavar="FILE")
    files = []
    for name in parser.parse_args().files:
        path = Path(name).resolve()
        if not path.is_relative_to(REPO) or path.is_dir():
            parser.error(f"{name} is not a file of the repository")
        files.append(path.relative_to(REPO).as_posix())
    if not files:
        files = changed()
        if not files:
            print("nothing changed since the last commit")
            return 0
        print(f"files: {', '.join(files)}")
    print(*report(files) or ["no rules and no tests for these files"], sep="\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
