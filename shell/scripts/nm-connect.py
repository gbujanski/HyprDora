#!/usr/bin/env python3
"""Connect to a new Wi-Fi network, or turn on the hotspot, through NetworkManager's D-Bus API.

Workaround: quickshell-wifi-password

Quickshell.Networking does not accept a password, and passing one to nmcli as
an argument would expose it in the process list. The request therefore arrives
as one line of JSON on stdin:
    {"ssid": "...", "password": "...", "hidden": false}
or, for the hotspot, where every field is optional:
    {"hotspot": true, "uuid": "...", "ssid": "...", "password": "..."}
Without a uuid a hotspot profile is made, named after the computer unless an
ssid is given, with a random password unless one is given; with a uuid the
saved profile is turned on, after its name or password is changed when either
is given. One that is open, or allows more than WPA2 with AES, is secured first.

The result is one line of JSON on stdout:
    {"ok": true} or {"ok": false, "reason": "...", ...}
with the new profile's "uuid" too when a hotspot was made.

After a failed attempt a profile made for it is deleted, so no wrong password
remains. The password never reaches output or logs.
"""

import json
import secrets
import signal
import socket
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

try:
    from gi.repository import GLibUnix

    add_unix_signal = GLibUnix.signal_add
except ImportError:
    add_unix_signal = GLib.unix_signal_add

NM = "org.freedesktop.NetworkManager"
NM_PATH = "/org/freedesktop/NetworkManager"
PROPS = "org.freedesktop.DBus.Properties"
DEVICE_TYPE_WIFI = 2
ACTIVE_ACTIVATED = 2
ACTIVE_DEACTIVATED = 4
ACTIVE_REASON_WRONG_PASSWORD = {9, 10}  # NO_SECRETS, LOGIN_FAILED
DEVICE_REASON_WRONG_PASSWORD = {7, 8}  # NO_SECRETS, SUPPLICANT_DISCONNECT
TIMEOUT_SECONDS = 45
WIFI_CAPABILITY_AP = 0x40
HOTSPOT_ID = "Hotspot"
SECURITY_GROUP = "802-11-wireless-security"
PASSPHRASE_KEY_MGMT = {"wpa-psk", "sae"}
SSID_MAX_BYTES = 32
# No l, o, 0 or 1, which are easy to mistake for one another when typed from a screen. Ten of 32 characters
# make 50 bits, beyond guessing from a captured handshake.
HOTSPOT_ALPHABET = "abcdefghijkmnpqrstuvwxyz23456789"
HOTSPOT_PASSWORD_LENGTH = 10
# Left unset, they would allow WPA1 too.
HOTSPOT_CIPHERS = {
    "proto": GLib.Variant("as", ["rsn"]),
    "pairwise": GLib.Variant("as", ["ccmp"]),
    "group": GLib.Variant("as", ["ccmp"]),
}


class HotspotError(Exception):
    """A hotspot request that cannot be carried out, with the reason the shell is given."""

    def __init__(self, reason):
        super().__init__(reason)
        self.reason = reason


def finish(**result):
    """Print the result as one line of JSON."""
    print(json.dumps(result), flush=True)


def fitted_ssid(name):
    """Cut a name to the 32 bytes an SSID holds, without splitting a character."""
    return name.encode()[:SSID_MAX_BYTES].decode(errors="ignore")


def valid_passphrase(password):
    """Whether WPA accepts a passphrase: 8 to 63 printable ASCII characters."""
    return 8 <= len(password) <= 63 and all(" " <= char <= "~" for char in password)


def random_password():
    """A new hotspot's password."""
    return "".join(secrets.choice(HOTSPOT_ALPHABET) for _ in range(HOTSPOT_PASSWORD_LENGTH))


def hotspot_security(password):
    """WPA2 with AES only: every phone joins it, and no older cipher is offered."""
    return {
        "key-mgmt": GLib.Variant("s", "wpa-psk"),
        **HOTSPOT_CIPHERS,
        "psk": GLib.Variant("s", password),
    }


def secured(security, password):
    """A saved hotspot's security with a new password, if one is given, and nothing weaker than a new one's."""
    key_mgmt = security.get("key-mgmt")
    if not key_mgmt or key_mgmt.get_string() not in PASSPHRASE_KEY_MGMT:
        # An open profile, or one with WEP, has no password to keep.
        return hotspot_security(password or random_password())
    changes = dict(HOTSPOT_CIPHERS)
    if password:
        changes["psk"] = GLib.Variant("s", password)
        changes["psk-flags"] = GLib.Variant("u", 0)
    return {**security, **changes}


def hotspot_settings(ssid, password, uuid=None):
    """The settings of a WPA2 hotspot that shares this computer's connection, never started on its own."""
    connection = {
        "id": GLib.Variant("s", HOTSPOT_ID),
        "type": GLib.Variant("s", "802-11-wireless"),
        "autoconnect": GLib.Variant("b", False),
    }
    if uuid:
        connection["uuid"] = GLib.Variant("s", uuid)
    return {
        "connection": connection,
        "802-11-wireless": {
            "ssid": GLib.Variant("ay", ssid.encode()),
            "mode": GLib.Variant("s", "ap"),
        },
        SECURITY_GROUP: hotspot_security(password),
        "ipv4": {"method": GLib.Variant("s", "shared")},
        "ipv6": {"method": GLib.Variant("s", "ignore")},
    }


class Connector:
    """One connection attempt driven by NetworkManager signals."""

    def __init__(self, request):
        self.request = request
        self.bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        self.loop = GLib.MainLoop()
        self.settings_path = None
        self.active_path = None
        self.device_reason = 0
        self.created_uuid = None
        self.result = None

    def call(self, path, interface, method, args, reply):
        """Call a NetworkManager method and return its unpacked reply."""
        return self.bus.call_sync(
            NM, path, interface, method, args,
            GLib.VariantType(reply) if reply else None,
            Gio.DBusCallFlags.NONE, -1, None,
        ).unpack()

    def prop(self, path, interface, name):
        """Return a D-Bus property value."""
        return self.call(path, PROPS, "Get", GLib.Variant("(ss)", (interface, name)), "(v)")[0]

    def wifi_device(self):
        """Return the path of the first Wi-Fi device, or None."""
        for path in self.call(NM_PATH, NM, "GetDevices", None, "(ao)")[0]:
            if self.prop(path, NM + ".Device", "DeviceType") == DEVICE_TYPE_WIFI:
                return path
        return None

    def strongest_access_point(self, device, ssid):
        """Return the path of the strongest access point for an SSID, or None."""
        best, best_strength = None, -1
        wanted = ssid.encode()
        for path in self.prop(device, NM + ".Device.Wireless", "AccessPoints"):
            if bytes(self.prop(path, NM + ".AccessPoint", "Ssid")) != wanted:
                continue
            strength = self.prop(path, NM + ".AccessPoint", "Strength")
            if strength > best_strength:
                best, best_strength = path, strength
        return best

    def connection_settings(self):
        """Build the NetworkManager settings for the requested network."""
        ssid = self.request["ssid"]
        password = self.request.get("password") or ""
        hidden = bool(self.request.get("hidden"))
        wireless = {"ssid": GLib.Variant("ay", ssid.encode())}
        if hidden:
            wireless["hidden"] = GLib.Variant("b", True)
        settings = {
            "connection": {
                "id": GLib.Variant("s", ssid),
                "type": GLib.Variant("s", "802-11-wireless"),
            },
            "802-11-wireless": wireless,
        }
        if password:
            security = {"psk": GLib.Variant("s", password)}
            # For a visible network, NetworkManager picks the mode from the access point.
            if hidden:
                security["key-mgmt"] = GLib.Variant("s", "wpa-psk")
            settings[SECURITY_GROUP] = security
        return settings

    def computer_name(self):
        """The computer's name as people gave it, else its host name."""
        try:
            pretty = self.bus.call_sync(
                "org.freedesktop.hostname1", "/org/freedesktop/hostname1", PROPS, "Get",
                GLib.Variant("(ss)", ("org.freedesktop.hostname1", "PrettyHostname")),
                GLib.VariantType("(v)"), Gio.DBusCallFlags.NONE, -1, None,
            ).unpack()[0]
        except GLib.Error:
            pretty = ""
        return pretty or socket.gethostname() or "HyprDora"

    def read_settings(self, path, method, args, settings):
        """Add what a profile's method returns to settings, each value a variant so it goes back as it came."""
        groups = self.bus.call_sync(
            NM, path, NM + ".Settings.Connection", method, args,
            GLib.VariantType("(a{sa{sv}})"), Gio.DBusCallFlags.NONE, -1, None,
        ).get_child_value(0)
        for i in range(groups.n_children()):
            group = groups.get_child_value(i)
            values = settings.setdefault(group.get_child_value(0).get_string(), {})
            entries = group.get_child_value(1)
            for j in range(entries.n_children()):
                entry = entries.get_child_value(j)
                values[entry.get_child_value(0).get_string()] = entry.get_child_value(1).get_variant()

    def update_hotspot(self, path, ssid, password):
        """Change the saved hotspot's name or password if asked, and secure it if it is weaker than a new one."""
        settings = {}
        self.read_settings(path, "GetSettings", None, settings)
        security = settings.get(SECURITY_GROUP, {})
        if not ssid and not password and secured(security, "") == security:
            return
        # Whatever else the profile has, such as a band set with nmcli, stays. The whole profile goes back, so
        # its stored password is read too.
        try:
            self.read_settings(path, "GetSecrets", GLib.Variant("(s)", (SECURITY_GROUP,)), settings)
        except GLib.Error:
            pass
        security = secured(settings.get(SECURITY_GROUP, {}), password)
        if "psk" not in security:
            raise HotspotError("no_password")
        settings[SECURITY_GROUP] = security
        if ssid:
            settings["802-11-wireless"]["ssid"] = GLib.Variant("ay", fitted_ssid(ssid).encode())
        self.call(path, NM + ".Settings.Connection", "Update", GLib.Variant("(a{sa{sv}})", (settings,)), None)

    def start_hotspot(self, device, ssid, password):
        """Turn on the saved hotspot, changed first if asked, or make one named after the computer."""
        uuid = self.request.get("uuid") or ""
        if not uuid:
            settings = hotspot_settings(
                fitted_ssid(ssid or self.computer_name()),
                password or random_password(),
            )
            self.settings_path, self.active_path = self.call(
                NM_PATH, NM, "AddAndActivateConnection",
                GLib.Variant("(a{sa{sv}}oo)", (settings, device, "/")),
                "(oo)",
            )
            # The shell learns the new profile from NetworkManager only later; until then it has this.
            self.created_uuid = self.call(
                self.settings_path, NM + ".Settings.Connection", "GetSettings", None, "(a{sa{sv}})",
            )[0]["connection"]["uuid"]
            return
        path = self.call(
            NM_PATH + "/Settings", NM + ".Settings", "GetConnectionByUuid", GLib.Variant("(s)", (uuid,)), "(o)",
        )[0]
        self.update_hotspot(path, ssid, password)
        self.active_path = self.call(
            NM_PATH, NM, "ActivateConnection", GLib.Variant("(ooo)", (path, device, "/")), "(o)",
        )[0]

    def conclude(self, **result):
        """Record the first result, delete a failed profile and stop the loop."""
        if self.result is not None:
            return
        self.result = result
        if not result.get("ok") and self.settings_path:
            try:
                self.call(self.settings_path, NM + ".Settings.Connection", "Delete", None, None)
            except GLib.Error:
                pass
        self.loop.quit()

    def on_device_state(self, _conn, _sender, _path, _iface, _signal, params):
        _new, _old, reason = params.unpack()
        if reason:
            self.device_reason = reason

    def on_active_state(self, _conn, _sender, _path, _iface, _signal, params):
        state, reason = params.unpack()
        self.handle_active_state(state, reason)

    def handle_active_state(self, state, reason):
        """Conclude when the connection activates or fails."""
        if state == ACTIVE_ACTIVATED:
            if self.created_uuid:
                self.conclude(ok=True, uuid=self.created_uuid)
            else:
                self.conclude(ok=True)
        elif state == ACTIVE_DEACTIVATED:
            wrong_password = not self.request.get("hotspot") and (
                reason in ACTIVE_REASON_WRONG_PASSWORD
                or self.device_reason in DEVICE_REASON_WRONG_PASSWORD
            )
            self.conclude(
                ok=False,
                reason="wrong_password" if wrong_password else "failed",
                activeReason=reason,
                deviceReason=self.device_reason,
            )

    def on_timeout(self):
        self.conclude(ok=False, reason="timeout", deviceReason=self.device_reason)
        return GLib.SOURCE_REMOVE

    def on_terminate(self):
        self.conclude(ok=False, reason="cancelled")
        return GLib.SOURCE_REMOVE

    def run(self):
        """Start the connection and return the result as a dict."""
        hotspot = bool(self.request.get("hotspot"))
        ssid = self.request.get("ssid") or ""
        password = self.request.get("password") or ""
        if not hotspot and not ssid:
            return {"ok": False, "reason": "invalid_request"}
        if hotspot and password and not valid_passphrase(password):
            return {"ok": False, "reason": "invalid_request"}
        device = self.wifi_device()
        if device is None:
            return {"ok": False, "reason": "no_device"}

        self.bus.signal_subscribe(
            NM, NM + ".Device", "StateChanged", device, None,
            Gio.DBusSignalFlags.NONE, self.on_device_state,
        )
        try:
            if hotspot:
                if not self.prop(device, NM + ".Device.Wireless", "WirelessCapabilities") & WIFI_CAPABILITY_AP:
                    return {"ok": False, "reason": "no_access_point"}
                self.start_hotspot(device, ssid, password)
            else:
                hidden = bool(self.request.get("hidden"))
                access_point = "/"
                if not hidden:
                    access_point = self.strongest_access_point(device, ssid)
                    if access_point is None:
                        return {"ok": False, "reason": "not_found"}
                self.settings_path, self.active_path = self.call(
                    NM_PATH, NM, "AddAndActivateConnection",
                    GLib.Variant("(a{sa{sv}}oo)", (self.connection_settings(), device, access_point)),
                    "(oo)",
                )
        except GLib.Error as error:
            return {"ok": False, "reason": "rejected", "detail": error.message}
        except HotspotError as error:
            return {"ok": False, "reason": error.reason}

        self.bus.signal_subscribe(
            NM, NM + ".Connection.Active", "StateChanged", self.active_path, None,
            Gio.DBusSignalFlags.NONE, self.on_active_state,
        )
        GLib.timeout_add_seconds(TIMEOUT_SECONDS, self.on_timeout)
        add_unix_signal(GLib.PRIORITY_DEFAULT, signal.SIGTERM, self.on_terminate)

        # The state may have changed before the subscription.
        try:
            self.handle_active_state(self.prop(self.active_path, NM + ".Connection.Active", "State"), 0)
        except GLib.Error:
            pass
        if self.result is None:
            self.loop.run()
        return self.result


def main():
    """Read the request from stdin and return an exit code."""
    try:
        request = json.loads(sys.stdin.readline())
    except ValueError:
        finish(ok=False, reason="invalid_request")
        return 1
    result = Connector(request).run()
    finish(**result)
    return 0 if result.get("ok") else 1


if __name__ == "__main__":
    sys.exit(main())
