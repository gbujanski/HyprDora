"""Reports where the Makefile's targets and their documentation part ways, which make lint treats as an error:

- a target that is neither in make help nor a part another target runs, such as lint-qml for lint;
- a target in make help that docs/development.md and AGENTS.md leave out;
- a `make <target>` in the documentation for people or for agents that the Makefile does not have.

Usage: check-make-docs.py MAKEFILE DOCUMENTED... -- MENTIONING...
The DOCUMENTED files must name every target in make help; the MENTIONING ones may only name real targets.
"""

import re
import sys

RULE = re.compile(r"^([a-z][\w-]*)\s*:(?!=)([^=]*)$")
HELP = re.compile(r'^\t@echo "make ([a-z][\w-]*)')
MENTION = re.compile(r"`make ([a-z][\w-]*)")
DEFAULT_GOAL = re.compile(r"^\.DEFAULT_GOAL\s*:=\s*(\S+)")


def read_makefile(path):
    """The targets, each with the targets it runs first, the targets in make help and the default goal."""
    targets, helped, default = {}, set(), None
    with open(path, encoding="utf-8") as f:
        for line in f:
            if m := RULE.match(line):
                targets[m.group(1)] = m.group(2).replace("|", " ").split()
            elif m := HELP.match(line):
                helped.add(m.group(1))
            elif m := DEFAULT_GOAL.match(line):
                default = m.group(1)
    return targets, helped, default


def mentions(path):
    with open(path, encoding="utf-8") as f:
        for number, line in enumerate(f, 1):
            for m in MENTION.finditer(line):
                yield number, m.group(1)


def main(args):
    if "--" not in args or len(args) < 3:
        sys.exit(__doc__)
    split = args.index("--")
    makefile, documented, mentioning = args[0], args[1:split], args[split + 1 :]
    targets, helped, default = read_makefile(makefile)
    parts = {p for prerequisites in targets.values() for p in prerequisites}
    errors = []

    for target in sorted(targets):
        if target not in helped and target not in parts and target != default:
            errors.append(f"{makefile}: {target} is neither in make help nor a part of another target")
    for target in sorted(helped - targets.keys()):
        errors.append(f"{makefile}: make help names {target}, which is not a target")

    named = {t for path in documented for _, t in mentions(path)}
    for target in sorted(helped - named):
        errors.append(f"{makefile}: {target} is in make help but not in {' or '.join(documented)}")

    for path in dict.fromkeys(documented + mentioning):
        for number, target in mentions(path):
            if target not in targets:
                errors.append(f"{path}:{number}: make {target} is not a target")

    for error in errors:
        print(error)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
