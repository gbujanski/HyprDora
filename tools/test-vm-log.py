"""Tests the log that the tests of a whole system keep through tools/test_vm.py: each step with its time and what it
printed, a stuck one noted once, no arguments, and no link followed to a place outside the log's folder; and that the
machine is put back when such a test is stopped or nobody reads its output.

No machine is started: a stand-in for tools/vm.sh, in a folder of its own, only prints.

Usage: python3 -I tools/test-vm-log.py, a part of make test.
"""

import contextlib
import io
import os
import pathlib
import re
import signal
import sys
import tempfile

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_vm

STANDIN = """#!/bin/bash
cd "$(dirname "$0")/.." || exit 9
shift
case $1 in
backup) [ ! -e running ] || { echo "enc is running"; exit 1; }; mkdir -p "build/vm/enc/backup/$2" ;;
restore) echo restored ;;
root) echo out; echo err >&2; cat ;;
slow) sleep 3; echo late ;;
mon) echo "echo of $2" ;;
fail) echo why >&2; exit 3 ;;
esac
"""
STUCK = "stuck: slow, nothing for 0 min; the machine is left as it is"
END = ["stop", "restore", "  restored"]


class Test:
    """The checks, each in a repository of its own, and how many failed."""

    def __init__(self):
        self.failed = 0

    def check(self, what, expected, got):
        if got != expected:
            self.failed += 1
            print(f"{what}: {got!r}, not {expected!r}", file=sys.stderr)

    @contextlib.contextmanager
    def repository(self):
        """A folder with the stand-in, in which test_vm works."""
        with tempfile.TemporaryDirectory() as name:
            repo = pathlib.Path(name)
            (repo / "tools").mkdir()
            (repo / "tools/vm.sh").write_text(STANDIN)
            (repo / "tools/vm.sh").chmod(0o755)
            test_vm.REPO, test_vm.MACHINE, test_vm.LOGS = repo, repo / "build/vm/enc", repo / ".log"
            yield repo

    def log(self, repo):
        """The log's lines without their times, each of which has to have one."""
        lines = (repo / ".log/test.log").read_text().splitlines()
        self.check("lines without a time", [], [line for line in lines if not re.match(r"\d\d:\d\d:\d\d ", line)])
        return [line[9:] for line in lines]

    def steps(self):
        """What is noted of each step, and the machine put back."""
        with self.repository() as repo:
            printed = io.StringIO()
            with contextlib.redirect_stdout(printed), test_vm.copied("test", "base"):
                (repo / "build/vm/enc/backup/base").mkdir()
                statuses = [
                    test_vm.vm("root", "a password", text="in\n", what="part one"),
                    test_vm.vm("mon", "a key", quiet=True),
                    test_vm.vm("fail", "a password"),
                    test_vm.vm("fail", quiet=True),
                ]
                # Read while the test goes on, as an agent does.
                noted = self.log(repo)
            failure = "fail: exit status 3"
            steps = ["part one", "  out", "  err", "  in", "fail", "  why", failure, failure]
            self.check("exit codes", [0, 0, 3, 3], statuses)
            self.check("the log so far", steps, noted)
            self.check("the log at the end", steps + END, self.log(repo))
            self.check("the log printed too", True, printed.getvalue().endswith((repo / ".log/test.log").read_text()))
            self.check("copies left", [], list((repo / "build/vm/enc/backup").iterdir()))

    def stuck(self):
        """A step that prints nothing for too long, noted once and not stopped."""
        with self.repository() as repo:
            with contextlib.redirect_stdout(io.StringIO()), test_vm.copied("test"):
                # For this step alone, as the others may take that long on a busy computer.
                usual, test_vm.STUCK = test_vm.STUCK, 2
                test_vm.vm("slow")
                test_vm.STUCK = usual
            self.check("a stuck step", ["slow", STUCK, "  late", *END], self.log(repo))

    def stopped(self):
        """A test stopped by a signal puts the machine back."""
        with self.repository() as repo:
            with contextlib.suppress(SystemExit), contextlib.redirect_stdout(io.StringIO()), test_vm.copied("test"):
                os.kill(os.getpid(), signal.SIGTERM)
                test_vm.vm("root")
            self.check("a test stopped", END, self.log(repo))

    def unread(self):
        """A test whose output nobody reads any more puts the machine back."""
        with self.repository() as repo:
            reader, writer = os.pipe()
            os.close(reader)
            output = open(writer, "w")  # noqa: SIM115
            with contextlib.redirect_stdout(output), test_vm.copied("test"):
                test_vm.vm("root")
            with contextlib.suppress(BrokenPipeError):
                output.close()
            self.check("a test nobody reads", ["root", "  out", "  err", *END], self.log(repo))

    def refused(self):
        """Whether a copy is refused."""
        try:
            with contextlib.redirect_stdout(io.StringIO()), test_vm.copied("test"):
                return False
        except SystemExit:
            return True

    def links(self):
        """Links in the log's place, which lead to a file and a folder elsewhere."""
        with self.repository() as repo:
            other = repo / "other"
            other.mkdir()
            (other / "test.log").write_text("kept")
            (repo / ".log").mkdir()
            (repo / ".log/test.log").symlink_to(other / "test.log")
            self.check("a link in the log's place refused", False, self.refused())
            self.check("the file it led to", "kept", (other / "test.log").read_text())
            self.check("the log after it", END, self.log(repo))
            (repo / ".log/test.log").unlink()
            (repo / ".log").rmdir()
            (repo / ".log").symlink_to(other)
            self.check("a link in the folder's place refused", True, self.refused())
            self.check("the file in the folder it led to", "kept", (other / "test.log").read_text())

    def not_started(self):
        """A test that cannot start, for a copy left by an earlier run or the machine on, keeps the last run's log."""
        for reason in ("build/vm/enc/backup/test", "running"):
            with self.repository() as repo:
                (repo / reason).mkdir(parents=True)
                (repo / ".log").mkdir()
                (repo / ".log/test.log").write_text("earlier")
                self.check(f"refused for {reason}", True, self.refused())
                self.check(f"the earlier log with {reason}", "earlier", (repo / ".log/test.log").read_text())


def main():
    """Runs the checks and returns an exit code."""
    test = Test()
    for part in (test.steps, test.stuck, test.stopped, test.unread, test.links, test.not_started):
        part()
    return 1 if test.failed else 0


if __name__ == "__main__":
    sys.exit(main())
