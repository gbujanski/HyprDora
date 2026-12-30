"""Tests that make lint-changed names the changed files a linter reads and those none does. No linter is run: the
make it would start for them is replaced by a program that does nothing.

Usage: python3 tools/test-lint-changed.py, a part of make test.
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
COMMITTED = ("shell/edited.qml", "shell/same.qml", "shell/i18n/en.json", "configs/deleted.conf")
NEW = ("tools/new.sh", "bin/new-program", "docs/new.md")
EXPECTED = "linting: shell/edited.qml shell/i18n/en.json tools/new.sh\nno linter: bin/new-program\n"


def said(repo):
    """What make lint-changed prints in a repository."""
    command = ["make", "--no-print-directory", "lint-changed", "MAKE=true"]
    return subprocess.run(command, cwd=repo, stdout=subprocess.PIPE, text=True, check=True).stdout


def main():
    """Compares what is said before and after a change and returns an exit code."""
    apart()
    with tempfile.TemporaryDirectory() as folder:
        repo = pathlib.Path(folder)
        for name in ("Makefile", "packaging/hyprdora.spec"):
            (repo / name).parent.mkdir(exist_ok=True)
            shutil.copy(REPO / name, repo / name)
        for name in COMMITTED:
            (repo / name).parent.mkdir(parents=True, exist_ok=True)
            (repo / name).write_text("first\n")
        git(repo, "init", "-q")
        git(repo, "add", ".")
        git(repo, "commit", "-qm", "first")
        clean = said(repo)
        for name in ("shell/edited.qml", "shell/i18n/en.json", *NEW):
            (repo / name).parent.mkdir(exist_ok=True)
            (repo / name).write_text("second\n")
        (repo / "configs/deleted.conf").unlink()
        # In place of the devices that Claude Code's sandbox puts there, which a test cannot make.
        (repo / ".mcp.json").symlink_to("/dev/null")
        changed = said(repo)
    bad = 0
    for what, got, expected in (("nothing changed", clean, ""), ("a change", changed, EXPECTED)):
        if got != expected:
            bad += 1
            print(f"{what}: expected {expected!r}, got {got!r}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
