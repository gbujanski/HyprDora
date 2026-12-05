"""Reports a size in QML written as a bare number, which make lint treats as an error: every size goes
through the theme's scale, Theme.px(8) or a Theme token, so a new text size applies to it at once.

A size is a binding or an assignment to width, height, spacing or space, a margin, a padding, an inset,
an indent, a radius, a stroke, a pixel size, an offset, x or y, or to a property whose name ends in one
of them. In it a number is allowed when it is 0 or 1, the argument of px(), an index, a divisor, or a factor
next to *: a factor cannot be told from a size by its place, so `count * 30` is left to the reviewer.
Not checked:

- borders and lines (border.width, lineWidth), which keep their width at any text size;
- config/, where Theme defines the sizes and Settings holds values such as the pointer's size;
- a line that says why its number is not the shell's own size in a comment starting `unscaled:`, such
  as a window's size from Hyprland.

Usage: check-sizes.py FILE...
"""

import re
import sys

SIZE_NAME = (
    r"(?:[\w.]*\.)?(?:\w*(?:[Ww]idth|[Hh]eight|[Ss]pacing|[Mm]argins?|[Pp]adding|[Rr]adius|[Ss]ize|Offset|[Ii]nset"
    r"|[Ii]ndent|[Gg]ap|[Ss]pace|[Ss]troke)|margins\.(?:left|right|top|bottom)|x|y)"
)
BINDING = re.compile(rf"^\s*(?:readonly\s+)?(?:property\s+\w+\s+)?({SIZE_NAME})\s*:\s*(.*)$")
ASSIGNMENT = re.compile(rf"\b\w+\.({SIZE_NAME})\s*=\s*([^=].*)$")
NOT_SIZES = re.compile(r"(?:^|\.)(?:border\.width|lineWidth)$")
NUMBER = re.compile(r"(?<![\w.])\d+(?:\.\d+)?(?![\w.])")
STRING = re.compile(r"\"(?:[^\"\\]|\\.)*\"|'(?:[^'\\]|\\.)*'|`(?:[^`\\]|\\.)*`")


def size_numbers(line):
    """The name and the spans, within the line, of the numbers written as sizes rather than through the
    scale."""
    if "// unscaled:" in line:
        return None, []
    m = BINDING.match(line) or ASSIGNMENT.search(line)
    if not m or NOT_SIZES.search(m.group(1)):
        return None, []
    offset = m.start(2)
    code = STRING.sub(lambda s: " " * len(s.group()), m.group(2)).split("//")[0]
    spans = []
    for n in NUMBER.finditer(code):
        if float(n.group()) in (0, 1):
            continue
        before = code[: n.start()].rstrip()
        after = code[n.end() :].lstrip()
        if before.endswith(("px(", "*", "/", "%", "[")) or after.startswith("*"):
            continue
        spans.append((offset + n.start(), offset + n.end()))
    return m.group(1), spans


def main(paths):
    errors = 0
    for path in paths:
        if "/config/" in path:
            continue
        with open(path) as f:
            for number, line in enumerate(f, 1):
                name, spans = size_numbers(line)
                for start, end in spans:
                    print(f"{path}:{number}: {name} written as {line[start:end]}, not through Theme.px or a Theme size")
                    errors += 1
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
