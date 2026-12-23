#!/usr/bin/env python3
"""Tests that make rpm has rpmbuild write its temporary files to TMPDIR when that is set, and to rpm's own folder
otherwise. Nothing is built: the command make would run is read, and rpm asked what its options come to.

Usage: tools/test-make-rpm.py, a part of make test.
"""

import os
import pathlib
import shlex
import subprocess
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent


def folder_used(tmpdir):
    """Finds where the rpmbuild of make rpm would put its temporary files.

    Args:
        tmpdir: The value of TMPDIR, None when it is not set.

    Returns:
        The folder's path.
    """
    env = {name: value for name, value in os.environ.items() if name != "TMPDIR"}
    if tmpdir is not None:
        env["TMPDIR"] = tmpdir
    with tempfile.TemporaryDirectory() as programs:
        # make asks only whether there is an rpmbuild, which the tests' packages do not bring.
        stub = pathlib.Path(programs) / "rpmbuild"
        stub.write_text("#!/bin/sh\nexit 1\n")
        stub.chmod(0o755)
        env["PATH"] = f"{programs}:{env['PATH']}"
        shown = subprocess.run(["make", "-n", "rpm"], cwd=REPO, env=env, capture_output=True, text=True, check=True).stdout
    command = next(line for line in shown.replace("\\\n", " ").splitlines() if line.startswith("rpmbuild "))
    words = shlex.split(command)
    defines = [word for at, name in enumerate(words) if name == "--define" for word in words[at : at + 2]]
    return subprocess.run(["rpm", *defines, "--eval", "%{_tmppath}"], capture_output=True, text=True, check=True).stdout.strip()


def main():
    """Compares the folder with and without TMPDIR and returns an exit code."""
    own = subprocess.run(["rpm", "--eval", "%{_tmppath}"], capture_output=True, text=True, check=True).stdout.strip()
    bad = 0
    for tmpdir, expected in ((None, own), ("", own), ("/some/where", "/some/where"), ("/with a/space", "/with a/space")):
        used = folder_used(tmpdir)
        if used != expected:
            print(f"make rpm with TMPDIR {tmpdir!r}: temporary files in {used}, not {expected}", file=sys.stderr)
            bad += 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
