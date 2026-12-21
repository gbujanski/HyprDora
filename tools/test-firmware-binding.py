#!/usr/bin/python3 -I
"""Tries one password at start through a real Secure Boot update in the encrypted test machine.

Usage: tools/test-firmware-binding.py [SCENARIO...], after make rpm, with the enc machine of tools/vm.sh
installed and off, one password at start turned on in it, and the account's password and the recovery key in
build/vm/enc/password and build/vm/enc/recovery-key.
    two-bindings  a binding to another PCR 7 beside the real one, either first: one PIN, no TPM try
                  counted, and the start removes the one that does not match
    bind          the update at restart with the revocation list chosen: the start opens with the
                  password and one binding is left
    without       installed without it: the revocation list waits and the start opens as before
    unseen        chosen, but not among the releases the warning named, as one LVFS published since:
                  it waits
    unpredictable  this computer's next PCR 7 cannot be worked out: the revocation list installs all the
                  same, and the start asks for the recovery key, as the warning said
    unbound       the binding failing after the write: it installs, the restart goes on, and the start
                  asks for the recovery key
    password-change  the account's password changed between a binding ahead and its restart: both
                  bindings take the new one
Without a SCENARIO all of them run, about four minutes each.

Each step is noted with its time in build/test-firmware-binding.log as well. A step that takes over 15
minutes is noted as stuck, once, and left running: the machine stays as it is, to be looked at.

The machine gets the last make rpm and an older Secure Boot revocation list (tools/vm.sh old-dbx), so fwupd
offers a real update from LVFS, and the TPM is bound to it; each scenario starts from that copy. A stand-in
for the shell starts the update and answers it, as the shell would after the firmware warning. It prints a line for
each scenario and what was wrong, and exits with 1 if anything was. The machine is copied before and put
back after.
"""

import argparse
import json
import pathlib
import re
import shlex
import shutil
import signal
import subprocess
import sys
import threading
import time

REPO = pathlib.Path(__file__).resolve().parent.parent
MACHINE = REPO / "build/vm/enc"
COPY, BASE = "test-firmware-binding", "test-firmware-binding-base"
SCENARIOS = re.findall(r"^    ([a-z-]+)  ", __doc__, re.MULTILINE)
PROGRESS = REPO / "build/test-firmware-binding.log"
STUCK = 15 * 60

# In the machine.
SCRIPT = f"/var/tmp/{pathlib.Path(__file__).name}"  # noqa: S108
HELPER = "/usr/libexec/hyprdora/boot-unlock"
LOG = "/var/tmp/firmware-binding.log"  # noqa: S108
FAILING = "/var/tmp/boot-unlock-failing"  # noqa: S108
# Written in the test machine alone, by prepare: the account's password for the stand-in, read by root alone,
# and the mark without which --drive refuses, as it starts an update at restart wherever it runs.
PASSWORD = "/root/test-firmware-binding-password"  # noqa: S105
# One of the helper's commands failing, as when the TPM errs, the rest the real helper's.
FAILING_HELPER = """#!/bin/bash
[ "$1" != {command} ] || {{ cat >/dev/null; echo '{{"result": "failed", "message": "test"}}'; exit 1; }}
exec /var/tmp/boot-unlock.real "$@"
"""


def drive(choice):
    """In the machine, as the shell: starts the update at restart as the firmware warning's choice would, and
    answers it; notes each line it says in LOG.

    Args:
        choice: "firmware", with the devices the warning would name, "unseen", with none of them, or
            "without".
    """
    try:
        password = pathlib.Path(PASSWORD).read_text().strip()
    except OSError:
        sys.exit("--drive is for the test machine, which prepare marks")
    plugins = {"uefi_dbx", "uefi_db", "uefi_kek", "uefi_pk", "uefi_capsule", "uefi_sbat"}
    # The shell lists them from metadata it refreshed earlier; a machine just put back may have none yet.
    subprocess.run(["fwupdmgr", "refresh", "--assume-yes"], capture_output=True, check=False)
    listed = subprocess.run(
        ["fwupdmgr", "get-updates", "--json", "--no-unreported-check", "--no-metadata-check"],
        capture_output=True,
        text=True,
        check=False,
    ).stdout
    devices = [
        f"{d['DeviceId']}={d['Releases'][0]['Version']}"
        for d in json.loads(listed or "{}").get("Devices", [])
        if d.get("Plugin") in plugins and d.get("Releases")
    ]
    log = open(LOG, "w")  # noqa: SIM115
    update = subprocess.Popen(
        ["/usr/libexec/hyprdora/offline-update", "start" if choice == "without" else "start-firmware", "reboot"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
    )
    for line in update.stdout:
        log.write(f"{time.strftime('%H:%M:%S')} {line}")
        log.flush()
        reply = {
            "firmware\n": " ".join(devices if choice == "firmware" else []),
            "password\n": json.dumps({"password": password}),
        }.get(line)
        if reply is not None:
            update.stdin.write(reply + "\n")
            update.stdin.flush()


def note(text):
    """Prints a line with the time, and adds it to PROGRESS."""
    line = f"{time.strftime('%H:%M:%S')} {text}"
    print(line, flush=True)
    with open(PROGRESS, "a") as f:
        f.write(line + "\n")


def watched(what, arguments, **options):
    """Runs tools/vm.sh, noting it as stuck once it takes longer than STUCK, without stopping it."""
    timer = threading.Timer(STUCK, note, [f"stuck: {what} for {STUCK // 60} min; the machine is left as it is"])
    timer.daemon = True
    timer.start()
    try:
        return subprocess.run([REPO / "tools/vm.sh", "enc", *arguments], check=False, **options)
    finally:
        timer.cancel()


def vm(*arguments, **options):
    """Runs a command of tools/vm.sh on the encrypted machine and returns its exit code."""
    return watched(" ".join(str(a) for a in arguments[:1]), arguments, **options).returncode


def root(command):
    """Runs a command in the machine as root and returns its output, or None when it fails."""
    result = watched(f"root {command[:60]}", ["root", command], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    return result.stdout if result.returncode == 0 else None


def secret(name):
    """Returns a secret of the machine, from where tools/vm.sh reads it."""
    return (MACHINE / name).read_text().strip()


class Test:
    """The scenarios, each from the base copy, and what was found wrong."""

    def __init__(self):
        self.wrong = []

    def check(self, ok, what):
        if not ok:
            self.wrong.append(what)

    def state(self):
        """Returns how this start opened the disk, the kinds of the disk's tokens, the TPM's count of wrong
        tries, the firmware updates offered and the stand-in's log, from the machine."""
        disk = "$(blkid -t TYPE=crypto_LUKS -o device | head -1)"
        out = root(
            # SSH may answer before the login that notes the start.
            "for _ in {1..60}; do journalctl -b -t boot-unlock -o cat | grep -q 'at start:' && break; sleep 1; done; "
            "journalctl -b -o cat -t boot-unlock | grep -o 'at start: .*' | tail -1; "
            f"cryptsetup luksDump {disk} --dump-json-metadata | "
            "python3 -c 'import json,sys; print(sorted(t[\"type\"] for t in json.load(sys.stdin)[\"tokens\"].values()))'; "
            "tpm2_getcap properties-variable | grep -o 'LOCKOUT_COUNTER: .*'; "
            f"/usr/libexec/hyprdora/firmware-updates; cut -d ' ' -f 2- {LOG} 2>/dev/null | tr '\\n' ' '"
        )
        lines = (out or "").splitlines() + [""] * 5
        return {
            "start": lines[0],
            "tokens": lines[1].count("systemd-tpm2"),
            "lockout": lines[2],
            "updates": lines[3],
            "log": lines[4].split(),
        }

    def opened_by_password(self, state):
        self.check(state["start"] == "at start: tpm", f"the start: {state['start'] or 'not noted'}")
        self.check(state["lockout"] == "LOCKOUT_COUNTER: 0x0", f"the TPM counted: {state['lockout']}")

    def two_bindings(self):
        """A binding to another PCR 7 first, then after the real one: settle keeps the real one."""
        for first in (True, False):
            script = f"""
import importlib.machinery, json
b = importlib.machinery.SourceFileLoader("bu", "{HELPER}").load_module()
name, device = b.system_disk()
now, _ = b.predict_pcr7()
unlock = ("key", {json.dumps(secret("recovery-key"))})
password = {json.dumps(secret("password"))}
real = [s for s in b.key_slots(device).items() if s[1][0] == b.TPM_SLOT]
if {first}:
    b.wipe_slots(device, real)
    fake = b.enroll_tpm(device, unlock, password, "ab" * 32)
    real = [b.enroll_tpm(device, unlock, password)]
else:
    fake = b.enroll_tpm(device, unlock, password, "ab" * 32)
state = {{"boot": "", "old": [fake], "oldPcr": "ab" * 32, "new": real[0], "newPcr": now}}
b.write_file(b.FIRMWARE_STATE, [json.dumps(state)], 0o600)
"""
            ok = root(f"python3 -I - <<'PY'\n{script}PY") is not None and vm("reboot") == 0
            self.check(ok, f"binding beside {'after' if first else 'before'} the real one")
            state = self.state()
            self.opened_by_password(state)
            self.check(state["tokens"] == 1, f"{state['tokens']} TPM bindings left")

    def update(self, answer, text=()):
        """Starts the update at restart through the stand-in and waits for the start after it."""
        command = shlex.join(["python3", "-I", SCRIPT, "--drive", answer])
        self.check(vm("restarting", command, *text) == 0, "the start after the update")
        return self.state()

    def bind(self):
        state = self.update("firmware")
        self.check(state["log"][:3] == ["started", "firmware", "password"], f"what it said: {state['log']}")
        self.opened_by_password(state)
        self.check(state["tokens"] == 1, f"{state['tokens']} TPM bindings left")
        self.check(state["updates"].split()[:1] == ["0"], f"firmware left: {state['updates']}")

    def waited(self, choice):
        state = self.update(choice)
        self.opened_by_password(state)
        self.check(state["updates"].split()[2:3] == ["yes"], f"the revocation list did not wait: {state['updates']}")
        return state

    def without(self):
        state = self.waited("without")
        self.check("firmware" not in state["log"], f"the firmware was asked for: {state['log']}")

    def unseen(self):
        self.waited("unseen")

    def asks_for_key(self, state):
        self.check(state["start"] == "at start: none", f"the start: {state['start']}")
        self.check(state["updates"].split()[2:3] != ["yes"], f"the revocation list waited: {state['updates']}")

    def failing(self, command):
        """Makes one of the helper's commands fail in the machine until it restarts, the rest the real one's."""
        helper = FAILING_HELPER.format(command=command)
        prepare = (
            f"cp {HELPER} /var/tmp/boot-unlock.real && "
            f"install -m 755 /dev/stdin {FAILING} <<'SH' && mount --bind {FAILING} {HELPER}\n{helper}SH"
        )
        self.check(root(prepare) is not None, "the failing helper")

    # The TPM refuses the PIN at these starts, which then take the recovery key.
    def unpredictable(self):
        self.failing("firmware-ready")
        state = self.update("firmware")
        self.check(state["log"][:4] == ["started", "firmware", "no", "password"], f"what it said: {state['log']}")
        self.asks_for_key(state)

    def unbound(self):
        self.failing("firmware-bind")
        self.asks_for_key(self.update("firmware"))

    def password_change(self):
        new = secret("password") + "-2"
        script = f"""
import importlib.machinery, json, subprocess
b = importlib.machinery.SourceFileLoader("bu", "{HELPER}").load_module()
name, device = b.system_disk()
now, _ = b.predict_pcr7()
old, new = {json.dumps(secret("password"))}, {json.dumps(new)}
slots = b.key_slots(device)
ahead = b.enroll_tpm(device, ("pin", old), old, "ab" * 32)
b.write_state(slots, now, ahead, "ab" * 32)
subprocess.run(["chpasswd"], input="tester:" + new, text=True, check=True)
env = {{"PKEXEC_UID": str(b.pwd.getpwnam("tester").pw_uid), "PATH": "/usr/bin:/usr/sbin"}}
answer = subprocess.run(["{HELPER}", "change-password"], input=json.dumps({{"current": old, "new": new}}) + "\\n",
    capture_output=True, text=True, env=env).stdout
state = b.read_state()
tpm = [slot for slot in b.key_slots(device).items() if slot[1][0] == b.TPM_SLOT]
b.check_pin(device, new)
print(json.dumps({{"answer": answer.strip(), "tpm": len(tpm), "ahead": state["newPcr"] == "ab" * 32 and state["new"] in tpm}}))
"""
        out = root(f"python3 -I - <<'PY'\n{script}PY")
        result = json.loads(out.splitlines()[-1]) if out else {}
        self.check(result.get("answer", "").endswith('"done"}'), f"change-password: {result.get('answer') or out}")
        self.check(result.get("tpm") == 2 and result.get("ahead"), f"the bindings after it: {result}")

    def run(self, scenarios):
        for name in scenarios:
            before = len(self.wrong)
            note(f"{name}: begins")
            if vm("stop") != 0 or vm("restore", BASE) != 0 or vm("start") != 0 or vm("push", __file__) != 0:
                self.wrong.append(f"{name}: the machine did not start")
                continue
            getattr(self, name.replace("-", "_"))()
            found = self.wrong[before:]
            note(f"{name}: {'ok' if not found else 'BAD: ' + '; '.join(found)}")
        return self.wrong


def prepare():
    """Gives the machine the last make rpm, an older revocation list and the TPM bound to it."""
    if vm("start") != 0 or vm("packages") != 0 or vm("stop") != 0 or vm("old-dbx") != 0:
        return False
    # The TPM refuses the changed PCR 7, so the start takes the recovery key, and the TPM is bound again.
    if vm("start", secret("recovery-key")) != 0:
        return False
    request = json.dumps({"recoveryKey": secret("recovery-key"), "password": secret("password")})
    rebind = f"PKEXEC_UID=$(id -u tester) {HELPER} rebind <<< {shlex.quote(request)}"
    mark = f"install -m 600 /dev/stdin {PASSWORD} <<< {shlex.quote(secret('password'))}"
    if root(mark) is None:
        return False
    return '"done"' in (root(rebind) or "") and vm("stop") == 0 and vm("backup", BASE) == 0


def main():
    if sys.argv[1:2] == ["--drive"]:
        drive(sys.argv[2])
        return 0
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("scenario", nargs="*", metavar="SCENARIO")
    chosen = parser.parse_args().scenario or SCENARIOS
    if unknown := set(chosen) - set(SCENARIOS):
        parser.error(f"no scenario {', '.join(unknown)}; there are {', '.join(SCENARIOS)}")
    for name in ("password", "recovery-key"):
        if not (MACHINE / name).is_file():
            print(
                f"build/vm/enc/{name} is missing. Turn on one password at start in the machine and write the "
                "account's password and the recovery key to build/vm/enc/password and build/vm/enc/recovery-key."
            )
            return 1
    for name in (COPY, BASE):
        if (MACHINE / "backup" / name).exists():
            print(
                "An earlier run ended before it put the machine back. Do that first:\n"
                f"  tools/vm.sh enc stop; tools/vm.sh enc restore {COPY}\n"
                f"  rm -r build/vm/enc/backup/{COPY} build/vm/enc/backup/{BASE}"
            )
            return 1
    # Anew, so a link in its place is not written through.
    PROGRESS.unlink(missing_ok=True)
    PROGRESS.write_text("")
    note(f"scenarios: {' '.join(name for name in SCENARIOS if name in chosen)}")
    if vm("stop") != 0 or vm("backup", COPY) != 0:
        return 1
    # Stopped, it still puts the machine back, rather than leave it running beside the next run.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    try:
        if not prepare():
            note("the machine could not be prepared")
            return 1
        bad = Test().run([name for name in SCENARIOS if name in chosen])
        note("something is BAD" if bad else "all good")
        return 1 if bad else 0
    finally:
        vm("stop")
        if vm("restore", COPY) == 0:
            shutil.rmtree(MACHINE / "backup" / COPY)
            shutil.rmtree(MACHINE / "backup" / BASE, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
