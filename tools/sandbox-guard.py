"""A hook of Claude Code before a shell command: refuses a script in tools/ started from another folder than the
repository.

Some of these scripts run outside the agent's sandbox, by their names (excludedCommands in .claude/settings.json). In a
copy of the repository the same name would run outside it too, with changes the author was not asked about. The rest of
what keeps an agent off the author's computer is in the settings themselves.

It guards against a mistake, not an attack, so it looks only at how a command starts. Reads the hook's JSON on standard
input; exit status 2 refuses the command, and so does any fault here, as the settings say.
"""

import json
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


def main() -> int:
    """Answers the hook.

    Returns:
        2 for a command that is refused, with the reason on standard error, otherwise 0.
    """
    call = json.load(sys.stdin)
    if re.match(r"\s*(?:\./)?tools/", call["tool_input"].get("command", "")) and Path(call["cwd"]).resolve() != REPO:
        print(f"Refused: a script in tools/ is started from {REPO}, the repository's own folder.", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
