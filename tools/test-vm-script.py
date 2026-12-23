"""Tests how tools/vm.sh runs a script in a machine: as whom, with which arguments and program, and its exit status.

No machine is started: stand-ins for ssh, sudo and pgrep run here what would reach it, and the scripts only print.
All of it is in a sandbox without the machines' folders, as an agent could write a command into a password there.

Usage: python3 -I tools/test-vm-script.py, a part of make test.
"""

import os
import pathlib
import subprocess
import sys
import tempfile

# Python run with -I leaves the script's own folder out.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import confine

REPO = pathlib.Path(__file__).resolve().parent.parent
STANDINS = {
    "pgrep": "exit 0",
    # What follows -- is one line for the machine's shell, as ssh joins it.
    "ssh": """while [ "$1" != -- ]; do shift; done; shift
[ "$*" != "cat /proc/sys/kernel/random/boot_id" ] || { echo another; exit; }
exec bash -c "$*" """,
    "sudo": """[ "$1 $2 $3 $4" = "-k -S -p " ] || exit 9
IFS= read -r password; echo "sudo with ${password:+a password}"; shift 4; exec "$@" """,
}
SHOW = 'printf "<%s>" "$@"; echo\n'
# Arguments a shell would take apart or run.
HARD = ["a b", "", "it's", '"$(echo no)"', "; echo no | cat && echo no", "*", "ż\n2"]
SHOWN = "".join(f"<{argument}>" for argument in HARD) + "\n"
# The script, its arguments, what it prints as the tester and its exit status.
CASES = {
    "arguments": (SHOW, HARD, SHOWN, 0),
    "no arguments": ("echo $#\n", [], "0\n", 0),
    "several commands": ("echo a | tr a b && echo c; echo d\n", [], "b\nc\nd\n", 0),
    "an exit status": ("exit 7\n", [], "", 7),
    "a command that reads its input": ("cat\necho after\n", [], "after\n", 0),
    "Python": ("#!/usr/bin/python3 -I\nimport sys\nprint(sys.argv[1:])\n", ["a b", ""], "['a b', '']\n", 0),
}


def main():
    """Runs each script as both users and returns an exit code."""
    failed = 0
    with tempfile.TemporaryDirectory() as folder:
        programs, kept = pathlib.Path(folder) / "programs", pathlib.Path(folder) / "kept"
        programs.mkdir()
        kept.mkdir()
        for name, body in STANDINS.items():
            (programs / name).write_text(f"#!/bin/bash\n{body}\n")
            (programs / name).chmod(0o755)
        # With MEMORY given, vm.sh does not count it with awk, which the tests' packages do not bring.
        given = {"PATH": f"{programs}:{os.environ['PATH']}", "TMPDIR": str(kept), "MEMORY": "4096"}
        # The sandbox hides the folder only where there is one, and vm.sh cannot make it there.
        (REPO / "build/vm").mkdir(parents=True, exist_ok=True)
        sandbox = confine.confined(
            *confine.readable(REPO), "--bind", folder, folder,
            *(word for name, value in given.items() for word in ("--setenv", name, value)),
        )  # fmt: skip
        env = os.environ | given
        file = pathlib.Path(folder) / "a script"
        for name, (text, arguments, printed, status) in CASES.items():
            file.write_text(text)
            for user, before in (("tester", ""), ("root", "sudo with a password\n")):
                command = [*sandbox, REPO / "tools/vm.sh", "iso", "script", user, file, *arguments]
                result = subprocess.run(command, env=env, capture_output=True, text=True, check=False, timeout=30)
                if (result.stdout, result.stderr, result.returncode) != (before + printed, "", status):
                    failed += 1
                    print(f"{name}, as {user}: exit status {result.returncode}, {result.stdout!r} {result.stderr!r}")
                if left := list(kept.iterdir()):
                    failed += 1
                    print(f"{name}, as {user}: left {left}")
                    for path in left:
                        path.unlink()
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
