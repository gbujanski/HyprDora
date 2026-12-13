#!/usr/bin/python3 -I
"""Breaks every step of one password at start in the encrypted test machine and checks the disk still opens.

Usage: tools/test-boot-unlock.py [SCENARIO...], with the enc machine of tools/vm.sh installed and off.
    enable-full-boot   turning it on with no room left in /boot
    enable             turning it on, where the disk has a recovery key already
    enable-bound       the same, where the TPM is bound already too
    recovery-key       a new recovery key
    rebind             binding the TPM again, the recovery key typed in different ways too
    change-password    the account's new password
    disable-full-boot  turning it off with no room left in /boot
    disable            turning it off
    rollback           a snapshot from before it was turned on or off, made to agree with the disk
    start              turning it on with nothing broken, and a restart
Without a SCENARIO all of them run: after a small change choose those it touches.

The repository's configs/boot-unlock/boot-unlock.py runs there with stand-ins for the programs it starts,
which fail at a chosen call: before doing their work, after it, with the next call failing too, or with
every later one. After each run the disk must open as before, or in the new way alone when the answer was
"done", and the files must be as they were. With a full /boot and in start the programs are the real ones.
It prints a line for each scenario and whatever was wrong, and exits with 1 if anything was. The machine is
copied before and put back after.
"""

import argparse
import json
import os
import pathlib
import pwd
import re
import shlex
import shutil
import subprocess
import sys
import time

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
SCENARIOS = re.findall(r"^    ([a-z-]+)  ", __doc__, re.MULTILINE)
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
        # The recovery keys: one made beside the passphrase while it is off, and the one it made when on.
        self.mine = self.key = None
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

    def is_on(self, root=""):
        """Tells whether the files, of the system in root, are those of one password at start, rather than
        partly or not at all."""
        files = [root + path for path in FILES]
        on = [
            "tpm2-device" in pathlib.Path(files[0]).read_text(),
            "pam_systemd_loadkey" in pathlib.Path(files[1]).read_text(),
            "hyprdora boot-unlock" in pathlib.Path(files[2]).read_text(),
            os.path.exists(files[3]),
            os.path.exists(files[4]),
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

    def sweep(self, command, request, old, new, exact=True, several=False):
        """Runs a command with each of its calls failing in each mode, the disk put back after each.

        Args:
            command, request: the helper's.
            old: functions true while the earlier ways into the disk work, checked after a failure.
            new: a function of the recovery key shown, true when the change is done and nothing is left.
            exact: whether a failure also leaves the key slots as they were, as all do that bind no TPM anew.
            several: whether it removes several key slots at once, which can stop halfway.
        """
        files, slots = self.save(), self.slots()
        for mode in PARTIAL_MODES if several else ():
            result, key, left = self.helper(command, request, mode)
            good = result["result"] == "done" and (key is None or self.opens(key))
            good = good and (left if mode == "partialall" else not left and new(key))
            self.check(good, f"{mode}: {result}, left {left}, slots {self.slots()}")
            self.restore(files)
            self.runs += 1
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
                self.runs += 1

    def full_boot(self, command, request, old):
        """Runs a command with no room left in /boot, where the start images cannot be written: it must fail,
        with everything as it was, the images included."""
        if not self.images_match():
            must("dracut", "--force", "--regenerate-all")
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
        self.runs += 1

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

    def change(self, command, request, mode="none"):
        """Runs a command with nothing broken, to get to a state, and returns the recovery key it showed.
        The start images are left as they are, unless the mode is None."""
        result, key, left = self.helper(command, request, mode)
        if result["result"] != "done" or left:
            sys.exit(f"{command} fails with nothing broken: {result}, left {left}")
        return key

    def turn_off(self):
        """Has it off, with the passphrase and a recovery key."""
        if self.is_on():
            self.disk = "tester-disk-2"
            self.change("disable", {"password": self.password, "disk": self.disk})
            self.mine = None
        if self.mine is None:
            # A passphrase takes two seconds to try by design, most of the test's time; this one need not.
            cheap = ["--pbkdf", "pbkdf2", "--pbkdf-force-iterations", "1000"]
            command = ["cryptsetup", "-q", "luksConvertKey", "--key-file", "-"]
            must(*command, *cheap, self.device, input=self.disk)
            self.mine = self.enroll("--recovery-key").strip()

    def turn_on(self):
        """Has it on, with a recovery key the test knows."""
        if not self.is_on():
            request = {"disk": self.disk, "password": self.password}
            self.key = self.change("enable", request)
        elif self.key is None:
            self.key = self.change("recovery-key", {"password": self.password})

    def enroll(self, *options, **variables):
        """Adds a key slot with the disk's passphrase and returns what systemd-cryptenroll printed."""
        command = ["systemd-cryptenroll", "--unlock-key-file=/dev/stdin", *options]
        env = {**os.environ, **variables}
        return must(*command, self.device, input=self.disk, env=env)

    def is_enabled(self, key):
        """Tells whether it is on whole, with this recovery key, and nothing from before opens the disk."""
        return (
            self.opens(key)
            and self.pin(self.password)
            and not self.opens(self.disk)
            and not self.opens(self.mine)
            and self.is_on() is True
            and self.kinds() == ON
        )

    def off_ways(self):
        """Returns the ways into the disk while it is off, as functions."""
        return [lambda: self.opens(self.disk), lambda: self.opens(self.mine)]

    def on_ways(self):
        """Returns the ways into the disk while it is on, as functions."""
        return [lambda: self.opens(self.key), lambda: self.pin(self.password)]

    def enable_full_boot(self):
        """A full /boot while turning it on."""
        self.turn_off()
        request = {"disk": self.disk, "password": self.password}
        self.full_boot("enable", request, self.off_ways())

    def enable(self):
        """Each step of turning it on."""
        self.turn_off()
        request = {"disk": self.disk, "password": self.password}
        self.sweep("enable", request, self.off_ways(), self.is_enabled, several=True)

    def enable_bound(self):
        """Each step of turning it on with the TPM bound before, which systemd-cryptenroll replaces."""
        self.turn_off()
        tpm = ["--tpm2-device=auto", "--tpm2-with-pin=yes", "--tpm2-pcrs=7"]
        self.enroll(*tpm, NEWPIN=self.password)
        request = {"disk": self.disk, "password": self.password}
        old = self.off_ways()
        self.sweep("enable", request, old, self.is_enabled, exact=False, several=True)

    def recovery_key(self):
        """Each step of making a new recovery key."""
        self.turn_on()
        old = self.on_ways()
        self.sweep(
            "recovery-key",
            {"password": self.password},
            old,
            lambda new: (
                self.opens(new) and not self.opens(self.key) and self.pin(self.password)
            ),
        )

    def rebind(self):
        """Each step of binding the TPM again, and the recovery key typed in other ways."""
        self.turn_on()
        groups = self.key.split("-")
        pairs = zip(groups[::2], groups[1::2], strict=True)
        typed = (
            "".join(groups),
            " ".join(groups).upper(),
            "-".join(a + b for a, b in pairs),
        )
        for text in typed:
            request = {"recoveryKey": text, "password": self.password}
            result, _, _ = self.helper("rebind", request)
            self.check(result["result"] == "done", f"a key typed another way: {result}")
        self.sweep(
            "rebind",
            {"recoveryKey": self.key, "password": self.password},
            self.on_ways()[:1],
            lambda _: all(way() for way in self.on_ways()) and self.kinds() == ON,
            exact=False,
        )

    def change_password(self):
        """Each step of giving the TPM the account's new password."""
        self.turn_on()
        new = self.password + "-2"
        self.set_password(new)
        self.sweep(
            "change-password",
            {"current": self.password, "new": new},
            self.on_ways()[:1],
            lambda _: self.opens(self.key) and self.pin(new) and self.kinds() == ON,
            exact=False,
        )
        self.set_password(self.password)

    def disable_full_boot(self):
        """A full /boot while turning it off."""
        self.turn_on()
        request = {"password": self.password, "disk": "tester-disk-2"}
        self.full_boot("disable", request, self.on_ways())

    def disable(self):
        """Each step of turning it off."""
        self.turn_on()
        disk = "tester-disk-2"
        self.sweep(
            "disable",
            {"password": self.password, "disk": disk},
            self.on_ways(),
            lambda _: (
                self.opens(disk)
                and not self.opens(self.key)
                and self.is_on() is False
                and self.kinds() == OFF
            ),
            several=True,
        )

    def rollback(self):
        """Snapshots from while it was off and while it was on, returned to in both states."""
        snapshots = {False: str(WORK / "off"), True: str(WORK / "on")}
        for turn, on in ((self.turn_off, False), (self.turn_on, True)):
            turn()
            must("btrfs", "subvolume", "snapshot", "/", snapshots[on])
        # The package removed while it is on: the disk stays with the TPM, so crypttab alone follows.
        files = self.save()
        must("/usr/bin/python3", "-I", HELPER, "release")
        must("/usr/bin/python3", "-I", HELPER, "restored", snapshots[False])
        self.runs += 1
        agrees = [
            "tpm2-device" in pathlib.Path(snapshots[False] + CRYPTTAB).read_text(),
            not os.path.exists(snapshots[False] + FILES[3]),
        ]
        self.check(all(agrees), "a snapshot with it off, after release: wrong files")
        self.restore(files)
        # PAM changed by hand in the snapshot: the login screen, with crypttab still following the disk.
        pam = pathlib.Path(snapshots[False] + FILES[1])
        was = pam.read_text()
        pam.write_text(was.replace("pam_permit.so", "pam_deny.so"))
        must("/usr/bin/python3", "-I", HELPER, "restored", snapshots[False])
        self.runs += 1
        agrees = [
            "tpm2-device" in pathlib.Path(snapshots[False] + CRYPTTAB).read_text(),
            not os.path.exists(snapshots[False] + FILES[3]),
        ]
        self.check(all(agrees), "a snapshot with other PAM files: wrong files")
        pam.write_text(was)
        for turn, on in ((self.turn_on, True), (self.turn_off, False)):
            turn()
            here = self.files()
            for was, root in snapshots.items():
                what = f"a snapshot with it {'on' if was else 'off'}, returned to while {'on' if on else 'off'}"
                self.runs += 1
                result = run("/usr/bin/python3", "-I", HELPER, "restored", root)
                self.check(result.returncode == 0, f"{what}: {result.stderr.strip()}")
                self.check(self.is_on(root) is on, f"{what}: its files do not agree")
                self.check(self.files() == here, f"{what}: the running system changed")
        for root in snapshots.values():
            must("btrfs", "subvolume", "delete", root)

    def start(self):
        """Turning it on whole, the start images included; the restart follows from outside."""
        self.turn_off()
        request = {"disk": self.disk, "password": self.password}
        self.key = self.change("enable", request, None)
        self.runs += 1
        self.check(self.is_enabled(self.key), "enable left something behind")
        self.check(self.images_match(), "a start image has another crypttab")

    def run(self, scenarios):
        """Runs the scenarios and returns how many results were wrong."""
        for name in scenarios:
            before, began = self.wrong, time.monotonic()
            self.runs = 0
            getattr(self, name.replace("-", "_"))()
            print(
                f"{name}: {self.wrong - before} bad of {self.runs} runs, "
                f"{time.monotonic() - began:.0f} s",
                flush=True,
            )
        return self.wrong


def in_machine(password, disk, *scenarios):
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
    return 1 if Test(password, disk).run(scenarios) else 0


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
        return in_machine(*sys.argv[2:])
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("scenario", nargs="*", metavar="SCENARIO")
    chosen = parser.parse_args().scenario or SCENARIOS
    if unknown := set(chosen) - set(SCENARIOS):
        parser.error(
            f"no scenario {', '.join(unknown)}; there are {', '.join(SCENARIOS)}"
        )
    # In their own order, with start last, as the restart follows it.
    chosen = [name for name in SCENARIOS if name in chosen]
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
        command = ["python3", "-I", script, "--in-machine", *secrets, *chosen]
        bad = vm("root", shlex.join(command), stdin=subprocess.DEVNULL) != 0
        if "start" in chosen:
            # SSH may answer before the login that writes the entry.
            check = (
                "for _ in {1..60}; do journalctl -b -t boot-unlock -o cat | "
                "grep -q 'at start: tpm' && exit; sleep 1; done; exit 1"
            )
            started = vm("reboot") == 0 and vm("root", check) == 0
            print(f"the restart: {'ok' if started else 'BAD'}", flush=True)
            bad = bad or not started
        print("something is BAD" if bad else "all good", flush=True)
        return 1 if bad else 0
    finally:
        vm("stop")
        if vm("restore", COPY) == 0:
            shutil.rmtree(MACHINE / "backup" / COPY)


if __name__ == "__main__":
    sys.exit(main())
