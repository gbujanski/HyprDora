"""Tests how tools/vm.sh runs a script in a machine: as whom, with which arguments and program, and its exit status;
and which password a restart gives to sudo and which it types at start.

No machine is started: stand-ins for ssh, sudo and pgrep run here what would reach it, and the scripts only print.
All of it is in a sandbox, where a restart reaches no computer should a stand-in fail, without the machines' folders,
whose passwords would be read.

Usage: python3 -I tools/test-vm-script.py, a part of make test.
"""

import os
import pathlib
import shutil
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
# Slips that are refused rather than pass for a success: the variables and the arguments, and what is said.
SLIPS = {
    "a unit after the memory": (["MEMORY=4G"], ["install"], "take a number alone"),
    "a file that is not there": ([], ["push", "/missing.rpm"], "does not exist"),
}
# The passwords kept for a machine, then the one sudo gets and the one typed at start.
PASSWORDS = {
    "one password": ({"password": "both"}, "both", "both"),
    "another at start": ({"password": "account", "start-password": "start"}, "account", "start"),
}


def put_standins(folder, standins):
    """Writes the stand-ins, bash scripts by the names of the programs, into a new folder."""
    folder.mkdir()
    for name, body in standins.items():
        (folder / name).write_text(f"#!/bin/bash\n{body}\n")
        (folder / name).chmod(0o755)


def environment(programs, temporary):
    """The variables for vm.sh, and the options that set them in the sandbox."""
    # With MEMORY given, vm.sh does not count it with awk, which the tests' packages do not bring.
    given = {"PATH": f"{programs}:{os.environ['PATH']}", "TMPDIR": str(temporary), "MEMORY": "4096"}
    return os.environ | given, [word for name, value in given.items() for word in ("--setenv", name, value)]


def restarted(kept):
    """Restarts a machine that asks for the TPM's PIN, with the passwords kept for it.

    Returns:
        The exit status, the password sudo got and what was typed on the serial console.
    """
    with tempfile.TemporaryDirectory() as name:
        folder = pathlib.Path(name)
        # A repository of its own, as the machine's folder is in it.
        repo, machine = folder / "repo", folder / "repo/build/vm/iso"
        machine.mkdir(parents=True)
        (repo / "tools").mkdir()
        for script in ("vm.sh", "confine.sh"):
            shutil.copy(REPO / "tools" / script, repo / "tools")
        for file, password in kept.items():
            (machine / file).write_text(f"{password}\n")
        (machine / "run.log").touch()
        boot, given, typed = folder / "boot", folder / "given", folder / "typed"
        boot.write_text("before\n")
        put_standins(folder / "programs", {
            "pgrep": STANDINS["pgrep"],
            "ssh": STANDINS["ssh"].replace("echo another", f"cat '{boot}'"),
            "sudo": f"""IFS= read -r password; echo "$password" >'{given}'; shift 4; exec "$@" """,
            "systemctl": f"echo 'Please enter LUKS2 token PIN' >>'{machine}/run.log'; echo after >'{boot}'",
            # What types on the serial console, called with -I - SOCKET TEXT.
            "python3": f"""echo "$4" >>'{typed}'""",
            # It leaves out the starts before this one, of which there are none.
            "awk": "exec cat",
        })  # fmt: skip
        env, options = environment(folder / "programs", folder)
        command = [*confine.confined("--bind", folder, folder, *options), repo / "tools/vm.sh", "iso", "reboot"]
        result = subprocess.run(
            command, env=env, stdin=subprocess.DEVNULL, capture_output=True, check=False, timeout=30
        )
        return result.returncode, *(file.read_text().strip() if file.exists() else None for file in (given, typed))


def main():
    """Runs each script as both users, then the restarts, and returns an exit code."""
    failed = 0
    with tempfile.TemporaryDirectory() as folder:
        programs, kept = pathlib.Path(folder) / "programs", pathlib.Path(folder) / "kept"
        kept.mkdir()
        put_standins(programs, STANDINS)
        env, options = environment(programs, kept)
        # An empty folder in place of the machines', which has to be there for that.
        machines = REPO / "build/vm"
        machines.mkdir(parents=True, exist_ok=True)
        given = ("--ro-bind", REPO, REPO, "--tmpfs", machines, "--bind", folder, folder, *options)
        sandbox = confine.confined(*given)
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
        for name, (variables, arguments, said) in SLIPS.items():
            command = [*sandbox, "env", *variables, REPO / "tools/vm.sh", "iso", *arguments]
            result = subprocess.run(command, env=env, capture_output=True, text=True, check=False, timeout=30)
            if result.returncode == 0 or said not in result.stderr:
                failed += 1
                print(f"{name}: exit status {result.returncode}, {result.stderr!r}")
    for name, (passwords, account, start) in PASSWORDS.items():
        if (got := restarted(passwords)) != (0, account, start):
            failed += 1
            print(f"a restart with {name}: exit status, sudo's password and the typed one are {got}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
