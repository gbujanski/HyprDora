"""The encrypted test machine (tools/vm.sh enc), for the tests of a whole system that import it.

Such a test keeps a log, .log/NAME.log, from the copy it makes of the machine to its putting back: each step and what it
printed, a line each with its time. A coding agent has no output of a long test otherwise, as a redirect would keep the
test in the agent's own sandbox. A step that prints nothing for 15 minutes is noted as stuck and left running: the
machine stays as it is, to be looked at.
"""

import contextlib
import os
import pathlib
import shutil
import signal
import subprocess
import sys
import threading
import time

REPO = pathlib.Path(__file__).resolve().parent.parent
MACHINE = REPO / "build/vm/enc"
LOGS = REPO / ".log"
STUCK = 15 * 60

# The open log, none before the first copy.
opened = []


def begin(name):
    """Starts a test's log anew.

    An agent could put a link in the place of the folder or the log, at any moment. So the folder is opened once, not
    through a link, and the log is a new file in it that stays open.

    Raises:
        SystemExit: when the log cannot be made, as when its folder is a link.
    """
    file = f"{name}.log"
    try:
        LOGS.mkdir(exist_ok=True)
        folder = os.open(LOGS, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            with contextlib.suppress(FileNotFoundError):
                os.unlink(file, dir_fd=folder)
            log = os.open(file, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600, dir_fd=folder)
        finally:
            os.close(folder)
    except OSError as error:
        raise SystemExit(f"no log in {LOGS}, which has to be a folder and no link: {error}") from error
    while opened:
        opened.pop().close()
    opened.append(open(log, "w", buffering=1))  # noqa: SIM115


def note(text):
    """Adds a line with the time to the log, and prints it."""
    line = f"{time.strftime('%H:%M:%S')} {text}"
    # Neither a full disk nor a reader of the output that is gone may keep the machine from being put back.
    for log in opened:
        with contextlib.suppress(OSError):
            log.write(line + "\n")
    with contextlib.suppress(OSError):
        print(line, flush=True)


@contextlib.contextmanager
def watched(what):
    """Notes a step as stuck, once, when nothing is heard of it for STUCK, without stopping it.

    Yields:
        A function to call whenever the step is heard of.
    """
    timers = []

    def heard():
        if timers:
            timers.pop().cancel()
        timer = threading.Timer(STUCK, note, [f"stuck: {what}, nothing for {STUCK // 60} min; the machine is left as it is"])
        timer.daemon = True
        timer.start()
        timers.append(timer)

    heard()
    try:
        yield heard
    finally:
        timers.pop().cancel()


def vm(*arguments, text=None, what=None, quiet=False):
    """Runs a command of tools/vm.sh on the machine, noted with what it prints, and returns its exit code.

    Args:
        arguments: the command and its arguments, which are not noted, as they may hold a password.
        text: its standard input, empty if not given.
        what: what the step is called, the command's name if not given.
        quiet: whether only its failure is noted, not the step or what it prints.
    """
    what = what or arguments[0]
    if not quiet:
        note(what)
    with watched(what) as heard:
        process = subprocess.Popen(
            [REPO / "tools/vm.sh", "enc", *arguments],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace",
        )  # fmt: skip
        try:
            # One that ends without reading it says why by its exit code.
            with contextlib.suppress(BrokenPipeError), process.stdin:
                process.stdin.write(text or "")
            for line in process.stdout:
                heard()
                if not quiet:
                    note(f"  {line.rstrip()}")
            status = process.wait()
        except BaseException:
            process.kill()
            raise
    if status != 0:
        note(f"{what}: exit status {status}")
    return status


@contextlib.contextmanager
def copied(name, *others):
    """Copies the machine, which is off, and puts it back at the end, whatever happened to it in between; starts the log.

    Args:
        name: the copy's name and the log's, the test's own.
        others: the names of further copies the test makes, which are removed at the end.

    Raises:
        SystemExit: when it cannot be copied, or an earlier run left a copy.
    """
    copies = [MACHINE / "backup" / copy for copy in (name, *others)]
    if left := [str(copy.relative_to(REPO)) for copy in copies if copy.exists()]:
        raise SystemExit(
            "An earlier run ended before it put the machine back. Do that first:\n"
            f"  tools/vm.sh enc stop; tools/vm.sh enc restore {name}\n"
            f"  rm -r {' '.join(left)}"
        )
    if vm("backup", name) != 0:
        raise SystemExit(1)
    # Stopped, it still puts the machine back, rather than leave it running beside the next run.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    try:
        # Only now, as a test that cannot start, with the machine on, must not take the last run's log away.
        begin(name)
        yield
    finally:
        vm("stop")
        if vm("restore", name) == 0:
            for copy in copies:
                shutil.rmtree(copy, ignore_errors=copy != copies[0])
