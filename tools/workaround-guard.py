"""A hook of Claude Code when a file is read or edited: names the workarounds it holds.

A workaround of another program's fault (docs/workarounds.md) may no longer be needed, so before the code
around it is changed, whether it still is gets checked, as its entry says. The agent gets the reminder with the
tool's result, so only a read brings it before the change. Reads the hook's JSON on standard input and, when the
file has `Workaround: NAME` comments, answers with that reminder; otherwise says nothing.
"""

import json
import sys
from pathlib import Path

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import workarounds


def main() -> int:
    """Prints the reminder for the file.

    Returns:
        0 always: the call goes ahead.
    """
    path = json.load(sys.stdin)["tool_input"]["file_path"]
    names = workarounds.held(path)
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
