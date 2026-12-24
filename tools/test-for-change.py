#!/usr/bin/env python3
"""Tests tools/for-change.py: what it says for a file, which files it takes as changed, and that
tests/covers.toml names every test there is and only files there are."""

import importlib.util
import os
import sys
import tempfile
from pathlib import Path

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_git import apart, git

REPO = Path(__file__).resolve().parent.parent
SETTINGS = "tests/integration/settings.sh"
QML = ".claude/rules/qml.md"
SECURITY = ".claude/rules/security.md"
TESTS = ".claude/rules/tests.md"
SANDBOX = ".claude/rules/sandbox.md"
# A file, and the lines for it.
CASES = {
    "shell/scripts/nm-connect.py": f"rules: {QML}, {SECURITY}\n"
    "workarounds: quickshell-wifi-password (shell/scripts/nm-connect.py)\n"
    f"tests: {SETTINGS}\nby hand: tools/test-hotspot.py, tools/test-secrets.py",
    "shell/components/Exclusive.js": f"rules: {QML}\ntests: tests/unit/tst_Exclusive.qml, {SETTINGS}",
    "tests/unit/tst_Levels.qml": f"rules: {TESTS}\ntests: tests/unit/tst_Levels.qml, tools/test-for-change.py",
    "tools/test-hotspot.py": f"rules: {TESTS}\nby hand: tools/test-hotspot.py",
    "tools/sandbox-guard.py": f"rules: {SANDBOX}\ntests: tools/test-sandbox-guard.py",
    "tools/portal-protocols.sh": f"rules: {SECURITY}\nno test: tools/portal-protocols.sh",
    "kickstart/gone.ks": f"rules: {SECURITY}\nno test: kickstart/gone.ks",
    "docs/testing.md": "",
}


def load(name):
    """Imports a script of tools/, whose file name is not a module's."""
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), REPO / "tools" / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def changes(change):
    """What changed() finds in a repository with a file changed in each way."""
    with tempfile.TemporaryDirectory() as folder:
        git(folder, "init", "-q")
        for name in ("same", "edited", "staged", "deleted", "old name"):
            (Path(folder) / name).write_text(f"{name}\n")
        (Path(folder) / ".gitignore").write_text("ignored\n")
        git(folder, "add", ".")
        git(folder, "commit", "-qm", "first")
        if change.changed(folder):
            return ["something in a clean repository"]
        for name in ("edited", "staged", "new ą", "ignored"):
            (Path(folder) / name).write_text("other\n")
        git(folder, "add", "staged")
        git(folder, "mv", "old name", "new name")
        (Path(folder) / "deleted").unlink()
        # Listed by git as new but no file, as are the devices of an agent's sandbox, which a test cannot make.
        git(folder, "init", "-q", "no file")
        return change.changed(folder)


def main():
    """Runs the checks and returns an exit code."""
    # As in a git hook, where the throwaway repository must not be this one.
    os.environ["GIT_DIR"] = "/nonexistent"
    apart()
    change, runner = load("for-change"), load("run-tests")
    wrong = []

    def same(what, got, expected):
        if got != expected:
            wrong.append(f"{what}: expected {expected!r}, got {got!r}")

    for file, lines in CASES.items():
        same(file, "\n".join(change.report([file])), lines)
    same("changed files", changes(change), ["deleted", "edited", "new name", "new ą", "old name", "staged"])

    run, by_hand = change.covers()
    tests = {layer: {str(path.relative_to(REPO)) for path in find()} for layer, find in runner.LAYERS.items()}
    same("tests to run", sorted(run), sorted(tests["unit"] | tests["integration"] | tests["script"]))
    same("tests missing from by-hand", sorted(tests["system"] - set(by_hand)), [])
    there = [f for f in change.listed(REPO, "ls-files", "-co", "--exclude-standard", "-z") if (REPO / f).is_file()]
    rules = {rule.name: change.rule_paths(rule) for rule in (REPO / change.RULES).glob("*.md")}
    for name, patterns in (run | by_hand | rules).items():
        if not patterns:
            wrong.append(f"{name} names no files")
        wrong += [f"{name}: no file is {p}" for p in patterns if not any(change.matches(f, [p]) for f in there)]
    if wrong:
        print(*wrong, sep="\n")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
