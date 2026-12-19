#!/usr/bin/env python3
"""Tests that the hook .githooks/pre-commit checks what is committed rather than what is in the folder, stops a
commit when make lint or make test fails, and leaves nothing behind. In a repository of its own, with a Makefile
whose lint and test only look for a word.

Usage: tools/test-pre-commit.py, a part of make test.
"""

import pathlib
import shutil
import subprocess
import sys
import tempfile

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_git import apart, git

REPO = pathlib.Path(__file__).resolve().parent.parent
# The files listed by git, as some real checks do, with the variables a hook gets and without them.
MAKEFILE = """lint:
\t@! grep unlinted $$(git ls-files -co --exclude-standard '*.txt')
test:
\t@! grep untested $$(env -u GIT_DIR -u GIT_INDEX_FILE git ls-files -co --exclude-standard '*.txt')
"""
# What a.txt holds when added and then in the folder, the arguments of git commit, and the word that stops it.
CASES = {
    "good": ("good", "good", [], None),
    "lint fails": ("unlinted", "unlinted", [], "unlinted"),
    "test fails": ("untested", "untested", [], "untested"),
    "a fix not added": ("unlinted", "good", [], "unlinted"),
    "a fault not added": ("good", "unlinted", [], None),
    "a fault added by -a": ("good", "unlinted", ["-a"], "unlinted"),
    "a fix added by its name": ("unlinted", "good", ["a.txt"], None),
}


def main():
    """Makes each commit and returns an exit code."""
    apart()
    bad = 0
    for name, (added, left, arguments, word) in CASES.items():
        with tempfile.TemporaryDirectory() as folder:
            repo = pathlib.Path(folder)
            (repo / "Makefile").write_text(MAKEFILE)
            (repo / ".gitignore").write_text("build/\n")
            (repo / "a.txt").write_text("first\n")
            shutil.copytree(REPO / ".githooks", repo / ".githooks")
            git(repo, "init", "-q")
            git(repo, "add", ".")
            git(repo, "commit", "-qm", "first")
            git(repo, "config", "core.hooksPath", ".githooks")
            (repo / "a.txt").write_text(added + "\n")
            git(repo, "add", ".")
            (repo / "a.txt").write_text(left + "\n")
            said = ""
            try:
                git(repo, "commit", "-qm", "second", *arguments)
            except subprocess.CalledProcessError as error:
                said = error.stdout + error.stderr
            made = git(repo, "rev-list", "--count", "HEAD").strip() == "2"
            # The word in the output shows that it was stopped for that and not by a fault of the hook.
            right = not made and word in said if word else made
            if not right or (repo / "build/pre-commit").exists():
                bad += 1
                print(f"{name}: {'committed' if made else 'stopped'}, or files left in build/:\n{said}")
    if not bad:
        print("pre-commit: ok")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
