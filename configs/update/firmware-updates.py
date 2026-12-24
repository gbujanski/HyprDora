#!/usr/bin/python3 -I
"""Says which firmware updates fwupd would install now, for offline-update.

Usage: firmware-updates [--battery] [--hold-tpm [--allow ID=VERSION]...] [--releases]

Prints five fields on one line: how many devices get firmware now, how many bytes their newest releases
download, "yes" when Secure Boot's keys or revocations are among them, which the disk's TPM binding can
follow ahead of the restart, or "-", how many devices have an update that waits for AC power, and how many
have one held back by --hold-tpm. With --battery, firmware that needs AC power waits; with --hold-tpm, so
does firmware that may change what the TPM measures at start, other than the releases --allow names, by
device and version, which the user was warned of and chose to install. With --releases it prints instead the firmware that installs
now, one a line, its fields separated by tabs: the device's id, the file's SHA-256, its size in bytes and its
address, "-" for what fwupd does not give or what is not as it should be. fwupd itself may leave such a device out of its updates on battery and mark it with
the problem require-ac-power instead; its releases still say whether it has one. shell/services/Updates.qml
tells the devices apart the same way.
"""

import argparse
import json
import re
import subprocess

# Secure Boot's variables, which the firmware measures into PCR 7 as they are, so a binding can follow them.
# SBAT's level is measured by shim, which applies a new one at start, so it counts with firmware installed
# at start, which may change PCR 7 too, and which no binding can follow.
PCR7_PLUGINS = {"uefi_dbx", "uefi_db", "uefi_kek", "uefi_pk"}
AT_START = {"uefi_capsule", "uefi_sbat"}
NO_CHECKS = ["--json", "--no-unreported-check", "--no-metadata-check"]


def fwupd(*args):
    """fwupdmgr's JSON answer, or {} when it has none, as when nothing waits."""
    result = subprocess.run(["fwupdmgr", *args, *NO_CHECKS], capture_output=True, text=True, check=False)
    try:
        return json.loads(result.stdout)
    except ValueError:
        return {}


def first(values, pattern):
    """The first of a release's values that matches the whole pattern, or "-"."""
    return next((v for v in values or [] if re.fullmatch(pattern, v)), "-")


def waits_for_power(device, battery):
    return "require-ac-power" in (device.get("Problems") or []) or (battery and "require-ac" in device.get("Flags", []))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--battery", action="store_true")
    parser.add_argument("--hold-tpm", action="store_true")
    parser.add_argument("--allow", action="append", default=[])
    parser.add_argument("--releases", action="store_true")
    args = parser.parse_args()
    updates = [d for d in fwupd("get-updates").get("Devices", []) if d.get("Releases")]
    tpm = PCR7_PLUGINS | AT_START
    allowed = set(args.allow)
    held = [
        d
        for d in updates
        if args.hold_tpm and d.get("Plugin") in tpm and f"{d.get('DeviceId')}={d['Releases'][0].get('Version')}" not in allowed
    ]
    now = [d for d in updates if not waits_for_power(d, args.battery) and d not in held]
    waiting = {d.get("DeviceId") for d in updates if d not in now and d not in held}
    for device in fwupd("get-devices").get("Devices", []):
        if device.get("DeviceId") in waiting or "require-ac-power" not in (device.get("Problems") or []):
            continue
        releases = fwupd("get-releases", device.get("DeviceId", "")).get("Releases", [])
        if any("is-upgrade" in r.get("Flags", []) for r in releases):
            waiting.add(device.get("DeviceId"))

    if args.releases:
        for device in now:
            release = device["Releases"][0]
            checksum = first(release.get("Checksum"), r"[0-9a-f]{64}")
            # A file of this computer comes from a remote its administrator added. An address with a user's name
            # and password is refused, as every program sees the arguments it would be downloaded with.
            location = first(release.get("Locations"), r"https://[^/@\s]+/[!-~]+|file:///[!-~]+")
            print(device.get("DeviceId", ""), checksum, int(release.get("Size", 0)), location, sep="\t")
        return
    keys = "yes" if {d.get("Plugin") for d in now} & PCR7_PLUGINS else "-"
    size = sum(int(d["Releases"][0].get("Size", 0)) for d in now)
    print(len(now), size, keys, len(waiting), len(held))


if __name__ == "__main__":
    main()
