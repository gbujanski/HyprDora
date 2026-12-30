"""Reports QML that writes a value straight into code another program runs, which make lint treats as an
error (docs/security.md, Text from outside):

- a `sh -c` script written as a template literal with `${...}` in it: a value goes to the script as an
  argument after it ("$1"), never into its text;
- Lua built in a template literal with a value inside quotes, "${...}": a value goes in through
  Strings.luaString, which it cannot leave;
- `notify-send` without "--" before the title: a title from outside could be read as an option.

Usage: check-quoting.py FILE...
"""

import re
import sys

SHELL_SCRIPT = re.compile(r'"(?:ba)?sh",\s*"-c",\s*$')
LUA = re.compile(r"\bhl\.")
# A slash after one of these starts a regular expression rather than a division.
REGEX_BEFORE = re.compile(r"(?:^|[(,=:\[!&|?{};]|\breturn)\s*$")


def regex_end(text, i):
    """The offset after a regular expression literal that starts at i, flags included."""
    j, in_class = i + 1, False
    while j < len(text) and text[j] != "\n":
        c = text[j]
        if c == "\\":
            j += 2
            continue
        if c == "[":
            in_class = True
        elif c == "]":
            in_class = False
        elif c == "/" and not in_class:
            j += 1
            break
        j += 1
    while j < len(text) and text[j].isalpha():
        j += 1
    return j


def template_literals(text):
    """Yields (start, end, holes) for each template literal: its offsets, and the offset of each `${` that
    opens a value in it. Strings, comments and literals inside a value are skipped over."""
    i, n = 0, len(text)
    stack = []  # open template literals: [start, holes, brace depth inside the current value]
    while i < n:
        c = text[i]
        if stack and stack[-1][2] == 0:
            # Inside a literal's text.
            if c == "\\":
                i += 2
                continue
            if c == "`":
                start, holes, _ = stack.pop()
                yield start, i + 1, holes
                i += 1
                continue
            if text.startswith("${", i):
                stack[-1][1].append(i)
                stack[-1][2] = 1
                i += 2
                continue
            i += 1
            continue
        # Code, at the top level or inside a value.
        if text.startswith("//", i):
            i = text.find("\n", i)
            i = n if i < 0 else i
            continue
        if text.startswith("/*", i):
            i = text.find("*/", i + 2)
            i = n if i < 0 else i + 2
            continue
        if c == "/" and REGEX_BEFORE.search(text[max(0, i - 20) : i]):
            i = regex_end(text, i)
            continue
        if c in "'\"":
            j = i + 1
            while j < n and text[j] != c and text[j] != "\n":
                j += 2 if text[j] == "\\" else 1
            i = j + 1
            continue
        if c == "`":
            stack.append([i, [], 0])
            i += 1
            continue
        if stack:
            if c == "{":
                stack[-1][2] += 1
            elif c == "}":
                stack[-1][2] -= 1
        i += 1


def problems(text):
    """Yields (offset, message) for each value written into code."""
    for start, end, holes in template_literals(text):
        if not holes:
            continue
        literal = text[start:end]
        if SHELL_SCRIPT.search(text[max(0, start - 40) : start]):
            for hole in holes:
                yield (
                    hole,
                    'a value in a sh -c script: pass it as an argument after the script, "$1"',
                )
        elif LUA.search(literal):
            for hole in holes:
                if text[hole - 1] in "\"'":
                    yield (
                        hole,
                        "a value in a Lua string: write it with Strings.luaString",
                    )


def open_notices(text):
    """Yields (offset, message) for each notify-send without "--" up to the end of the block it stands in, as its
    title may be added to the command further down."""
    for match in re.finditer(r'"notify-send"', text):
        depth, end = 0, match.end()
        while end < len(text) and depth >= 0:
            depth += {"{": 1, "}": -1}.get(text[end], 0)
            end += 1
        if '"--"' not in text[match.end() : end]:
            yield (
                match.start(),
                'notify-send without "--" before the title, which could be read as an option',
            )


def main():
    failed = False
    for path in sys.argv[1:]:
        with open(path, encoding="utf-8") as file:
            text = file.read()
        for offset, message in [*problems(text), *open_notices(text)]:
            line = text.count("\n", 0, offset) + 1
            print(f"{path}:{line}: {message}")
            failed = True
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
