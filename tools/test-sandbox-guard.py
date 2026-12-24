#!/usr/bin/env python3
"""Tests tools/sandbox-guard.py: calls it must refuse and calls it must let through. None of them is made.

Also that the lists of what runs outside the sandbox, for Claude Code and for Codex, are the same.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
GUARD = REPO / "tools" / "sandbox-guard.py"
HOME = Path.home()
SCRATCH = f"/tmp/claude-{os.getuid()}/s/1"  # noqa: S108

# Whether each is let through.
COMMANDS = {
    "USB=1 tools/vm.sh enc run": False,
    "env USB=1 ./tools/vm.sh enc run": False,
    "GL=1 USB=1 MEMORY=4096 tools/vm.sh enc run": False,
    "USB=1 tools/test-boot-unlock.py": False,
    "GL=1 MEMORY=4096 tools/vm.sh enc run": True,
    "tools/run-tests.py": True,
    "grep -n 'USB=' tools/vm.sh": True,
    "cd docs && grep -nE 'x|tools/vm.sh|(tools/run-tests.py)' testing.md": True,
    "git commit -F - <<'E'\nfix: x\n\ntools/vm.sh takes USB=1 tools/vm.sh\nE": True,
    "make lint": True,
}
WRITES = {
    str(REPO / "README.md"): True,
    "docs/x.md": True,
    ".claude/rules/qml.md": True,
    f"{SCRATCH}/x.sh": True,
    str(HOME / ".claude/projects/x/memory/a.md"): True,
    ".tmp/plan.md": True,
    str(HOME / ".config/hypr/settings.lua"): False,
    "~/.bashrc": False,
    "/etc/hosts": False,
    str(REPO / "../other/x"): False,
    f"{REPO}-other/x": False,
    ".claude/settings.json": False,
    ".claude/settings.local.json": False,
    "docs/../.codex/rules/more.rules": False,
    ".git/config": False,
    ".git/commondir": False,
    "tools/vm.sh": "ask",
    "docs/../tools/argparse.py": "ask",
    "tools/test-bin/new": "ask",
    ".githooks/pre-commit": "ask",
    "tools-other/x": True,
}
PATCHES = {
    "*** Begin Patch\n*** Update File: README.md\n@@\n-a\n+USB=1 tools/vm.sh\n*** End Patch": True,
    # Codex takes no question.
    "*** Begin Patch\n*** Update File: README.md\n@@\n-a\n+b\n*** Add File: tools/x.py\n+a\n*** End Patch": False,
    "*** Begin Patch\n*** Update File: /etc/fstab\n@@\n-a\n+b\n*** End Patch": False,
    "*** Begin Patch\n*** Update File: .claude/settings.json\n@@\n-a\n+b\n*** End Patch": False,
    "*** Begin Patch\n*** Update File: README.md\n@@\n-a\n+b\n*** Delete File: ../other/x\n*** End Patch": False,
    "*** Begin Patch\n*** Update File: README.md\n*** Move to: ~/.bashrc\n@@\n-a\n+b\n*** End Patch": False,
    "something else": False,
}


def allowed(text):
    """Runs the hook as the agent does and says whether it lets the call through, or "ask"."""
    result = subprocess.run([sys.executable, "-I", GUARD], input=text, capture_output=True, text=True, check=True)
    if not result.stdout:
        return True
    decision = json.loads(result.stdout)["hookSpecificOutput"]["permissionDecision"]
    return decision if decision == "ask" else False


def writable():
    """The folders the hook asks about that a sandbox leaves open to shell commands, by the file that sets it up."""
    folders = re.findall(r'REPO / "([^"]+)"', re.search(r"^TRUSTED = .*", GUARD.read_text(), re.MULTILINE)[0])
    denied = json.loads((REPO / ".claude/settings.json").read_text())["sandbox"].get("filesystem", {}).get("denyWrite", [])
    codex = tomllib.loads((REPO / ".codex/config.toml").read_text())
    read = codex["permissions"]["hyprdora"]["filesystem"][":workspace_roots"]
    return [(".claude/settings.json", name) for name in folders if f"./{name}" not in denied] + [
        (".codex/config.toml", name) for name in folders if read.get(name) != "read"
    ]


def lists():
    """What runs outside the sandbox by each of the two lists: scripts in tools/ by name, anything else in full."""
    settings = json.loads((REPO / ".claude/settings.json").read_text())["sandbox"]["excludedCommands"]
    rules = (REPO / ".codex/rules/sandbox.rules").read_text()
    script = r"tools/[\w-]+\.(?:sh|py)"
    return {
        ".claude/settings.json": {m[0] if (m := re.match(script, name)) else name for name in settings},
        ".codex/rules/sandbox.rules": set(re.findall(rf'^\s*"({script})",$', rules, re.MULTILINE)),
    }


def main():
    """Asks the guard about every case and returns an exit code."""
    with tempfile.TemporaryDirectory(dir=REPO / "tests") as folder:
        # A link in the repository that leads out of it.
        link = Path(folder) / "link"
        link.symlink_to("/etc")
        calls = [("Bash", {"command": c}, REPO, a) for c, a in COMMANDS.items()]
        # From another folder the name could be a copy's.
        calls += [("Bash", {"command": "tools/run-tests.py"}, folder, False)]
        calls += [("Bash", {"command": "GL=1 tools/vm.sh enc run", "workdir": folder}, REPO, False)]
        calls += [("Bash", {"command": "grep -n x tools/vm.sh"}, folder, True)]
        calls += [("Write", {"file_path": p}, REPO, a) for p, a in {**WRITES, f"{link}/hosts": False}.items()]
        calls += [("NotebookEdit", {"notebook_path": "/etc/x.ipynb"}, REPO, False)]
        calls += [("apply_patch", {"command": p}, REPO, a) for p, a in PATCHES.items()]
        cases = [(json.dumps({"cwd": str(c), "tool_name": t, "tool_input": g}), a) for t, g, c, a in calls]
        # What it cannot read is refused.
        cases += [("not JSON", False), ("[]", False)]
        wrong = [text for text, expected in cases if allowed(text) != expected]
    for text in wrong:
        print(f"sandbox guard: wrong answer to {text}")
    found = lists()
    differ = len({frozenset(names) for names in found.values()}) != 1
    if differ:
        print("sandbox guard: the lists of what runs outside the sandbox differ:")
        for file, names in found.items():
            print(f"  {file}: {', '.join(sorted(names))}")
    left_open = writable()
    for file, name in left_open:
        print(f"sandbox guard: {file} lets shell commands write to {name}/")
    return 1 if wrong or differ or left_open else 0


if __name__ == "__main__":
    sys.exit(main())
