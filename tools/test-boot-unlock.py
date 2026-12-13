#!/usr/bin/python3 -I
"""Breaks every step of one password at start in the encrypted test machine and checks the disk still opens.

Usage: tools/test-boot-unlock.py, with the enc machine of tools/vm.sh installed and off; about half an hour.

The repository's configs/boot-unlock/boot-unlock.py runs there with stand-ins for the programs it starts,
which fail at a chosen call: before doing their work, after it, with the next call failing too, or with
every later one. After each run the disk must open as before, or in the new way alone when the answer was
"done", and the files must be as they were. Then the same with a really full /boot, and a real restart.
It prints a line for each command and whatever was wrong, and exits with 1 if anything was. The machine is
copied before and put back after.
"""

import json
import os
import pathlib
import pwd
import re
import shlex
import shutil
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
MACHINE = REPO / "build/vm/enc"
COPY = "test-boot-unlock"

# In the machine.
WORK = pathlib.Path("/root/test-boot-unlock")
HELPER = "/var/tmp/boot-unlock.py"  # noqa: S108
STANDINS, COUNT, HEADER = WORK / "bin", WORK / "count", WORK / "header"
CALLS, PARTIAL = WORK / "calls", WORK / "partial"
FILLER = pathlib.Path("/boot/test-boot-unlock-filler")
PATH = "/usr/bin:/usr/sbin"
USER = "tester"
CRYPTTAB = "/etc/crypttab"
FILES = (
    CRYPTTAB,
    "/etc/pam.d/sddm-autologin",
    "/etc/pam.d/sddm-greeter",
    "/etc/sddm.conf.d/zz-hyprdora-boot-unlock.conf",
    "/etc/systemd/system/sddm.service.d/hyprdora-boot-unlock.conf",
)
PROGRAMS = (
    "cryptsetup",
    "systemd-cryptenroll",
    "dracut",
    "systemctl",
    "findmnt",
    "tpm2_getcap",
)
OFF = ["password"]
ON = ["systemd-recovery", "systemd-tpm2"]
# How a program fails at call AT; dracut only pretends to work, as it takes a minute.
MODES = ("before", "after", "after2", "dead")
# The same for removing several key slots at once: the first goes and the rest fail, once or every time.
PARTIAL_MODES = ("partial", "partialall")
STANDIN = """#!/bin/bash
n=$(( $(cat {count}) + 1 )); echo $n >{count}; echo "{name} $*" >>{calls}
real() {{ [ {name} = dracut ] || {real} "$@"; }}
case "$MODE" in
before) [ $n != "$AT" ] || exit 1 ;;
after) [ $n != "$AT" ] || {{ real "$@"; exit 1; }} ;;
after2) [ $n != "$AT" ] || {{ real "$@"; exit 1; }}; [ $n != $((AT + 1)) ] || exit 1 ;;
dead) [ $n -lt "$AT" ] || exit 1 ;;
partial*)
    if [[ "$1" = --wipe-slot=*,* ]] && {{ [ "$MODE" = partialall ] || [ ! -e {partial} ]; }}; then
        touch {partial}; real "${{1%%,*}}" "$2"; exit 1
    fi
    [ "$MODE" != partialall ] || [[ "$1" != --wipe-slot=* ]] || exit 1 ;;
esac
real "$@"
"""


def run(*command, **options):
    """Runs a program in the machine and returns its CompletedProcess, the output as text."""
    return subprocess.run(
        command, capture_output=True, text=True, check=False, **options
    )


def must(*command, **options):
    """As run, for a step of the test itself, which ends the test when it fails."""
    result = run(*command, **options)
    if result.returncode != 0:
        sys.exit(f"{command[0]}: {result.stderr.strip()}")
    return result.stdout


class Test:
    """The test in the machine, its disk and what was found wrong."""

    def __init__(self, password, disk):
        self.password, self.disk = password, disk
        self.wrong = 0
        uuid = re.search(r"UUID=(\S+)", pathlib.Path(CRYPTTAB).read_text())
        self.device = f"/dev/disk/by-uuid/{uuid.group(1)}"

    def helper(self, command, request, mode=None, at=0):
        """Runs boot-unlock, with the stand-ins when a mode is given.

        Returns:
            (dict, str, bool): its last answer, the recovery key it showed or None, and whether it said that
            an old way in is left.
        """
        COUNT.write_text("0")
        CALLS.write_text("")
        PARTIAL.unlink(missing_ok=True)
        env = {
            **os.environ,
            "PATH": f"{STANDINS}:{PATH}" if mode else PATH,
            "MODE": mode or "",
            "AT": str(at),
            "PKEXEC_UID": str(pwd.getpwnam(USER).pw_uid),
        }
        result = run(
            "/usr/bin/python3",
            "-I",
            HELPER,
            command,
            input=json.dumps(request) + "\n",
            env=env,
        )
        answers = [json.loads(line) for line in result.stdout.splitlines()]
        if not answers or "result" not in answers[-1]:
            answers.append({"result": "crashed", "message": result.stderr[-300:]})
        keys = [a["recoveryKey"] for a in answers if "recoveryKey" in a]
        left = any("leftover" in a for a in answers)
        return answers[-1], keys[0] if keys else None, left

    def slots(self):
        """Returns each key slot's number with its kind."""
        header = json.loads(
            must("cryptsetup", "luksDump", "--dump-json-metadata", self.device)
        )
        kinds = {
            slot: token["type"]
            for token in header["tokens"].values()
            for slot in token["keyslots"]
        }
        return {slot: kinds.get(slot, "password") for slot in header["keyslots"]}

    def kinds(self):
        """Returns the kinds of the key slots, in order."""
        return sorted(self.slots().values())

    def opens(self, key):
        """Tells whether a passphrase or recovery key opens the disk."""
        command = [
            "cryptsetup",
            "open",
            "--test-passphrase",
            "--tries",
            "1",
            "--key-file",
            "-",
        ]
        return run(*command, self.device, input=key).returncode == 0

    def pin(self, pin):
        """Tells whether the TPM opens the disk for a PIN; a wrong one counts towards its lockout."""
        command = (
            "cryptsetup open --test-passphrase --token-only --token-type systemd-tpm2"
        )
        command = [*command.split(), "--tries", "1", self.device]
        return run(*command, input=pin).returncode == 0

    def is_on(self):
        """Tells whether the files are those of one password at start, rather than partly or not at all."""
        on = [
            "tpm2-device" in pathlib.Path(FILES[0]).read_text(),
            "pam_systemd_loadkey" in pathlib.Path(FILES[1]).read_text(),
            "hyprdora boot-unlock" in pathlib.Path(FILES[2]).read_text(),
            os.path.exists(FILES[3]),
            os.path.exists(FILES[4]),
        ]
        return on[0] if len(set(on)) == 1 else None

    def files(self):
        """Returns the contents and mode of each file it changes, None for one not there."""
        return {
            path: (path.read_text(), path.stat().st_mode & 0o7777)
            if path.exists()
            else None
            for path in map(pathlib.Path, FILES)
        }

    def save(self):
        """Keeps the disk's header, and returns the files, for restore."""
        HEADER.unlink(missing_ok=True)
        must(
            "cryptsetup",
            "luksHeaderBackup",
            self.device,
            "--header-backup-file",
            str(HEADER),
        )
        return self.files()

    def restore(self, files):
        """Puts the disk's header and the files back."""
        command = ["cryptsetup", "-q", "luksHeaderRestore", self.device]
        must(*command, "--header-backup-file", str(HEADER))
        for path, was in files.items():
            if was is None:
                path.unlink(missing_ok=True)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(was[0])
                path.chmod(was[1])
                must("restorecon", str(path))
        must("systemctl", "daemon-reload")

    def check(self, good, what):
        """Counts and prints a result that is not good."""
        if not good:
            self.wrong += 1
            print(f"  BAD {what}", flush=True)

    def set_password(self, password):
        """Changes the account's password, as passwd does, without the TPM."""
        must("chpasswd", input=f"{USER}:{password}\n")

    def sweep(self, title, command, request, old, new, exact=True, several=False):
        """Runs a command with each of its calls failing in each mode, the disk put back after each.

        Args:
            title: printed for it.
            command, request: the helper's.
            old: functions true while the earlier ways into the disk work, checked after a failure.
            new: a function of the recovery key shown, true when the change is done and nothing is left.
            exact: whether a failure also leaves the key slots as they were, as all do that bind no TPM anew.
            several: whether it removes several key slots at once, which can stop halfway.
        """
        before = self.wrong
        runs = 0
        files, slots = self.save(), self.slots()
        for mode in PARTIAL_MODES if several else ():
            result, key, left = self.helper(command, request, mode)
            good = result["result"] == "done" and (key is None or self.opens(key))
            good = good and (left if mode == "partialall" else not left and new(key))
            self.check(good, f"{mode}: {result}, left {left}, slots {self.slots()}")
            self.restore(files)
            runs += 1
        for mode in MODES:
            at = 0
            hit = True
            while hit:
                at += 1
                result, key, left = self.helper(command, request, mode, at)
                calls = CALLS.read_text().splitlines()
                hit = len(calls) >= at
                still = all(works() for works in old)
                if result["result"] == "done":
                    good = new(key) or (
                        mode in ("after2", "dead")
                        and left
                        and still
                        and (key is None or self.opens(key))
                    )
                elif mode in ("after2", "dead"):
                    # Undoing it fails too: what opened the disk must do so still. The answer may be "wrong",
                    # as a check that cannot run looks like a secret that is not right.
                    good = result["result"] != "crashed" and still
                else:
                    good = still and self.files() == files
                    good = good and (not exact or self.slots() == slots)
                    good = good and result["result"] != "crashed"
                call = calls[at - 1][:90] if hit else "nothing failed"
                self.check(
                    good and (hit or result["result"] == "done"),
                    f"{mode} {at} ({call}): {result}, left {left}, earlier ways {still}, "
                    f"files as before {self.files() == files}, slots {self.slots()}",
                )
                self.restore(files)
                runs += 1
        print(f"{title}: {runs} runs, {self.wrong - before} bad", flush=True)

    def full_boot(self, title, command, request, old):
        """Runs a command with no room left in /boot, where the start images cannot be written: it must fail,
        with everything as it was, the images included."""
        before = self.wrong
        files, slots = self.files(), self.slots()
        run("dd", "if=/dev/zero", f"of={FILLER}", "bs=1M")
        run(
            "dd",
            "if=/dev/zero",
            f"of={FILLER}",
            "bs=4k",
            "oflag=append",
            "conv=notrunc",
        )
        result, _, _ = self.helper(command, request)
        FILLER.unlink()
        self.check(result["result"] == "failed", f"answer {result}")
        self.check(self.files() == files, "files not as before")
        self.check(self.slots() == slots, f"slots {slots}, now {self.slots()}")
        self.check(all(works() for works in old), "an earlier way in is gone")
        self.check(self.images_match(), "a start image has another crypttab")
        print(f"{title}, full /boot: {self.wrong - before} bad", flush=True)

    def images_match(self):
        """Tells whether every kernel's start image asks the TPM just when crypttab does."""
        on = "tpm2-device" in pathlib.Path(CRYPTTAB).read_text()
        images = [
            image
            for image in pathlib.Path("/boot").glob("initramfs-*.img")
            if "rescue" not in image.name
        ]
        return bool(images) and all(
            ("tpm2-device" in must("lsinitrd", "-f", "etc/crypttab", str(image))) == on
            for image in images
        )

    def really(self, command, request):
        """Runs a command whole, start images included, and returns the recovery key it showed."""
        result, key, left = self.helper(command, request)
        if result["result"] != "done" or left or not self.images_match():
            sys.exit(f"{command} fails with nothing broken: {result}, left {left}")
        return key

    def run(self):
        """Runs the whole test, which ends with one password at start on."""
        if self.is_on():
            self.disk = "tester-disk-2"
            self.really("disable", {"password": self.password, "disk": self.disk})
        password, disk, device = self.password, self.disk, self.device
        enable = {"disk": disk, "password": password}
        is_open = lambda: self.opens(disk)
        is_pin = lambda: self.pin(password)

        def enabled(key):
            return (
                self.opens(key)
                and is_pin()
                and not is_open()
                and not self.opens(mine)
                and self.is_on() is True
                and self.kinds() == ON
            )

        enroll = ["systemd-cryptenroll", "--unlock-key-file=/dev/stdin"]
        mine = must(*enroll, "--recovery-key", device, input=disk).strip()
        is_mine = lambda: self.opens(mine)
        self.full_boot("enable", "enable", enable, [is_open, is_mine])
        self.sweep(
            "enable, a recovery key there",
            "enable",
            enable,
            [is_open, is_mine],
            enabled,
            several=True,
        )
        tpm = ["--tpm2-device=auto", "--tpm2-with-pin=yes", "--tpm2-pcrs=7"]
        must(*enroll, *tpm, device, input=disk, env={**os.environ, "NEWPIN": password})
        self.sweep(
            "enable, a TPM binding there",
            "enable",
            enable,
            [is_open, is_mine],
            enabled,
            exact=False,
            several=True,
        )

        key = self.really("enable", enable)
        self.check(enabled(key), "enable left something behind")
        is_key = lambda: self.opens(key)
        groups = key.split("-")
        typed = (
            "".join(groups),
            " ".join(groups).upper(),
            "-".join(a + b for a, b in zip(groups[::2], groups[1::2], strict=True)),
        )
        for text in typed:
            result, _, _ = self.helper(
                "rebind", {"recoveryKey": text, "password": password}
            )
            self.check(
                result["result"] == "done",
                f"a recovery key typed another way: {result}",
            )

        self.sweep(
            "recovery-key",
            "recovery-key",
            {"password": password},
            [is_key, is_pin],
            lambda new: self.opens(new) and not is_key() and is_pin(),
        )
        self.sweep(
            "rebind",
            "rebind",
            {"recoveryKey": key, "password": password},
            [is_key],
            lambda _: is_key() and is_pin() and self.kinds() == ON,
            exact=False,
        )
        changed = password + "-2"
        self.set_password(changed)
        self.sweep(
            "change-password",
            "change-password",
            {"current": password, "new": changed},
            [is_key],
            lambda _: is_key() and self.pin(changed) and self.kinds() == ON,
            exact=False,
        )
        self.set_password(password)

        disable = {"password": password, "disk": disk}
        self.full_boot("disable", "disable", disable, [is_key, is_pin])
        self.sweep(
            "disable",
            "disable",
            disable,
            [is_key, is_pin],
            lambda _: (
                is_open()
                and not is_key()
                and self.is_on() is False
                and self.kinds() == OFF
            ),
            several=True,
        )
        return self.wrong


def in_machine(password, disk):
    """Writes the stand-ins and runs the test; returns the exit code."""
    STANDINS.mkdir(parents=True, exist_ok=True)
    for name in PROGRAMS:
        path = STANDINS / name
        path.write_text(
            STANDIN.format(
                name=name,
                real=shutil.which(name, path=PATH),
                count=COUNT,
                calls=CALLS,
                partial=PARTIAL,
            )
        )
        path.chmod(0o755)
    return 1 if Test(password, disk).run() else 0


def vm(*arguments, **options):
    """Runs a command of tools/vm.sh on the encrypted machine and returns its exit code."""
    return subprocess.run(
        [REPO / "tools/vm.sh", "enc", *arguments], check=False, **options
    ).returncode


def secret(name, default):
    """Returns a password of the machine, from where tools/vm.sh reads it."""
    path = MACHINE / name
    return path.read_text().strip() if path.exists() else default


def main():
    """Copies the machine, tests in it and puts it back; returns the exit code."""
    if sys.argv[1:2] == ["--in-machine"]:
        return in_machine(*sys.argv[2:4])
    if len(sys.argv) > 1:
        print(__doc__.strip())
        return 2
    if (MACHINE / "backup" / COPY).exists():
        print(
            "An earlier run ended before it put the machine back. Do that first:\n"
            f"  tools/vm.sh enc stop; tools/vm.sh enc restore {COPY}\n"
            f"  rm -r build/vm/enc/backup/{COPY}"
        )
        return 1
    if vm("backup", COPY) != 0:
        return 1
    try:
        files = [REPO / "configs/boot-unlock/boot-unlock.py", __file__]
        if vm("start") != 0 or vm("push", *files) != 0:
            return 1
        secrets = [secret("password", "tester"), secret("disk-password", "tester-disk")]
        script = f"/var/tmp/{pathlib.Path(__file__).name}"  # noqa: S108
        command = ["python3", "-I", script, "--in-machine", *secrets]
        bad = vm("root", shlex.join(command), stdin=subprocess.DEVNULL) != 0
        # The TPM and the password typed at start, with the start images the test wrote last.
        # SSH may answer before the login that writes the entry.
        check = (
            "for _ in {1..60}; do journalctl -b -t boot-unlock -o cat | "
            "grep -q 'at start: tpm' && exit; sleep 1; done; exit 1"
        )
        started = vm("reboot") == 0 and vm("root", check) == 0
        print(f"a start with it on: {'ok' if started else 'BAD'}", flush=True)
        print("all good" if started and not bad else "something is BAD", flush=True)
        return 0 if started and not bad else 1
    finally:
        vm("stop")
        if vm("restore", COPY) == 0:
            shutil.rmtree(MACHINE / "backup" / COPY)


if __name__ == "__main__":
    sys.exit(main())
