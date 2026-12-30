#!/usr/bin/python3 -I
"""Runs HyprDora's automated tests and says what failed.

Usage: tools/run-tests.py [LAYER|FILE...]
    unit         tests/unit: plain logic, by Qt Quick Test without a screen; under a second
    integration  tests/integration: the shell in a nested Hyprland (tools/nested-test.sh), about half a minute
    script       the tests of the scripts in tools/ themselves; a few seconds
    system       a whole system in the enc machine of tools/vm.sh, installed and off, after make rpm; long, so
                 only when asked for. tools/test-firmware-binding.py says what else it needs
Without arguments the tests run that tools/for-change.py names for the files changed since the last commit. Each is
listed with the changed files it covers by tests/covers.toml, which does not mean that it runs all their code; so are
those left to be run by hand, and the files no test covers. A FILE is one test of any layer, such as
tests/unit/tst_Levels.qml or tools/test-hotspot.py.

Beside that it prints one line when all passed, otherwise each test that failed with what went wrong, and exits
with 1. A test that could not start, took too long or checked nothing has failed. QT_BIN as in the Makefile.
"""

import argparse
import importlib.util
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import confine

REPO = pathlib.Path(__file__).resolve().parent.parent
RUNNER = pathlib.Path(os.environ.get("QT_BIN") or "/usr/lib64/qt6/bin") / "qmltestrunner"
UNIT_TIMEOUT = 60
# What Qt Quick Test runs around a file's own tests.
AROUND = ("::initTestCase", "::cleanupTestCase")
SCRIPT = (
    "tools/test-confine.py", "tools/test-for-change.py", "tools/test-lint-changed.py", "tools/test-make-rpm.py",
    "tools/test-pre-commit.py", "tools/test-run-tests.py", "tools/test-sandbox-guard.py", "tools/test-vm-log.py",
    "tools/test-vm-script.py",
)
SYSTEM = (
    "tools/test-hotspot.py", "tools/test-lock.py", "tools/test-password.py", "tools/test-boot-unlock.py",
    "tools/test-firmware-binding.py", "tools/test-restart.py", "tools/test-secrets.py",
)
LAYERS = {
    "unit": lambda: sorted((REPO / "tests/unit").glob("tst_*.qml")),
    "integration": lambda: sorted((REPO / "tests/integration").glob("*.sh")),
    "script": lambda: [REPO / name for name in SCRIPT],
    "system": lambda: [REPO / name for name in SYSTEM],
}


def unit(path):
    """Runs a Qt Quick Test file, which sees no home folder and no file outside the repository but itself.

    Returns:
        What went wrong, a line each; nothing when it passed.
    """
    if not RUNNER.is_file():
        return [f"{RUNNER} is missing: run make deps"]
    with tempfile.TemporaryDirectory() as folder:
        report = pathlib.Path(folder) / "report.xml"
        qt = RUNNER.parent.parent
        sandbox = confine.confined(
            *(["--ro-bind", qt, qt] if confine.HOME in qt.parents else []),
            "--ro-bind", REPO, REPO, "--ro-bind", path, path, "--bind", folder, folder,
            "--setenv", "QT_QPA_PLATFORM", "offscreen",
        )  # fmt: skip
        command = [*sandbox, RUNNER, "-input", path, "-o", f"{report},junitxml"]
        env = os.environ | {"QT_QPA_PLATFORM": "offscreen"}
        try:
            result = subprocess.run(command, env=env, capture_output=True, text=True, timeout=UNIT_TIMEOUT, check=False)
        except FileNotFoundError:
            return [f"{confine.BWRAP} is missing: run make deps-test"]
        except subprocess.TimeoutExpired:
            return [f"not finished after {UNIT_TIMEOUT} s"]
        try:
            # Qt's own report of the repository's own test, not data from elsewhere.
            cases = ET.parse(report).getroot().findall("testcase")  # noqa: S314
        except (OSError, ET.ParseError):
            return [f"no results, exit status {result.returncode}: {(result.stdout + result.stderr).strip()}"]
    wrong = []
    for case in cases:
        for failure in case.findall("failure") + case.findall("error"):
            detail = " ".join((failure.text or "").split())
            wrong.append(f"{case.get('name')}: {failure.get('message')} {detail}".rstrip())
        # Neither is a failure to Qt, though nothing was checked.
        if case.find("skipped") is not None:
            wrong.append(f"{case.get('name')}: skipped")
        if "no data supplied" in (case.findtext("system-err") or ""):
            wrong.append(f"{case.get('name')}: its data has no rows")
    if not wrong and all(case.get("name").endswith(AROUND) for case in cases):
        return ["it has no tests"]
    if not wrong and result.returncode != 0:
        return [f"exit status {result.returncode}: {(result.stdout + result.stderr).strip()}"]
    return wrong


def integration(path):
    """Runs a test in a nested Hyprland; returns as unit does."""
    name = f"integration-{path.stem}"
    result = subprocess.run([REPO / "tools/nested-test.sh", name, path], capture_output=True, text=True, check=False)
    if result.returncode != 0:
        return (result.stdout + result.stderr).strip().splitlines() or [f"exit status {result.returncode}"]
    # From what it says, as another test of that name may have its result folder by now.
    if not re.search(r"^[1-9]\d* checks$", result.stdout, re.MULTILINE):
        return ["it checked nothing"]
    return []


def script(path):
    """Runs a test of the scripts in tools/; returns as unit does."""
    result = subprocess.run([sys.executable, "-I", path], capture_output=True, text=True, check=False)
    if result.returncode != 0:
        return (result.stdout + result.stderr).strip().splitlines() or [f"exit status {result.returncode}"]
    return []


def system(path):
    """Runs a test of the test machine, its progress shown as it goes; returns as unit does."""
    status = subprocess.run([path], check=False).returncode
    return [f"exit status {status}, see above"] if status != 0 else []


def for_change():
    """The tests to run for the files changed since the last commit and the commands left to be run by hand, each with
    the files it covers, and the files without a test; None when nothing changed."""
    # Its file name is not a module's.
    spec = importlib.util.spec_from_file_location("for_change", REPO / "tools/for-change.py")
    change = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(change)
    files = change.changed()
    return [*(change.covering(table, files) for table in change.covers()), change.uncovered(files)] if files else None


def main():
    """Runs the tests asked for and returns an exit code."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("what", nargs="*", metavar="LAYER|FILE")
    what = parser.parse_args().what
    tests, by_hand, uncovered = {}, {}, []
    if not what:
        found = for_change()
        if found is None:
            print("tests: none run, nothing changed since the last commit")
            return 0
        tests, by_hand, uncovered = found
        what = [REPO / name for name in tests]
    files = []
    for name in what:
        found = LAYERS[name]() if name in LAYERS else [pathlib.Path(name).resolve()]
        if not found:
            parser.error(f"there are no {name} tests")
        files += found
    ran = dict.fromkeys(LAYERS, 0)
    failed = 0
    for path in dict.fromkeys(files):
        if not path.is_file():
            parser.error(f"no test {path}")
        if path in LAYERS["system"]():
            layer, run = "system", system
        elif path in LAYERS["script"]():
            layer, run = "script", script
        elif path.suffix == ".qml":
            layer, run = "unit", unit
        elif path.suffix == ".sh":
            layer, run = "integration", integration
        else:
            parser.error(f"{path} is not a test")
        ran[layer] += 1
        wrong = run(path)
        if wrong:
            failed += 1
            shown = path.relative_to(REPO) if path.is_relative_to(REPO) else path
            print(f"FAILED {shown}", *(f"  {line}" for line in wrong), sep="\n", flush=True)
    for test, covered in tests.items():
        print(f"{test}: {', '.join(covered)}")
    if by_hand:
        print("left to be run by hand:", *(f"{test}: {', '.join(covered)}" for test, covered in by_hand.items()), sep="\n  ")
    if uncovered:
        print(f"no test: {', '.join(uncovered)}")
    if not files:
        print("tests: none run, none covers the change")
        return 0
    counts = ", ".join(f"{count} {layer}" for layer, count in ran.items() if count)
    print(f"tests: {failed} failed of {counts}" if failed else f"tests: ok ({counts})")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
