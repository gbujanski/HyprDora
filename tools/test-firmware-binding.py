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
    download-retry  the firmware's download failing once: the screen says so, and trying again installs it
    download-skip  another file downloaded than the one asked for: it is refused, and going on without the
                  firmware leaves it waiting
    restart-early  a restart asked for in the session after the write and before the binding: it is refused,
                  and the start opens with the password
    unheld        powering off cannot be held off, as when the computer already powers off: the revocation
                  list waits and the start opens as before
    password-change  the account's password changed between a binding ahead and its restart: both
                  bindings take the new one
Without a SCENARIO all of them run, about four minutes each.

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
import subprocess
import sys
import threading
import time

# Beside this file, here and in the machine, where Python's isolated mode does not look.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_vm
from test_vm import MACHINE, REPO, copied, note, vm, watched

COPY, BASE = "test-firmware-binding", "test-firmware-binding-base"
SCENARIOS = re.findall(r"^    ([a-z-]+)  ", __doc__, re.MULTILINE)

# In the machine.
SCRIPT = f"/var/tmp/{pathlib.Path(__file__).name}"  # noqa: S108
HELPER = "/usr/libexec/hyprdora/boot-unlock"
LOG = "/var/tmp/firmware-binding.log"  # noqa: S108
STATUS = pathlib.Path("/run/hyprdora/offline-update.json")
# Written in the test machine alone, by prepare: the account's password for the stand-in, read by root alone,
# and the mark without which --drive refuses, as it starts an update at restart wherever it runs.
PASSWORD = "/root/test-firmware-binding-password"  # noqa: S105
# One of the helper's commands failing, as when the TPM errs, the rest the real helper's.
FAILING_HELPER = """#!/bin/bash
[ "$1" != {command} ] || {{ cat >/dev/null; echo '{{"result": "failed", "message": "test"}}'; exit 1; }}
exec /var/tmp/boot-unlock.real "$@"
"""
# logind refusing to hold off powering off, the update's other holds the real ones.
UNHELD_INHIBIT = """#!/bin/bash
[ "$1" != --what=shutdown ] || exit 1
exec /var/tmp/systemd-inhibit.real "$@"
"""
# fwupdmgr's downloads: the first fails, with a server's page as its reason, or each gives another file than asked for.
DOWNLOAD_FAILS_ONCE = """#!/bin/bash
[ "$1" != download ] || [ -e /var/tmp/download-failed ] || { touch /var/tmp/download-failed; printf '<p>\\t"404"</p>\\r\\n'; exit 1; }
exec /var/tmp/fwupdmgr.real "$@"
"""
DOWNLOAD_WRONG = """#!/bin/bash
[ "$1" != download ] || { echo other >"$(basename "$2")"; exit; }
exec /var/tmp/fwupdmgr.real "$@"
"""
# The binding held up while the user's session asks for a restart; what the update's screen was told then and
# what the restart answered are kept in EARLY.
EARLY = "/var/tmp/restart-early"  # noqa: S108
EARLY_HELPER = f"""#!/bin/bash
if [ "$1" = firmware-bind ]; then
    request=$(cat)
    install -d -o tester {EARLY}
    cp /run/hyprdora/offline-update.json {EARLY}/status
    export XDG_RUNTIME_DIR=/run/user/$(id -u tester)
    export HYPRLAND_INSTANCE_SIGNATURE=$(ls "$XDG_RUNTIME_DIR/hypr" | head -1)
    runuser -u tester -- hyprctl dispatch 'hl.dsp.exec_cmd([[systemctl reboot >{EARLY}/answer 2>&1; echo exit $? >>{EARLY}/answer]])' >&2
    sleep 20
    exec /var/tmp/boot-unlock.real "$@" <<<"$request"
fi
exec /var/tmp/boot-unlock.real "$@"
"""


def drive(choice, failed="quit"):
    """In the machine, as the shell: starts the update at restart as the firmware warning's choice would, and
    answers it; notes each line it says in LOG.

    Args:
        choice: "firmware", with the devices the warning would name, "unseen", with none of them, or
            "without".
        failed: the button pressed once the screen says that the firmware could not be downloaded, noted in LOG:
            "retry", "skip" or "quit".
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

    def press():
        """Follows the progress as the update screen does, and answers the first failed download of firmware."""
        while not STATUS.exists() or json.loads(STATUS.read_text())["state"] != "firmwareFailed":
            time.sleep(0.5)
        log.write(f"{time.strftime('%H:%M:%S')} firmwareFailed\n")
        log.flush()
        update.stdin.write(failed + "\n")
        update.stdin.flush()

    threading.Thread(target=press, daemon=True).start()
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


def root(what, command):
    """Runs a command in the machine as root, noted as what it does, and returns its output, or None when it fails."""
    note(what)
    with watched(what):
        result = subprocess.run(
            [REPO / "tools/vm.sh", "enc", "root", command],
            stdin=subprocess.DEVNULL, capture_output=True, text=True, check=False,
        )  # fmt: skip
    if result.returncode == 0:
        return result.stdout
    note(f"{what}: exit status {result.returncode}: {result.stderr.strip()}")
    return None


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
            "how it started",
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
            what = f"binding beside {'after' if first else 'before'} the real one"
            ok = root(what, f"python3 -I - <<'PY'\n{script}PY") is not None and vm("reboot") == 0
            self.check(ok, what)
            state = self.state()
            self.opened_by_password(state)
            self.check(state["tokens"] == 1, f"{state['tokens']} TPM bindings left")

    def update(self, *answers):
        """Starts the update at restart through the stand-in, with drive's arguments, and waits for the start after it."""
        command = shlex.join(["python3", "-I", SCRIPT, "--drive", *answers])
        self.check(vm("restarting", command) == 0, "the start after the update")
        left = root("downloads left", "find /var/tmp -maxdepth 1 -name 'hyprdora-firmware.*'")
        self.check(left == "", f"downloaded firmware left: {left}")
        return self.state()

    def installed(self, *answers):
        state = self.update("firmware", *answers)
        self.check(state["log"][:3] == ["started", "firmware", "password"], f"what it said: {state['log']}")
        self.opened_by_password(state)
        self.check(state["tokens"] == 1, f"{state['tokens']} TPM bindings left")
        self.check(state["updates"].split()[:1] == ["0"], f"firmware left: {state['updates']}")
        return state

    def bind(self):
        self.installed()

    def download_failed(self, state):
        self.check("firmwareFailed" in state["log"], f"the failed download was not told: {state['log']}")

    def download_retry(self):
        self.replaced(DOWNLOAD_FAILS_ONCE, "/usr/bin/fwupdmgr")
        self.download_failed(self.installed("retry"))

    def download_skip(self):
        self.replaced(DOWNLOAD_WRONG, "/usr/bin/fwupdmgr")
        self.download_failed(self.waited("firmware", "skip"))

    def waited(self, *answers):
        state = self.update(*answers)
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

    def replaced(self, script, program=HELPER):
        """Puts a script in a program's place in the machine until it restarts, the real one in /var/tmp/NAME.real."""
        copy = f"/var/tmp/{pathlib.Path(program).name}"  # noqa: S108
        prepare = (
            f"cp {program} {copy}.real && "
            f"install -m 755 /dev/stdin {copy}.test <<'SH' && mount --bind {copy}.test {program}\n{script}SH"
        )
        what = f"the stand-in for {program}"
        self.check(root(what, prepare) is not None, what)

    def failing(self, command):
        """Makes one of the helper's commands fail, the rest the real one's."""
        self.replaced(FAILING_HELPER.format(command=command))

    def restart_early(self):
        self.replaced(EARLY_HELPER)
        state = self.update("firmware")
        status, _, answer = (root("the early restart", f"cat {EARLY}/status; echo; cat {EARLY}/answer") or "").partition("\n\n")
        self.check('"state":"firmware"' in status, f"what the screen was told: {status}")
        self.check("exit 1" in answer, f"the restart was not refused: {answer}")
        self.opened_by_password(state)
        self.check(state["tokens"] == 1, f"{state['tokens']} TPM bindings left")

    # The TPM refuses the PIN at these starts, which then take the recovery key.
    def unpredictable(self):
        self.failing("firmware-ready")
        state = self.update("firmware")
        self.check(state["log"][:4] == ["started", "firmware", "no", "password"], f"what it said: {state['log']}")
        self.asks_for_key(state)

    def unbound(self):
        self.failing("firmware-bind")
        self.asks_for_key(self.update("firmware"))

    def unheld(self):
        self.replaced(UNHELD_INHIBIT, "/usr/bin/systemd-inhibit")
        self.waited("firmware")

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
        out = root("the password change", f"python3 -I - <<'PY'\n{script}PY")
        result = json.loads(out.splitlines()[-1]) if out else {}
        self.check(result.get("answer", "").endswith('"done"}'), f"change-password: {result.get('answer') or out}")
        self.check(result.get("tpm") == 2 and result.get("ahead"), f"the bindings after it: {result}")

    def run(self, scenarios):
        for name in scenarios:
            before = len(self.wrong)
            note(f"{name}: begins")
            pushed = (__file__, test_vm.__file__)
            if vm("stop") != 0 or vm("restore", BASE) != 0 or vm("start") != 0 or vm("push", *pushed) != 0:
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
    if root("the stand-in's password", mark) is None:
        return False
    return '"done"' in (root("binding the TPM again", rebind) or "") and vm("stop") == 0 and vm("backup", BASE) == 0


def main():
    if sys.argv[1:2] == ["--drive"]:
        drive(*sys.argv[2:])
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
    chosen = [name for name in SCENARIOS if name in chosen]
    with copied(COPY, BASE):
        note(f"scenarios: {' '.join(chosen)}")
        if not prepare():
            note("the machine could not be prepared")
            return 1
        bad = Test().run(chosen)
        note("something is BAD" if bad else "all good")
        return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
