"""A hook of Claude Code and Codex for what their sandbox leaves open on the author's computer.

The sandbox (.claude/settings.json, .codex/) keeps the agent's shell commands off the running system. It does not hold
the tools that edit files, nor the scripts that have to run outside it. So this refuses

- an edit of a file outside the folders the agent works in, or of the files that set the sandbox up;
- a script that runs outside it, started from another folder than the repository, where its name could be another
  file's, or with a variable that is not one of its own: USB hands the author's devices to a test machine, and PATH or
  BASH_ENV would run something else.

And it asks the author about each edit in tools/ and .githooks/, which hold those scripts, the hooks and all they load:
what is written there runs outside the sandbox next. Shell commands cannot write there at all, by the same settings.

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
# Where an agent may write: the repository, Claude's own notes, its scratchpad and the author's report files.
WRITABLE = (REPO, HOME / ".claude" / "projects", Path(f"/tmp/claude-{os.getuid()}"))  # noqa: S108
REPORTS = re.compile(re.escape(str(HOME / "repos")) + r"/HyprDora-[^/]+\.md")
# What sets the sandbox up, or git, which runs the programs its configuration names: only the author changes it.
SETUP = (REPO / ".codex", REPO / ".claude" / "settings.json", REPO / ".claude" / "settings.local.json", REPO / ".git")
# What runs outside the sandbox, with all it loads: whole folders, as Python would also load a new file there in place of
# a module of its own.
TRUSTED = (REPO / "tools", REPO / ".githooks")
# What runs outside the sandbox, as .claude/settings.json and .codex/rules/sandbox.rules list it.
OUTSIDE = (
    "tools/nested-test.sh", "tools/vm.sh", "tools/run-tests.py", "tools/test-lock.py", "tools/test-boot-unlock.py",
    "tools/test-firmware-binding.py", "tools/test-hotspot.py", "tools/test-run-tests.py",
)
# The variables their headers name, but USB, which is the author's.
VARIABLES = {
    "SETTINGS", "STATE", "DATA", "EMPTY_CONFIG", "KEYRING", "HOOKS", "OPENMETEO", "SCREENS", "UPOWER", "LAYOUT",
    "TIMEOUT", "GL", "MEMORY", "CPUS", "ISO",
}
IN_QUOTES = r"""(?:"(?:[^"\\]|\\.)*"|'[^']*')"""
ASSIGNED = rf"""(?:(?=["']\w+=){IN_QUOTES}|[A-Za-z_]\w*\+?=(?:{IN_QUOTES}|\$\([^()]*\)|\\[^\n]|[^\s"'\\;&|()])*)"""
SCRIPT = rf"(?:\S*/)?(?:{'|'.join(re.escape(name) for name in OUTSIDE)})(?![\w.-])"
WORDS = r"(?:env|export|command|exec|nohup|nice|time|timeout|stdbuf|setsid|bash|sh|zsh|if|then|else|elif|do|while|until|[!{])(?=\s)"
# An option with a value of its own, as in env -u NAME, is taken with it.
OPTION = rf"-\S+(?:[ \t]+(?!{WORDS}|{SCRIPT})[A-Za-z/.][^\s=;&|]*(?=\s))?"
# Such a script at the start of a command, after variables and the programs that run another one.
STARTED = re.compile(
    rf"(?:^|[;&|(])[ \t]*((?:(?:{ASSIGNED}|{WORDS}|{OPTION}|(?:\d*|&)[<>]+&?[ \t]*[^\s;&|]+|\d\S*)[\s\\]+)*+){SCRIPT}", re.MULTILINE | re.DOTALL
)
NAME = re.compile(r"""(?:^|\s)["']?([A-Za-z_]\w*)\+?=""")
# What changes the folder or the variables for the commands after it.
BEFORE = re.compile(r"(?:^|[\s;&|({])(?:cd|pushd|export|declare|typeset)\s")


def command_refusal(command, folder):
    """Says why a shell command run in a folder is refused, or None."""
    for match in STARTED.finditer(command):
        unknown = sorted(set(NAME.findall(match[1])) - VARIABLES)
        if unknown:
            return f"{', '.join(unknown)} is set for a script that runs outside the sandbox"
        if BEFORE.search(command[: match.start(1)]) or Path(folder).resolve() != REPO:
            return "a script that runs outside the sandbox is started by itself, from the repository's own folder"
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
        if not (any(root in path.parents for root in WRITABLE) or REPORTS.fullmatch(str(path))):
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
        answer("deny", f"Refused: {asked}. Write the change to a file in build/ and give the author the command to apply it.")
    elif asked:
        answer("ask", asked)
    return 0


if __name__ == "__main__":
    sys.exit(main())
