#!/usr/bin/env python3
"""Tests what keeps a coding agent off the author's computer: tools/sandbox-guard.py, by commands it must refuse and
let through, none of which is run, and that .claude/settings.json still has the rest."""

import json
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
# A command, the folder it is started from and whether it is let through.
COMMANDS = (
    ("tools/run-tests.py", REPO, True),
    ("tools/vm.sh enc run", REPO / "tests", False),
    ("./tools/vm.sh enc run", "/tmp", False),  # noqa: S108
    ("grep -n x tools/vm.sh", REPO / "tests", True),
    ("make lint", REPO / "tests", True),
)
# What runs outside the sandbox, with all it loads.
TRUSTED = ("tools", ".githooks")


def allowed(text):
    """Runs the hook as Claude Code does and says whether it lets the call through."""
    command = [sys.executable, "-I", REPO / "tools/sandbox-guard.py"]
    return subprocess.run(command, input=text, capture_output=True, text=True, check=False).returncode == 0


def settings():
    """What .claude/settings.json lacks, a line each."""
    given = json.loads((REPO / ".claude/settings.json").read_text())
    sandbox, permissions = given["sandbox"], given["permissions"]
    hooks = [hook for entry in given["hooks"]["PreToolUse"] for hook in entry["hooks"]]
    guards = [hook for hook in hooks if "sandbox-guard.py" in hook["command"]]
    needed = {
        "the sandbox is on": sandbox["enabled"] and sandbox["failIfUnavailable"],
        "no command leaves it by itself": sandbox["allowUnsandboxedCommands"] is False,
        "no edit outside the repository": permissions["blockWritesOutsideWorkingDirectories"],
        "a fault of the hook refuses the command": guards and all(hook.get("onFailure") == "block" for hook in guards),
    }
    for folder in TRUSTED:
        needed[f"no shell command writes to {folder}/"] = f"./{folder}" in sandbox["filesystem"]["denyWrite"]
        needed[f"the author is asked about an edit in {folder}/"] = f"Edit(/{folder}/**)" in permissions["ask"]
    return [f".claude/settings.json no longer sees to it: {what}" for what, kept in needed.items() if not kept]


def main():
    """Runs the checks and returns an exit code."""
    wrong = [
        f"wrong answer to {command!r} in {folder}"
        for command, folder, expected in COMMANDS
        if allowed(json.dumps({"cwd": str(folder), "tool_name": "Bash", "tool_input": {"command": command}})) != expected
    ]
    if allowed("not JSON"):
        wrong.append("a call it cannot read is let through")
    wrong += settings()
    for line in wrong:
        print(f"sandbox guard: {line}")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
