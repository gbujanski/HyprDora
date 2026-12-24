#!/usr/bin/env python3
"""Tests which screen a nested test gets (tools/confine.sh): the kernel's virtual one alone, never a real one, also
beside it. That the home folder is hidden is in tests/integration/keys.sh.
"""

import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SCRIPT = 'R=$1; . "$1/tools/confine.sh"; virtual_screen "$2" "$3"'
DRIVERS = {"card0": "vkms", "card1": "0000:00:02.0", "renderD128": "0000:00:02.0"}
# The devices there are, and the one that is given.
CASES = {
    (): None,
    ("card0",): "card0",
    ("card1",): None,
    ("card0", "card1"): None,
    ("card0", "renderD128"): None,
}


def main():
    """Tries every case and returns an exit code."""
    failed = 0
    for present, given in CASES.items():
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            devices, drivers = folder / "dri", folder / "drm"
            devices.mkdir()
            drivers.mkdir()
            for device, driver in DRIVERS.items():
                target = folder / "devices" / driver / "drm" / device
                target.mkdir(parents=True)
                (drivers / device).symlink_to(target)
            for device in present:
                (devices / device).touch()
            command = ["bash", "-c", SCRIPT, "bash", REPO, devices, drivers]
            result = subprocess.run(command, capture_output=True, text=True, check=False, timeout=30)
            expected = f"{devices / given}\n" if given else ""
        if result.stdout != expected or (result.returncode == 0) != bool(given):
            failed += 1
            print(f"the virtual screen of {present or 'no device'}: exit status {result.returncode}, {result.stdout!r}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
