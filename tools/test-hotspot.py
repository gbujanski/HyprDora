#!/usr/bin/env python3
"""Tests what shell/scripts/nm-connect.py does to a saved hotspot profile before it turns it on: one that is
open, has WEP or allows WPA1 or TKIP must come out with WPA2 and AES only, and the rest of it unchanged.

The profiles are made in the system's NetworkManager with made-up passwords, and each is deleted at once, so it runs
only in a test machine. The activation is left out; turning the hotspot on is not tested.

Usage: tools/test-hotspot.py, with the enc machine of tools/vm.sh installed and off; it is copied before and put back
       after. In a machine that runs already:
       tools/vm.sh KIND push tools/test-hotspot.py shell/scripts/nm-connect.py
       tools/vm.sh KIND root python3 /var/tmp/test-hotspot.py /var/tmp/nm-connect.py
"""

import importlib.util
import pathlib
import shutil
import subprocess
import sys
import uuid

from gi.repository import GLib

REPO = pathlib.Path(__file__).resolve().parent.parent
COPY = "test-hotspot"
NAME = "hyprdora-test"
NEW_NAME = "hyprdora-new"
PSK = "oldpass123"
NEW_PSK = "newpass456"
GROUP = "802-11-wireless-security"
CIPHERS = {"proto": ["rsn"], "pairwise": ["ccmp"], "group": ["ccmp"]}
OLD_CIPHERS = {"proto": ["wpa", "rsn"], "pairwise": ["tkip", "ccmp"], "group": ["tkip", "ccmp"]}


def security(key_mgmt, ciphers=None, **values):
    """A profile's security group."""
    group = {"key-mgmt": GLib.Variant("s", key_mgmt)}
    group |= {name.replace("_", "-"): GLib.Variant("s", value) for name, value in values.items()}
    return group | {name: GLib.Variant("as", value) for name, value in (ciphers or {}).items()}


PROFILES = {
    "open": None,
    "WEP": security("none", wep_key0="abcde"),
    "WPA, ciphers unset": security("wpa-psk", psk=PSK),
    "WPA1 and TKIP": security("wpa-psk", OLD_CIPHERS, psk=PSK),
    "WPA2 with AES": security("wpa-psk", CIPHERS, psk=PSK),
    "WPA3": security("sae", CIPHERS, psk=PSK),
}
WITHOUT_PASSWORD = {"open", "WEP"}
ALREADY_SECURE = {"WPA2 with AES", "WPA3"}
REQUESTS = {"turned on": ("", ""), "new name": (NEW_NAME, ""), "new password": ("", NEW_PSK)}


def load(path):
    """Import the helper, whose file name is not a module's."""
    spec = importlib.util.spec_from_file_location("nm_connect", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def faults(helper, profile, ssid, password):
    """Run the helper on one profile and return what is wrong with it afterwards."""
    profile_uuid = str(uuid.uuid4())
    connector = helper.Connector({"hotspot": True, "uuid": profile_uuid})
    call = connector.call
    updates, activations = [], []

    def without_activation(path, interface, method, args, reply):
        if method == "ActivateConnection":
            activations.append(path)
            return ("/",)
        if method == "Update":
            updates.append(args.unpack()[0])
        return call(path, interface, method, args, reply)

    settings = helper.hotspot_settings(NAME, PSK, profile_uuid)
    settings["connection"]["id"] = GLib.Variant("s", NAME)
    settings["802-11-wireless"]["band"] = GLib.Variant("s", "bg")
    del settings[GROUP]
    if PROFILES[profile] is not None:
        settings[GROUP] = PROFILES[profile]
    connection = helper.NM + ".Settings.Connection"
    path = call(
        helper.NM_PATH + "/Settings", helper.NM + ".Settings", "AddConnectionUnsaved",
        GLib.Variant("(a{sa{sv}})", (settings,)), "(o)",
    )[0]
    try:
        connector.call = without_activation
        try:
            connector.start_hotspot("/", ssid, password)
        except (GLib.Error, helper.HotspotError) as error:
            return [f"refused: {error}"]
        after = call(path, connection, "GetSettings", None, "(a{sa{sv}})")[0]
    finally:
        call(path, connection, "Delete", None, None)

    group = after.get(GROUP, {})
    wireless = after["802-11-wireless"]
    found = [f"{name} is {group.get(name)}" for name, value in CIPHERS.items() if group.get(name) != value]
    if group.get("key-mgmt") != ("sae" if profile == "WPA3" else "wpa-psk"):
        found.append(f"key-mgmt is {group.get('key-mgmt')}")
    if bytes(wireless["ssid"]).decode() != (ssid or NAME):
        found.append("wrong name")
    if wireless.get("band") != "bg":
        found.append("the band is lost")
    if len(activations) != 1:
        found.append("not turned on")
    if bool(updates) != (bool(ssid or password) or profile not in ALREADY_SECURE):
        found.append("changed without need" if updates else "not changed")
    if updates:
        psk = updates[0].get(GROUP, {}).get("psk", "")
        if password or profile not in WITHOUT_PASSWORD:
            if psk != (password or PSK):
                found.append("wrong password")
        elif len(psk) != helper.HOTSPOT_PASSWORD_LENGTH or psk == PSK:
            found.append("no random password")
    return found


def vm(*arguments):
    """Run a command of tools/vm.sh on the encrypted machine and return its exit code."""
    return subprocess.run([REPO / "tools/vm.sh", "enc", *arguments], check=False, stdin=subprocess.DEVNULL).returncode


def in_enc():
    """Start the encrypted machine, run this test in it, put the machine back and return an exit code."""
    backup = REPO / "build/vm/enc/backup" / COPY
    if backup.exists():
        print(
            "An earlier run ended before it put the machine back. Do that first:\n"
            f"  tools/vm.sh enc stop; tools/vm.sh enc restore {COPY}\n"
            f"  rm -r {backup.relative_to(REPO)}"
        )
        return 1
    if vm("backup", COPY) != 0:
        return 1
    try:
        if vm("start") != 0 or vm("push", __file__, REPO / "shell/scripts/nm-connect.py") != 0:
            return 1
        return 1 if vm("root", f"python3 /var/tmp/{pathlib.Path(__file__).name} /var/tmp/nm-connect.py") != 0 else 0
    finally:
        vm("stop")
        if vm("restore", COPY) == 0:
            shutil.rmtree(backup)


def main():
    """Try every profile with every request and return an exit code."""
    if len(sys.argv) == 1:
        return in_enc()
    if len(sys.argv) != 2 or subprocess.run(["systemd-detect-virt", "--quiet", "--vm"], check=False).returncode != 0:
        print("only in a test machine; see the usage above", file=sys.stderr)
        return 2
    helper = load(sys.argv[1])
    failed = 0
    for profile in PROFILES:
        for request, (ssid, password) in REQUESTS.items():
            found = faults(helper, profile, ssid, password)
            if found:
                failed += 1
                print(f"{profile}, {request}: {'; '.join(found)}")
    print(f"hotspot: {failed} of {len(PROFILES) * len(REQUESTS)} failed" if failed else "hotspot: ok")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
