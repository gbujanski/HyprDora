"""Reports where a Markdown page points to something that is not there, which make lint treats as an error:

- a link to a file that does not exist, or to a heading the page does not have;
- a page or a skill named in backticks, such as `docs/testing.md` or `.claude/rules/qml.md`, that does not exist.

Links to the web are not checked, nor anything in a code block. A name with a part in capitals, such as
`.agents/skills/NAME/SKILL.md`, stands for any.

Usage: check-links.py FILE...  (run from the repository's root)
"""

import re
import sys
from pathlib import Path

LINK = re.compile(r"\]\((?![a-z]+:)([^)#\s]*)(?:#([^)\s]+))?\)")
NAMED = re.compile(r"`((?:docs|\.agents|\.claude)/[\w./-]+\.md)`")
CODE = re.compile(r"^\s*(```|~~~).*?^\s*\1", re.MULTILINE | re.DOTALL)


def without_code(path):
    """A page's text with its code blocks emptied, so the line numbers stay."""
    return CODE.sub(lambda m: "\n" * m[0].count("\n"), path.read_text(encoding="utf-8"))


def anchors(path):
    """The names GitHub gives a page's headings, a repeated one with a number after it."""
    found = set()
    for title in re.findall(r"^#+\s+(.*?)\s*$", without_code(path), re.MULTILINE):
        # A link in a heading counts by its text.
        text = re.sub(r"\[([^]]*)\]\([^)]*\)", r"\1", title).lower()
        name = re.sub(r"[^\w\- ]", "", text).replace(" ", "-")
        number = 0
        while (unique := f"{name}-{number}" if number else name) in found:
            number += 1
        found.add(unique)
    return found


def main(files):
    """Prints each broken link and returns the exit status."""
    errors = []
    for page in map(Path, files):
        for number, line in enumerate(without_code(page).split("\n"), 1):
            for target, heading in LINK.findall(line):
                path = page.parent / target if target else page
                if not path.exists():
                    errors.append(f"{page}:{number}: links to {target}, which does not exist")
                elif heading and path.suffix == ".md" and heading not in anchors(path):
                    errors.append(f"{page}:{number}: links to #{heading}, which {path.name} has no heading for")
            for name in NAMED.findall(line):
                if not re.search(r"/[A-Z]+/", name) and not Path(name).exists():
                    errors.append(f"{page}:{number}: names {name}, which does not exist")
    for error in errors:
        print(error)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
