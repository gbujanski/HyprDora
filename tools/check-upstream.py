"""Says which program HyprDora waits for or works around has a version not yet checked.

A workaround in docs/workarounds.md, a known issue of another program in docs/known-issues.md and an item
under "Waiting for others" in docs/roadmap.md carry a `<!-- watch: PACKAGE VERSION -->` comment: the package whose fault or missing support it is about, and the
version-release last checked. This compares each with the newest version in the repositories' cache, without
going online, so that a fix or a new feature there is tried rather than waited for. Once checked, the comment
takes the new version, whatever the result.

Run before a release. Prints nothing when nothing changed. Usage: check-upstream.py [FILE...], those three
files by default.
"""

import re
import shutil
import subprocess
import sys

WATCH = re.compile(r"<!-- watch: (\S+) (\S+) -->")
HEADING = re.compile(r"^## (.+?)\s*$")
FILES = ["docs/workarounds.md", "docs/known-issues.md", "docs/roadmap.md"]


def watched(paths: list[str]) -> list[tuple[str, str, str, str]]:
    """Reads the watch comments.

    Args:
        paths: the files to read.

    Returns:
        (file, what it is about, package, version) for each comment.
    """
    found = []
    for path in paths:
        try:
            with open(path, encoding="utf-8") as f:
                lines = f.readlines()
        except OSError:
            continue
        heading = ""
        for line in lines:
            match = HEADING.match(line)
            if match:
                heading = match.group(1)
            for package, version in WATCH.findall(line):
                # A list item is named by its start, a workaround by its heading.
                item = re.split(r":\s", line.strip().removeprefix("- [ ] ").removeprefix("- ").replace("**", ""), maxsplit=1)[0] if line.lstrip().startswith("-") else heading
                found.append((path, item[:90], package, version))
    return found


def newest(packages: set[str]) -> dict[str, str] | None:
    """The newest version-release of each package in the repositories' cache.

    Args:
        packages: package names.

    Returns:
        version-release by name, a package the cache does not have left out; None when dnf5 cannot answer.
    """
    if not shutil.which("dnf5"):
        print("dnf5 is missing, so no version could be checked", file=sys.stderr)
        return None
    result = subprocess.run(
        ["dnf5", "repoquery", "-C", "-q", "--latest-limit=1", "--qf", "%{name} %{version}-%{release}\\n", *sorted(packages)],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        print(f"dnf5 repoquery failed: {result.stderr.strip()}", file=sys.stderr)
        return None
    versions = {}
    for line in result.stdout.splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[0] in packages:
            versions[parts[0]] = parts[1]
    return versions


def main() -> int:
    """Prints what changed.

    Returns:
        0 when every version could be compared, a change being news rather than an error; 1 when dnf5 or its
        cache could not answer, which would otherwise look like nothing having changed.
    """
    found = watched(sys.argv[1:] or FILES)
    packages = {package for _, _, package, _ in found}
    versions = newest(packages)
    if versions is None:
        return 1
    if packages and not versions:
        print("The repositories' cache has none of the packages: refresh it with dnf5 makecache", file=sys.stderr)
        return 1
    changed = [(path, item, package, version) for path, item, package, version in found if versions.get(package, version) != version]
    if changed:
        print("Programs HyprDora waits for or works around have versions not yet checked:")
        for path, item, package, version in changed:
            print(f"- {package} {version} -> {versions[package]}: {item} ({path})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
