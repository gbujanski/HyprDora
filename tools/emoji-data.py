"""Writes the emoji picker's data: every emoji in Unicode's order and groups, with its name and keywords in the
shell's languages, from Unicode's emoji-test.txt (unicode-emoji) and CLDR's annotations (cldr-emoji-annotation).
Both packages are needed only to build HyprDora; the picker reads the small file this writes.

Each emoji is offered once; one that comes in skin tones carries its five variants, in one tone throughout for
the ones with more people, which the picker shows in the tone chosen.

    emoji-data.py [--unicode /usr/share/unicode] --languages en,pl OUTPUT
"""

import argparse
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

SKIN_TONES = {chr(cp) for cp in range(0x1F3FB, 0x1F400)}
VARIATION = "️"


def bare(char):
    """An emoji without its skin tones and variation selectors, which its variants share."""
    return "".join(c for c in char if c not in SKIN_TONES and c != VARIATION)


def read_emoji(path):
    """Fully qualified emoji with their group, as emoji-test.txt lists them, components left out, and the variants
    in one skin tone throughout: {bare emoji: {tone: variant}}."""
    groups, emoji, tones = [], [], {}
    group = None
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("# group:"):
            name = line.split(":", 1)[1].strip()
            group = None if name == "Component" else name
            if group:
                groups.append(group)
            continue
        if not group or line.startswith("#") or "; fully-qualified" not in line:
            continue
        char = "".join(chr(int(cp, 16)) for cp in line.split(";", 1)[0].split())
        used = {c for c in char if c in SKIN_TONES}
        if not used:
            emoji.append((char, len(groups) - 1))
        elif len(used) == 1:
            tones.setdefault(bare(char), {})[used.pop()] = char
    return groups, emoji, tones


def read_annotations(cldr, language):
    """{emoji: (name, keywords)} for a language, its own annotations over the derived ones."""
    names, keywords = {}, {}
    for folder in ("annotationsDerived", "annotations"):
        path = cldr / folder / f"{language}.xml"
        if not path.exists():
            continue
        # CLDR's files from Fedora's package, read when the package builds.
        for node in ET.parse(path).getroot().iter("annotation"):  # noqa: S314
            text = (node.text or "").strip()
            if not text or text == "↑↑↑":
                continue
            key = node.get("cp")
            if node.get("type") == "tts":
                names[key] = text
            else:
                keywords[key] = " | ".join(word.strip() for word in text.split("|"))
    return names, keywords


def slug(group):
    """A group's key in the shell's translations, such as smileysEmotion for Smileys & Emotion."""
    words = re.findall(r"[A-Za-z]+", group)
    return words[0].lower() + "".join(w.capitalize() for w in words[1:])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--unicode", type=Path, default=Path("/usr/share/unicode"))
    parser.add_argument("--languages", required=True)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    groups, emoji, tones = read_emoji(args.unicode / "emoji" / "emoji-test.txt")
    languages = args.languages.split(",")
    annotations = {lang: read_annotations(args.unicode / "cldr" / "common", lang) for lang in languages}

    rows = []
    for char, group in emoji:
        # CLDR leaves out the variation selector that emoji-test.txt writes.
        keys = (char, char.replace(VARIATION, ""))
        names, words = {}, {}
        for lang in languages:
            lang_names, lang_words = annotations[lang]
            name = next((lang_names[k] for k in keys if k in lang_names), None)
            if name:
                names[lang] = name
                words[lang] = next((lang_words[k] for k in keys if k in lang_words), "")
        if "en" in languages and "en" not in names:
            continue
        variants = tones.get(bare(char), {})
        row = [char, group, names, words]
        if len(variants) == len(SKIN_TONES):
            row.append([variants[tone] for tone in sorted(SKIN_TONES)])
        rows.append(row)

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps({"groups": [slug(g) for g in groups], "emoji": rows}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    toned = sum(len(row) > 4 for row in rows)
    print(f"{len(rows)} emoji in {len(groups)} groups, {toned} in skin tones", file=sys.stderr)


if __name__ == "__main__":
    main()
