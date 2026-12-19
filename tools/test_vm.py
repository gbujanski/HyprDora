"""The encrypted test machine (tools/vm.sh enc), for the tests of a whole system that import it."""

import contextlib
import pathlib
import shutil
import subprocess

REPO = pathlib.Path(__file__).resolve().parent.parent
MACHINE = REPO / "build/vm/enc"


def vm(*arguments, **options):
    """Runs a command of tools/vm.sh on the machine, without input unless options give it, and returns its exit code."""
    if "input" not in options:
        options["stdin"] = subprocess.DEVNULL
    return subprocess.run([REPO / "tools/vm.sh", "enc", *arguments], check=False, **options).returncode


@contextlib.contextmanager
def copied(name):
    """Copies the machine, which is off, and puts it back at the end, whatever happened to it in between.

    Args:
        name: the copy's name, the test's own.

    Raises:
        SystemExit: when it cannot be copied, or an earlier run left its copy.
    """
    backup = MACHINE / "backup" / name
    if backup.exists():
        raise SystemExit(
            "An earlier run ended before it put the machine back. Do that first:\n"
            f"  tools/vm.sh enc stop; tools/vm.sh enc restore {name}\n"
            f"  rm -r {backup.relative_to(REPO)}"
        )
    if vm("backup", name) != 0:
        raise SystemExit(1)
    try:
        yield
    finally:
        vm("stop")
        if vm("restore", name) == 0:
            shutil.rmtree(backup)
