#!/usr/bin/env python3
"""Tests that tools/nested-test.sh and tools/vm.sh refuse what would lead them to the author's files (tools/confine.sh).

Each is refused before a nested session or a machine is reached, so none is started. That the keys cannot be read in a
nested session is in tests/integration/keys.sh.
"""

import os
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OUTSIDE = "is outside the repository"


def run(*command, **variables):
    """Runs a script and returns its exit code and all it said."""
    result = subprocess.run(command, env=os.environ | variables, capture_output=True, text=True, check=False, timeout=30)
    return result.returncode, result.stdout + result.stderr


def main():
    """Tries every case and returns an exit code."""
    nested, vm = REPO / "tools/nested-test.sh", REPO / "tools/vm.sh"
    failed = 0
    (REPO / "build/test").mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        ran = folder / "ran"
        body = folder / "body.sh"
        body.write_text("true\n")
        link = folder / "link"
        link.symlink_to("/etc")
        # Its own name, as make lint may run twice at once.
        out = REPO / f"build/test/confine-link-{os.getpid()}"
        out.symlink_to(folder)
        no_link = 'R=$2; . "$1/tools/confine.sh"; need_no_link link'
        bodies = {}
        for name, line in {
            "timeout": f"TIMEOUT=PPID[$(touch {ran}; echo 0)]",
            "settings": "SETTINGS=../../../../../../etc/hostname",
        }.items():
            bodies[name] = folder / f"{name}.sh"
            bodies[name].write_text(f"# with: {line}\ntrue\n")
        cases = [
            ("a body outside", OUTSIDE, run(nested, "confine", "/etc/hostname")),
            ("a shell folder outside", OUTSIDE, run(nested, "confine", body, "/etc")),
            ("a shell folder through a link", OUTSIDE, run(nested, "confine", body, link)),
            ("SETTINGS outside", OUTSIDE, run(nested, "confine", body, SETTINGS="/etc/hostname")),
            ("SETTINGS outside, in the body", OUTSIDE, run(nested, "confine", bodies["settings"])),
            ("STATE outside", OUTSIDE, run(nested, "confine", body, STATE="/etc")),
            ("DATA outside", OUTSIDE, run(nested, "confine", body, DATA=str(link))),
            ("a command in TIMEOUT", "takes a whole number", run(nested, "confine", bodies["timeout"])),
            ("a result folder that is a link", "through a link", run(nested, out.name, body)),
            ("push from outside", OUTSIDE, run(vm, "iso", "push", "/etc/hostname")),
            ("push through a link", OUTSIDE, run(vm, "iso", "push", link)),
            ("a script outside", OUTSIDE, run(vm, "iso", "script", "tester", "/etc/hostname")),
            ("a script through a link", OUTSIDE, run(vm, "iso", "script", "root", link / "hostname")),
            ("an ISO that is none", "is not an ISO", run(vm, "iso", "install", ISO="/etc/hostname")),
            ("a file that is a link", "through a link", run("bash", "-c", no_link, "bash", REPO, folder)),
            ("a command in MEMORY", "takes a whole number", run(vm, "iso", "log", MEMORY=f"PPID[$(touch {ran}; echo 0)]")),
        ]
        need_key = '. "$1/tools/confine.sh"; need_key "$2"'
        for name, key in {
            "a command after the key": f"ssh-ed25519 AAAA|\n1e touch {ran} #",
            "a second line in the key": "ssh-ed25519 AAAA\nx",
            "no key": "",
        }.items():
            cases.append((name, "public key is none", run("bash", "-c", need_key, "bash", REPO, key)))
        out.unlink()
        status, output = run("bash", "-c", need_key, "bash", REPO, "ssh-ed25519 AAAAC3+/= hyprdora-vm")
        if status != 0:
            failed += 1
            print(f"a key was refused: {output.strip()}")
        # The screens a nested test gets: the kernel's virtual one alone, never a real one, also beside it.
        dev, drivers = folder / "dri", folder / "drm"
        dev.mkdir()
        drivers.mkdir()
        for name, driver in {"card0": "vkms", "card1": "0000:00:02.0", "renderD128": "0000:00:02.0"}.items():
            device = folder / "devices" / driver / "drm" / name
            device.mkdir(parents=True)
            (drivers / name).symlink_to(device)
        screen = 'R=$1; . "$1/tools/confine.sh"; virtual_screen "$2" "$3"'
        for present, given in {
            (): "",
            ("card0",): f"{dev}/card0\n",
            ("card1",): "",
            ("card0", "card1"): "",
            ("card0", "renderD128"): "",
        }.items():
            for name in ("card0", "card1", "renderD128"):
                (dev / name).unlink(missing_ok=True)
            for name in present:
                (dev / name).touch()
            status, output = run("bash", "-c", screen, "bash", REPO, dev, drivers)
            if output != given or (status == 0) != bool(given):
                failed += 1
                print(f"the virtual screen of {present or 'no device'}: exit status {status}, {output.strip()!r}")
        for name, said, (status, output) in cases:
            if status == 0 or said not in output:
                failed += 1
                print(f"{name}: not refused as expected, exit status {status}: {output.strip()}")
        if ran.exists():
            failed += 1
            print("a command in a number was run")
        if not body.exists():
            failed += 1
            print("files behind a link were removed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
