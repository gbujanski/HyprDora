"""A hook of Claude Code and Codex before files are edited: names the workarounds they hold.

A workaround of another program's fault (docs/workarounds.md) may no longer be needed, so before the code
around it is changed, whether it still is gets checked, as its entry says. Reads the hook's JSON on standard
input and, when a file has `Workaround: NAME` comments, gives the agent that reminder; otherwise says nothing.
"""

import json
import re
import sys
from pathlib import Path

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import edited_files

MARK = re.compile(r"Workaround: ([a-z0-9-]+)")


def main() -> int:
    """Prints the reminder for the files about to be edited.

    Returns:
        0 always: the edit goes ahead.
    """
    try:
        paths = edited_files.of_call(json.load(sys.stdin))
    except (AttributeError, TypeError, ValueError):
        return 0
    held = []
    for path in paths:
        try:
            names = sorted(set(MARK.findall(Path(path).read_text(encoding="utf-8", errors="replace"))))
        except OSError:
            continue
        if names:
            held.append(f"{path} holds a workaround of another program's fault: {', '.join(names)}.")
    if not held:
        return 0
    reminder = (
        f"{' '.join(held)} Before changing the code "
        "around it, check whether it is still needed, as its entry in docs/workarounds.md says, and tell the "
        "author if the fault is fixed."
    )
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": reminder}}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
