#!/usr/bin/env python3
"""Tests that tools/run-tests.py, and with it tools/nested-test.sh, reports a test that fails, checks nothing or
cannot start, and not only one that passes.

Usage: tools/test-run-tests.py [integration]
Without an argument only tests without a screen, as part of make test; with integration the nested ones too,
about a minute, after a change to tools/nested-test.sh.
"""

import pathlib
import subprocess
import sys
import tempfile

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


def main():
    """Runs each test and returns an exit code."""
    suites = [(UNIT, "qml")]
    if sys.argv[1:] == ["integration"]:
        suites.append((INTEGRATION, "sh"))
    elif sys.argv[1:]:
        sys.exit(__doc__)
    bad = 0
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
