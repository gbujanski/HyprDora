#!/usr/bin/env python3
"""Reads the documentation in parts: what there is, what a file holds, one section or one item of it, or
what is known on a topic.

Usage: doc.py                 every page, its size and what it says it is for
       doc.py PAGE            the page's headings, with their sizes, and the items of a task list
       doc.py PAGE TEXT...    the section whose heading has the text, or else the list items and paragraphs
                              that have it; several sections that match are listed, not printed
       doc.py -s WORD...      a topic, by all of the words in any order and any case, or by how they start: where
                              docs/ and the changelog have it, what the roadmap once had, and the commits whose
                              messages have it, with the lines and hashes to read on from
PAGE is a path, or the name alone: development, 0010, qml (a rule), nested-test (a skill), AGENTS. Where two have
one name, the page in docs/ is meant, and the other is skills/roadmap or rules/security. Sizes are in characters,
a section's with those under it. Exit status 1 when nothing matches.
"""

import re
import signal
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PLACES = ("docs/*.md", "docs/decisions/*.md", ".claude/rules/*.md", ".claude/agents/*.md", ".agents/skills/*/*.md", "*.md")
HEADING = re.compile(r"(#+)\s+(.*)")
FENCE = re.compile(r"\s*(```|~~~)")
ITEM = re.compile(r"\s*(?:[-*]|\d+\.)\s")
# Where a topic is looked for, those that say what was decided or is known first.
TOPICS = (
    "docs/decisions/*.md",
    "docs/known-issues.md",
    "docs/workarounds.md",
    "docs/roadmap.md",
    "docs/*.md",
    "CHANGELOG.md",
)
ROADMAP = "docs/roadmap.md"
# The most hits printed of each kind.
MOST = 10


def name(path):
    """What a page is called: its file's name, or a skill's folder."""
    return path.parent.name if path.name == "SKILL.md" else path.stem


def pages():
    return [path for place in PLACES for path in sorted(REPO.glob(place))]


def find(word):
    """The pages a word names: a path, a whole name, the first in the order of PLACES, or else the start of one."""
    for path in (Path(word), REPO / word):
        if path.is_file():
            return [path.resolve()]
    word = word.removesuffix(".md").lower()
    for path in pages():
        whole = path.parent if path.name == "SKILL.md" else path.with_suffix("")
        if f"/{whole.relative_to(REPO)}".lower().endswith(f"/{word}"):
            return [path]
    return [p for p in pages() if name(p).lower().startswith(word)]


def body(path):
    """A page's lines, with those of its front matter emptied, so the line numbers stay."""
    lines = path.read_text(encoding="utf-8").split("\n")
    if lines[0] == "---" and "---" in lines[1:]:
        end = lines.index("---", 1)
        lines[: end + 1] = [""] * (end + 1)
    return lines


def outside_code(lines):
    """The numbers and texts of the lines that are not in a code block."""
    code = False
    for i, line in enumerate(lines):
        if FENCE.match(line):
            code = not code
        elif not code:
            yield i, line


def sections(lines):
    """The page's headings.

    Returns:
        A list of (level, title, first line, line after the last), each with the sections under it.
    """
    found = [(len(m[1]), m[2], i) for i, line in outside_code(lines) if (m := HEADING.match(line))]
    return [
        (level, title, start, next((s for lv, _, s in found[n + 1 :] if lv <= level), len(lines)))
        for n, (level, title, start) in enumerate(found)
    ]


def indent(line):
    return len(line) - len(line.lstrip())


def blocks(lines):
    """The page's paragraphs and list items, each the number of its first line and its text; an item keeps the
    ones indented under it."""
    block, first = [], 0
    for i, line in enumerate([*lines, ""]):
        deeper = block and ITEM.match(block[0]) and indent(line) > indent(block[0])
        if block and (not line.strip() or (ITEM.match(line) and not deeper) or HEADING.match(line)):
            yield first, "\n".join(block)
            block = []
        if line.strip():
            first = first if block else i
            block.append(line)


def short(text, width=110):
    """The start of a text, on one line."""
    text = " ".join(text.split())
    return text if len(text) <= width else text[: width - 1] + "…"


def purpose(path):
    """What a page says it is for: a skill's or an agent's description, a decision's title, or the
    page's first paragraph."""
    if path.parent.name == "decisions":
        return body(path)[0].lstrip("# ")
    text = path.read_text(encoding="utf-8")
    if text.startswith("---") and (m := re.search(r"^description: (.*)$", text.split("\n---", 1)[0], re.MULTILINE)):
        return m[1]
    return next((b for _, b in blocks(body(path)) if not HEADING.match(b)), "")


def outline(path):
    """Prints a page's headings and the items of its task lists."""
    lines = body(path)
    ends = {start: (level, title, end) for level, title, start, end in sections(lines)}
    for i, line in outside_code(lines):
        if i in ends:
            level, title, end = ends[i]
            print(f"{i + 1:5} {len('\n'.join(lines[i:end])):6}  {'  ' * (level - 1)}{title}")
        elif line.startswith("- [ ] "):
            _, item = next(blocks(lines[i:]))
            print(f"{i + 1:5} {len(item):6}      - {short(line[6:], 90)}")


def show(path, text):
    """Prints the part of a page that has a text.

    Returns:
        Whether there is one.
    """
    lines, text = body(path), text.lower()
    found = [s for s in sections(lines) if text in s[1].lower()]
    found = [s for s in found if s[1].lower() == text] or found
    if len(found) == 1:
        print("\n".join(lines[found[0][2] : found[0][3]]).strip())
    elif found:
        for _, title, start, end in found:
            print(f"{start + 1:5} {len('\n'.join(lines[start:end])):6}  {title}")
    else:
        matching = [b for _, b in blocks(lines) if text in b.lower()]
        print("\n\n".join(matching) or f"doc.py: nothing in {path.name} has '{text}'")
        return bool(matching)
    return True


def has(text, words):
    """Whether a text has every one of the words, which are patterns."""
    return all(word.search(text) for word in words)


def excerpt(text, words, width=120):
    """The part of a text around the first of the words in it, on one line."""
    text = " ".join(text.split())
    at = min((m.start() for word in words if (m := word.search(text))), default=0)
    start = text.rfind(" ", 0, max(0, min(at - width // 3, len(text) - width))) + 1
    return ("…" if start else "") + short(text[start:], width)


def in_pages(words):
    """Where the pages have the words, the headings above a text counting as part of it.

    Returns:
        A line for each list item that has them, and one for each section with a heading or paragraphs that do.
    """
    hits = []
    for path in dict.fromkeys(p for place in TOPICS for p in sorted(REPO.glob(place))):
        lines, shown = body(path), set()
        parts = sections(lines)
        for i, text in blocks(lines):
            above = [(start, title) for _, title, start, end in parts if start <= i < end]
            section, title = above[-1] if above else (0, "")
            item = ITEM.match(text)
            if (
                text.startswith("<!--")
                or (section in shown and not item)
                or not any(word.search(text) for word in words)
                or not has(" ".join([*(t for _, t in above), text]), words)
            ):
                continue
            if not item:
                shown.add(section)
            found = "" if HEADING.match(text) else f": {excerpt(text, words)}"
            hits.append(f"{path.relative_to(REPO)}:{i + 1}  {short(title, 70)}{found}")
    return hits


def git_log(*args):
    """The commits, newest first, each as its hash, its date and the rest of what git prints for it."""
    command = ["git", "-C", REPO, "log", "--no-color", "--no-ext-diff", "--date=short", *args]
    out = subprocess.run(command, check=True, capture_output=True, text=True, encoding="utf-8").stdout
    return [commit.split("\t", 2) for commit in out.split("\0")[1:]]


def once_planned(words):
    """What the roadmap had and has no more. A text is left out only where the commit that took it out put in
    one that starts the same and has the words too: its new wording, or the same text elsewhere.

    Returns:
        A line for each, with the commit that took an open item out, as that one finished or dropped it, or
        else the one that wrote the text, such as a ticked item's.
    """

    def start(text):
        return re.sub(r"^\s*- (\[.\] )?", "", text)[:28].lower()

    present = set((REPO / ROADMAP).read_text(encoding="utf-8").split("\n"))
    gone = {}
    for commit, date, diff in git_log("-p", "-U0", "--format=%x00%h%x09%ad%x09", "--", ROADMAP):
        # What comes before the first @@ names the file.
        changes = [line for line in diff.partition("\n@@")[2].split("\n")[1:] if has(line, words)]
        added = [line[1:] for line in changes if line.startswith("+")]
        removed = [line[1:] for line in changes if line.startswith("-")]
        for text in added:
            if text in gone and not text.startswith("- [ ] "):
                gone[text] = (commit, date)
        moved = [text for text in removed if text in added]
        new = [start(text) for text in added if text not in moved]
        for text in removed:
            if text in moved or text in present:
                continue
            if start(text) in new:
                # One new wording stands for one old text.
                new.remove(start(text))
            else:
                gone.setdefault(text, (commit, date))
    newest = sorted(gone.items(), key=lambda item: item[1][1], reverse=True)
    return [f"{commit} {date}  {excerpt(text, words)}" for text, (commit, date) in newest]


def in_commits(words):
    """A line for each commit whose message has the words, those with them in the first line before the others."""
    first, others = [], []
    for commit, date, message in git_log("--format=%x00%h%x09%ad%x09%B"):
        message = re.sub(r"(?m)^Co-Authored-By: .*$", "", message)
        subject, _, rest = message.partition("\n")
        if has(subject, words):
            first.append(f"{commit} {date}  {subject}")
        elif has(message, words):
            others.append(f"{commit} {date}  {subject}: {excerpt(rest, words)}")
    return first + others


def search(topic):
    """Prints where a topic comes up.

    Returns:
        Whether it does anywhere.
    """
    words = [re.compile(rf"(?<![^\W_]){re.escape(word)}", re.IGNORECASE) for word in topic.split()]
    kinds = {
        "Pages": in_pages(words),
        "Once in the roadmap": once_planned(words),
        "Commit messages": in_commits(words),
    }
    for kind, hits in kinds.items():
        if hits:
            print(f"{kind}:", *hits[:MOST], sep="\n  ")
        if len(hits) > MOST:
            print(f"  and {len(hits) - MOST} more; another word narrows it down")
    if not any(kinds.values()):
        print(f"doc.py: nothing on '{topic}'")
    return any(kinds.values())


def main(args):
    """Runs the command line and returns the exit status."""
    if args and args[0] in {"-h", "--help"}:
        print(__doc__.strip())
        return 0
    if not args:
        for path in pages():
            print(f"{path.stat().st_size:6}  {path.relative_to(REPO)}  {short(purpose(path))}")
        return 0
    if args[0] == "-s":
        topic = " ".join(args[1:])
        if not topic.strip():
            print("doc.py: -s needs a word to search for")
            return 1
        return 0 if search(topic) else 1
    found = find(args[0])
    if len(found) != 1:
        print(f"doc.py: {'several pages are' if found else 'no page is'} called {args[0]}", *found, sep="\n")
        return 1
    if len(args) == 1:
        outline(found[0])
        return 0
    return 0 if show(found[0], " ".join(args[1:])) else 1


if __name__ == "__main__":
    # Ends quietly when what reads the output, such as head, has enough.
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    sys.exit(main(sys.argv[1:]))
