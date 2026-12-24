"""A hook of Claude Code and Codex for what their sandbox leaves open on the author's computer.

The sandbox (.claude/settings.json, .codex/) keeps the agent's shell commands off the running system. It does not hold
the tools that edit files, nor the scripts that have to run outside it. So this refuses

- an edit of a file outside the folders the agent works in, or of the files that set the sandbox up;
- a script in tools/ started from another folder than the repository: in a copy of it, the same name runs outside the
  sandbox too, but the author was not asked about the changes there;
- USB=1 before a script in tools/, which hands the author's devices to a test machine.

And it asks the author about each edit in tools/ and .githooks/, which hold those scripts, the hooks and all they load:
what is written there runs outside the sandbox next. Shell commands cannot write there at all, by the same settings.

It guards against a mistake, not an attack, so it looks only at how a command starts and does not take it apart.

Reads the hook's JSON on standard input and answers with a refusal or a question and its reason, or says nothing. A
call it cannot read is refused too.
"""

import json
import os
import re
import sys
from pathlib import Path

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import edited_files

REPO = Path(__file__).resolve().parent.parent
HOME = Path.home()
# Where an agent may write: the repository, its .tmp/ for short-lived work included, Claude's own notes and its scratchpad.
WRITABLE = (REPO, HOME / ".claude" / "projects", Path(f"/tmp/claude-{os.getuid()}"))  # noqa: S108
# What sets the sandbox up, or git, which runs the programs its configuration names: only the author changes it.
SETUP = (REPO / ".codex", REPO / ".claude" / "settings.json", REPO / ".claude" / "settings.local.json", REPO / ".git")
# What runs outside the sandbox, with all it loads: whole folders, as Python would also load a new file there in place of
# a module of its own.
TRUSTED = (REPO / "tools", REPO / ".githooks")
# A command that starts with a script in tools/, and the variables before it.
SCRIPT = re.compile(r"\s*(?:env\s+)?((?:\w+=\S*\s+)*)(?:\./)?tools/")


def command_refusal(command, folder):
    """Says why a shell command run in a folder is refused, or None."""
    script = SCRIPT.match(command)
    if script and re.search(r"\bUSB=", script[1]):
        return "USB hands the author's devices to a test machine, which only the author does"
    if script and Path(folder).resolve() != REPO:
        return "a script in tools/ is started from the repository's own folder"
    return None


def refusal(call):
    """Says why a tool call is refused.

    Args:
        call: the hook's input.

    Returns:
        The reason, or None when the call may go ahead.
    """
    paths = edited_files.of_call(call)
    given = call.get("tool_input") or {}
    if call.get("tool_name") == "apply_patch":
        if not paths:
            return "the patch names no file"
    elif reason := command_refusal(given.get("command", ""), given.get("workdir") or call.get("cwd") or os.getcwd()):
        return reason
    for name in paths:
        # Links are followed, as the edit would.
        path = Path(name).resolve()
        if any(path == setup or setup in path.parents for setup in SETUP):
            return f"{path} sets up the sandbox or git, which only the author changes"
        if not any(root in path.parents for root in WRITABLE):
            return f"{path} is outside the repository and the scratchpad"
    return None


def question(call):
    """Says what the author is asked before a tool call that is not refused, or None."""
    for name in edited_files.of_call(call):
        path = Path(name).resolve()
        if any(path == folder or folder in path.parents for folder in TRUSTED):
            return f"{path.relative_to(REPO)} runs outside the sandbox, or is loaded by what does"
    return None


def answer(decision, reason):
    """Prints the hook's answer."""
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse", "permissionDecision": decision, "permissionDecisionReason": reason,
    }}))


def main() -> int:
    """Answers the hook.

    Returns:
        0 always: the refusal is in the answer.
    """
    asked = None
    try:
        call = json.load(sys.stdin)
        reason = refusal(call)
        asked = question(call)
    except Exception as error:  # noqa: BLE001 - any fault here has to refuse, as a failed hook lets the call through
        reason = f"tools/sandbox-guard.py failed: {type(error).__name__}: {error}"
    if reason:
        answer("deny", f"Refused: {reason}. Do not look for a way around; ask the author if it is needed.")
    elif asked and call["tool_name"] == "apply_patch":
        # Codex takes no question from a hook, and goes on with the call.
        answer("deny", f"Refused: {asked}. Write the change to a file in .tmp/ and give the author the command to apply it.")
    elif asked:
        answer("ask", asked)
    return 0


if __name__ == "__main__":
    sys.exit(main())
