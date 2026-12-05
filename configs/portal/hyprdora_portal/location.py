"""The user's Geoclue agent, and the location the automatic time zone follows.

Geoclue gives a location only while an agent of the user's, one its configuration allows, answers for it:
HyprDora's is "hyprdora", allowed by /etc/geoclue/conf.d/90-hyprdora.conf. While the shell's location
setting is off, the agent allows no accuracy at all, so no application gets a location and nothing is looked
up. While it is on, every application gets one: a program running as the user names itself to Geoclue, so a
question about it would protect nothing. Flatpak applications ask through the location portal, which keeps
their own permissions.

With the automatic time zone on as well, a client of its own asks for a city's accuracy and hears again only
after a move of more than 15 km. Each location goes to the shell, which finds the zone and sets it.

Geoclue leaves when unused for a minute and starts again for the next client, forgetting the agent, so the
agent is added again whenever Geoclue appears.
"""

import json
import os
import sys
from pathlib import Path

from gi.repository import Gio, GLib

GEOCLUE = "org.freedesktop.GeoClue2"
MANAGER_PATH = "/org/freedesktop/GeoClue2/Manager"
AGENT_PATH = "/org/freedesktop/GeoClue2/Agent"
AGENT_ID = "hyprdora"
AGENT = """
<node>
  <interface name="org.freedesktop.GeoClue2.Agent">
    <method name="AuthorizeApp">
      <arg type="s" name="desktop_id" direction="in"/>
      <arg type="u" name="req_accuracy_level" direction="in"/>
      <arg type="b" name="authorized" direction="out"/>
      <arg type="u" name="allowed_accuracy_level" direction="out"/>
    </method>
    <property name="MaxAccuracyLevel" type="u" access="read"/>
  </interface>
</node>
"""
# Geoclue's accuracy levels.
NONE = 0
CITY = 4
EXACT = 8
# A move smaller than this, in metres, is not reported.
DISTANCE = 15000


def configured():
    """Reads the location settings from the shell's settings.

    Returns:
        Whether the location is on, and whether the time zone follows it.
    """
    folder = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    try:
        values = json.loads((folder / "hyprdora" / "settings.json").read_text())
    except (OSError, ValueError):
        return False, False
    if not isinstance(values, dict):
        return False, False
    return values.get("location") is True, values.get("automaticTimezone") is True


class Location:
    """Answers Geoclue as the user's agent, and follows the location for the time zone while asked to."""

    def __init__(self, enabled, follow):
        self.enabled = enabled
        self.follow = follow
        self.client = None
        self.subscription = 0
        self.last = None
        try:
            self.bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        except GLib.Error as error:
            print(f"hyprdora-portal: location: {error.message}", file=sys.stderr)
            self.bus = None
            return
        info = Gio.DBusNodeInfo.new_for_xml(AGENT).interfaces[0]
        self.bus.register_object_with_closures2(AGENT_PATH, info, self.on_call, self.on_property, None)
        Gio.bus_watch_name_on_connection(self.bus, GEOCLUE, Gio.BusNameWatcherFlags.NONE, self.on_appeared, self.on_vanished)

    def configure(self, enabled, follow):
        """Applies the shell's settings.

        Args:
            enabled: whether applications may have the location.
            follow: whether the time zone follows it.
        """
        if self.bus is None:
            return
        if enabled != self.enabled:
            self.enabled = enabled
            changed = {"MaxAccuracyLevel": GLib.Variant("u", self.max_accuracy())}
            self.bus.emit_signal(None, AGENT_PATH, "org.freedesktop.DBus.Properties", "PropertiesChanged", GLib.Variant("(sa{sv}as)", ("org.freedesktop.GeoClue2.Agent", changed, [])))
        self.follow = follow
        if self.enabled and self.follow:
            if self.client is None:
                self.start()
            elif self.last:
                # The shell may have restarted since, and missed it.
                self.tell_shell(*self.last)
        else:
            self.stop()

    def max_accuracy(self):
        return EXACT if self.enabled else NONE

    def on_call(self, _connection, _sender, _path, _interface, _method, parameters, invocation):
        # Geoclue alone may call here: the system bus lets only its user reach this path.
        _desktop_id, requested = parameters.unpack()
        invocation.return_value(GLib.Variant("(bu)", (self.enabled, min(requested, self.max_accuracy()))))

    def on_property(self, _connection, _sender, _path, _interface, _name):
        return GLib.Variant("u", self.max_accuracy())

    def on_appeared(self, connection, _name, _owner):
        connection.call(GEOCLUE, MANAGER_PATH, f"{GEOCLUE}.Manager", "AddAgent", GLib.Variant("(s)", (AGENT_ID,)), None, Gio.DBusCallFlags.NONE, -1, None, self.on_added)

    def on_added(self, connection, result):
        try:
            connection.call_finish(result)
        except GLib.Error as error:
            print(f"hyprdora-portal: location agent: {error.message}", file=sys.stderr)
            return
        if self.enabled and self.follow and self.client is None:
            self.start()

    def on_vanished(self, _connection, _name):
        self.forget()

    def call(self, path, interface, method, parameters, reply, callback):
        self.bus.call(GEOCLUE, path, interface, method, parameters, GLib.VariantType(reply) if reply else None, Gio.DBusCallFlags.NONE, -1, None, callback)

    def start(self):
        """Starts a client of its own, at a city's accuracy."""
        self.client = ""

        def on_client(connection, result):
            try:
                (path,) = connection.call_finish(result).unpack()
            except GLib.Error as error:
                print(f"hyprdora-portal: location client: {error.message}", file=sys.stderr)
                self.client = None
                return
            if self.client != "" or not (self.enabled and self.follow):
                # Turned off, or started again, while this one was being made.
                self.call(MANAGER_PATH, f"{GEOCLUE}.Manager", "DeleteClient", GLib.Variant("(o)", (path,)), None, None)
                return
            self.client = path
            self.subscription = connection.signal_subscribe(GEOCLUE, f"{GEOCLUE}.Client", "LocationUpdated", path, None, Gio.DBusSignalFlags.NONE, self.on_updated)
            for name, value in (("DesktopId", GLib.Variant("s", AGENT_ID)), ("RequestedAccuracyLevel", GLib.Variant("u", CITY)), ("DistanceThreshold", GLib.Variant("u", DISTANCE))):
                self.call(path, "org.freedesktop.DBus.Properties", "Set", GLib.Variant("(ssv)", (f"{GEOCLUE}.Client", name, value)), None, None)
            self.call(path, f"{GEOCLUE}.Client", "Start", None, None, self.on_started)

        self.call(MANAGER_PATH, f"{GEOCLUE}.Manager", "CreateClient", None, "(o)", on_client)

    def on_started(self, connection, result):
        try:
            connection.call_finish(result)
        except GLib.Error as error:
            print(f"hyprdora-portal: location start: {error.message}", file=sys.stderr)
            self.stop()

    def stop(self):
        """Stops and lets go of its client, if it has one."""
        if self.client:
            self.call(MANAGER_PATH, f"{GEOCLUE}.Manager", "DeleteClient", GLib.Variant("(o)", (self.client,)), None, None)
        self.forget()

    def forget(self):
        if self.subscription:
            self.bus.signal_unsubscribe(self.subscription)
        self.subscription = 0
        self.client = None
        self.last = None

    def on_updated(self, connection, _sender, _path, _interface, _signal, parameters):
        _old, new = parameters.unpack()

        def on_values(connection, result):
            try:
                (values,) = connection.call_finish(result).unpack()
            except GLib.Error as error:
                print(f"hyprdora-portal: location: {error.message}", file=sys.stderr)
                return
            self.last = (values["Latitude"], values["Longitude"], values["Accuracy"])
            self.tell_shell(*self.last)

        self.call(new, "org.freedesktop.DBus.Properties", "GetAll", GLib.Variant("(s)", (f"{GEOCLUE}.Location",)), "(a{sv})", on_values)

    def tell_shell(self, latitude, longitude, accuracy):
        """Hands a location to the shell, which sets the time zone for it.

        Args:
            latitude: degrees.
            longitude: degrees.
            accuracy: metres.
        """
        command = ["qs", "-c", "hyprdora", "ipc", "call", "location", "located", f"{latitude:.4f}", f"{longitude:.4f}", f"{accuracy:.0f}"]
        try:
            Gio.Subprocess.new(command, Gio.SubprocessFlags.STDOUT_SILENCE)
        except GLib.Error as error:
            print(f"hyprdora-portal: location to the shell: {error.message}", file=sys.stderr)
