#!/usr/bin/python3 -I
"""Tests that tools/run-tests.py, and with it tools/nested-test.sh, reports a test that fails, checks nothing or
cannot start, and not only one that passes.

Usage: tools/test-run-tests.py [integration]
Without an argument only tests without a screen, as part of make test; with integration the nested ones too,
about a minute, after a change to tools/nested-test.sh.
"""

import fcntl
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import confine
from test_git import apart, git

REPO = pathlib.Path(__file__).resolve().parent.parent
HEAD = "import QtQuick\nimport QtTest\n"

# A test, the exit status it must give and what its report must say.
UNIT = {
    "passes": (HEAD + 'TestCase { name: "T"; function test_a() { compare(1, 1) } }', 0, "tests: ok (1 unit)"),
    "fails": (HEAD + 'TestCase { name: "T"; function test_a() { compare(1, 2) } }', 1, "T::test_a"),
    "throws": (HEAD + 'TestCase { name: "T"; function test_a() { missing() } }', 1, "missing is not defined"),
    "import": (HEAD + 'import "missing.js" as M\nTestCase { name: "T"; function test_a() {} }', 1, "missing.js"),
    "empty": (HEAD + 'TestCase { name: "T" }', 1, "it has no tests"),
    "skips": (HEAD + 'TestCase { name: "T"; function test_a() { skip("no") } }', 1, "T::test_a: skipped"),
    "no-rows": (
        HEAD + 'TestCase { name: "T"; function test_a_data() { return [] } function test_a() {} }',
        1,
        "its data has no rows",
    ),
    "no-case": (HEAD + "Item {}", 1, "FAILED"),
}
INTEGRATION = {
    "passes": ('is "none open" "" q panel current', 0, "tests: ok (1 integration)"),
    "fails": ('is "one open" sound q panel current\nis "none open" "" q panel current', 1, 'expected "sound", got ""'),
    "no-ipc": ('is "a target" "" q missing call', 1, "Target not found."),
    "no-command": ('is "none open" "" q panel current\nmissing-command', 1, "no command missing-command"),
    "leaves": ('is "none open" "" q panel current\nexit 0', 1, "the body ended before its last line"),
    "empty": ("q panel current", 1, "it checked nothing"),
    "syntax": ("if then", 1, "`if then'"),
    "variable": ('# with: MISSING=1\nis "none open" "" q panel current', 1, "no variable for"),
    "hangs": ('# with: TIMEOUT=10\nis "none open" "" q panel current\nsleep 600', 1, "the test hung"),
    "ended": ('# with: TIMEOUT=10\nis "none open" "" q panel current\nsleep 12', 1, "the nested Hyprland ended"),
}


def for_change():
    """Runs it without arguments in a repository of its own, after one change on top of another.

    Returns:
        How many went wrong.
    """
    bad = 0
    with tempfile.TemporaryDirectory() as folder:
        repo = pathlib.Path(folder)
        (repo / "tools").mkdir()
        (repo / "tests/unit").mkdir(parents=True)
        for name in ("run-tests.py", "for-change.py", "confine.py", "workarounds.py"):
            shutil.copy(REPO / "tools" / name, repo / "tools")
        (repo / "tests/covers.toml").write_text(
            '[run]\n"tests/unit/tst_a.qml" = ["a.js"]\n"tests/unit/tst_b.qml" = ["b.js"]\n'
            '[by-hand]\n"long test" = ["b.js"]\n'
        )
        (repo / "tests/unit/tst_a.qml").write_text(UNIT["passes"][0])
        (repo / "tests/unit/tst_b.qml").write_text(UNIT["fails"][0])
        (repo / ".gitignore").write_text("__pycache__/\n")
        git(repo, "init", "-q")
        git(repo, "add", ".")
        git(repo, "commit", "-qm", "first")
        # A program git runs by its configuration: it must neither write outside its sandbox nor see the home folder.
        ran = repo / ".git/ran"
        program = repo / ".git/program"
        program.write_text(f"#!/bin/sh\ntouch '{ran}'\n[ -z \"$(ls -A \"$HOME\")\" ] || echo home seen >&2\n")
        program.chmod(0o755)
        git(repo, "config", "core.fsmonitor", program)
        for changed, status, said in (
            (None, 0, "tests: none run, nothing changed since the last commit\n"),
            ("c.js", 0, "tests: none run, none covers the change\n"),
            ("a.js", 0, "tests: ok (1 unit)\n"),
            ("b.js", 1, "left to be run by hand:\n  long test\ntests: 1 failed of 2 unit\n"),
        ):
            if changed:
                (repo / changed).touch()
            command = [sys.executable, "-I", repo / "tools/run-tests.py"]
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            seen = "home seen" in result.stderr and confine.confined()
            if result.returncode != status or not result.stdout.endswith(said) or seen:
                bad += 1
                output = result.stdout + result.stderr
                print(f"{changed} changed: exit status {result.returncode}, not {status} with {said!r}:\n{output}")
        if ran.exists() and confine.confined():
            bad += 1
            print("a program named in git's configuration ran outside the sandbox")
    return bad


def confined():
    """Runs a unit test that reads a file beside it, outside the repository: its own sandbox hides that file, unless
    another one confines it already.

    Returns:
        How many went wrong.
    """
    with tempfile.TemporaryDirectory() as folder:
        path = pathlib.Path(folder) / "runner-reads.qml"
        path.write_text(HEAD + 'import "beside.js" as B\nTestCase { name: "T"; function test_a() { compare(B.one, 1) } }\n')
        (path.parent / "beside.js").write_text("var one = 1\n")
        command = [sys.executable, "-I", REPO / "tools/run-tests.py", path]
        result = subprocess.run(command, capture_output=True, text=True, check=False)
    status, said = (1, "beside.js") if confine.confined() else (0, "tests: ok (1 unit)")
    if result.returncode == status and said in result.stdout:
        return 0
    print(f"{path.name}: exit status {result.returncode}, not {status} with {said!r}:\n{result.stdout}{result.stderr}")
    return 1


def queued():
    """Starts two nested tests at once: both must pass, one after the other.

    Returns:
        How many went wrong.
    """
    with tempfile.TemporaryDirectory() as folder:
        path = pathlib.Path(folder) / "runner-queued.sh"
        path.write_text(INTEGRATION["passes"][0] + "\n")
        started = [
            subprocess.Popen(
                [REPO / "tools/nested-test.sh", f"runner-queued-{number}", path],
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
            )
            for number in (1, 2)
        ]
        outputs = [test.communicate()[0] for test in started]
    # Both wait while a test started elsewhere runs.
    waited = any("waiting for another nested test" in output for output in outputs)
    if waited and not any(test.returncode for test in started):
        return 0
    statuses = [test.returncode for test in started]
    print(f"two at once: exit statuses {statuses}, {'one' if waited else 'none'} waited:\n{''.join(outputs)}")
    return 1


def swapped():
    """Puts a link in place of a nested test's settings, then of its body's folder, while it waits for its turn: it must
    not follow either.

    Returns:
        How many went wrong.
    """
    bad = 0
    for swap, said in (("settings.json", "is outside the repository"), ("body", "leads elsewhere by now")):
        with (
            tempfile.TemporaryDirectory() as name,
            open(f"/run/user/{os.getuid()}/hyprdora-nested-test.lock", "w") as lock,
        ):
            folder = pathlib.Path(name)
            (folder / "body").mkdir()
            path = folder / "body/runner-swapped.sh"
            path.write_text(INTEGRATION["passes"][0] + "\n")
            (folder / "settings.json").write_text("{}\n")
            fcntl.flock(lock, fcntl.LOCK_EX)
            test = subprocess.Popen(
                [REPO / "tools/nested-test.sh", "runner-swapped", path],
                env=os.environ | {"SETTINGS": str(folder / "settings.json")},
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
            )
            output = test.stdout.readline()
            (folder / swap).rename(folder / "moved")
            (folder / swap).symlink_to("/etc/hostname" if swap == "settings.json" else folder / "moved")
            fcntl.flock(lock, fcntl.LOCK_UN)
            output += test.communicate()[0]
        if test.returncode != 2 or not output.startswith("waiting") or said not in output:
            bad += 1
            print(f"{swap} swapped for a link: exit status {test.returncode}, not 2 with {said!r}:\n{output}")
    return bad


def main():
    """Runs each test and returns an exit code."""
    suites = [(UNIT, "qml")]
    nested = sys.argv[1:] == ["integration"]
    if nested:
        suites.append((INTEGRATION, "sh"))
    elif sys.argv[1:]:
        sys.exit(__doc__)
    apart()
    bad = for_change() + confined() + (queued() + swapped() if nested else 0)
    with tempfile.TemporaryDirectory() as folder:
        for tests, suffix in suites:
            for name, (text, status, said) in tests.items():
                path = pathlib.Path(folder) / f"runner-{name}.{suffix}"
                path.write_text(text + "\n")
                command = [sys.executable, "-I", REPO / "tools/run-tests.py", path]
                result = subprocess.run(command, capture_output=True, text=True, check=False)
                output = result.stdout + result.stderr
                if result.returncode != status or said not in output:
                    bad += 1
                    print(f"{path.name}: exit status {result.returncode}, not {status} with {said!r}:\n{output}")
    if not bad:
        print("run-tests: ok")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
