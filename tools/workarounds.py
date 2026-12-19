"""The `Workaround: NAME` comments that mark the code kept for another program's fault (docs/workarounds.md).

Imported by the scripts in tools/ that look for them.
"""

import re
from pathlib import Path

MARK = re.compile(r"Workaround: ([a-z0-9-]+)")


def named(text):
    """The names of the workarounds marked in a text, as often as they come."""
    return MARK.findall(text)


def held(path):
    """The names of the workarounds a file holds, each once, in order; none for one that cannot be read."""
    try:
        return sorted(set(named(Path(path).read_text(encoding="utf-8", errors="replace"))))
    except OSError:
        return []
