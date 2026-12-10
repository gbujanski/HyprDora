"""A Claude Code hook before a file is edited: names the workarounds the file holds.

A workaround of another program's fault (docs/workarounds.md) may no longer be needed, so before the code
around it is changed, whether it still is gets checked, as its entry says. Reads the hook's JSON on standard
input and, when the file has `Workaround: NAME` comments, gives Claude that reminder; otherwise says nothing.
"""

import json
import re
import sys

MARK = re.compile(r"Workaround: ([a-z0-9-]+)")


def main() -> int:
    """Prints the reminder for the file about to be edited.

    Returns:
        0 always: the edit goes ahead.
    """
    try:
        path = json.load(sys.stdin)["tool_input"]["file_path"]
        with open(path, encoding="utf-8", errors="replace") as f:
            names = sorted(set(MARK.findall(f.read())))
    except (OSError, KeyError, TypeError, ValueError):
        return 0
    if not names:
        return 0
    reminder = (
        f"{path} holds a workaround of another program's fault: {', '.join(names)}. Before changing the code "
        "around it, check whether it is still needed, as its entry in docs/workarounds.md says, and tell the "
        "author if the fault is fixed."
    )
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": reminder}}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
