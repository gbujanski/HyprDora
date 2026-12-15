#!/usr/bin/python3 -I
"""Says which firmware updates fwupd would install now, for offline-update.

Usage: firmware-updates [--battery]

Prints four fields on one line: how many devices get firmware now, how many bytes their newest releases
download, what they mean for PCR 7 ("yes" for Secure Boot's keys and revocations, "maybe" for firmware the
computer installs at start, "-" for neither), and how many devices have an update that waits for AC power.
With --battery, firmware that needs AC power waits. fwupd itself may leave such a device out of its updates
on battery and mark it with the problem require-ac-power instead; its releases still say whether it has one.
shell/services/Updates.qml tells the devices apart the same way.
"""

import json
import subprocess
import sys

PCR7_PLUGINS = {"uefi_dbx", "uefi_db", "uefi_kek", "uefi_pk", "uefi_sbat"}
NO_CHECKS = ["--json", "--no-unreported-check", "--no-metadata-check"]


def fwupd(*args):
    """fwupdmgr's JSON answer, or {} when it has none, as when nothing waits."""
    result = subprocess.run(["fwupdmgr", *args, *NO_CHECKS], capture_output=True, text=True, check=False)
    try:
        return json.loads(result.stdout)
    except ValueError:
        return {}


def waits_for_power(device, battery):
    return "require-ac-power" in (device.get("Problems") or []) or (battery and "require-ac" in device.get("Flags", []))


def main():
    battery = "--battery" in sys.argv[1:]
    updates = [d for d in fwupd("get-updates").get("Devices", []) if d.get("Releases")]
    now = [d for d in updates if not waits_for_power(d, battery)]
    waiting = {d.get("DeviceId") for d in updates if d not in now}
    for device in fwupd("get-devices").get("Devices", []):
        if device.get("DeviceId") in waiting or "require-ac-power" not in (device.get("Problems") or []):
            continue
        releases = fwupd("get-releases", device.get("DeviceId", "")).get("Releases", [])
        if any("is-upgrade" in r.get("Flags", []) for r in releases):
            waiting.add(device.get("DeviceId"))

    plugins = {d.get("Plugin") for d in now}
    pcr7 = "yes" if plugins & PCR7_PLUGINS else "maybe" if "uefi_capsule" in plugins else "-"
    size = sum(int(d["Releases"][0].get("Size", 0)) for d in now)
    print(len(now), size, pcr7, len(waiting))


if __name__ == "__main__":
    main()
