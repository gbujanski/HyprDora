"""The files an agent's edit touches, read from the JSON its hook gets: Claude Code names one file, Codex gives
a patch that may hold several.

Imported by the hooks in tools/; run by itself, it reads that JSON on standard input and prints the files that
are there after the edit, one per line, as full paths.
"""

import json
import os
import re
import sys

PATCH_FILE = re.compile(r"^\s*\*\*\* (?:(?:Add|Update|Delete) File|Move to): (.+?)\s*$", re.MULTILINE)


def in_patch(text):
    """The files a patch in Codex's format adds, changes, deletes or moves to, as it writes them."""
    return PATCH_FILE.findall(text)


def of_call(call):
    """The files a tool call edits.

    Args:
        call: the hook's input.

    Returns:
        Their full paths; none for a call that is not an edit.
    """
    given = call.get("tool_input") or {}
    names = [given[key] for key in ("file_path", "notebook_path") if key in given]
    if call.get("tool_name") == "apply_patch":
        names += in_patch(given.get("command", ""))
    folder = call.get("cwd") or os.getcwd()
    return [os.path.join(folder, os.path.expanduser(name)) for name in names]


if __name__ == "__main__":
    for path in of_call(json.load(sys.stdin)):
        if os.path.isfile(path):
            print(path)
