#!/usr/bin/python3
"""HyprDora's portal backend: the wallpaper, the accent color, and applications in the background.

It draws the wallpaper on every monitor from the start of the session (hyprdora_portal.wallpaper), so the
wallpaper stays while the shell restarts. The shell keeps the choice in its settings, read here at the start,
and calls org.hyprdora.Wallpaper.Show when it changes, with its Hyprland instance, as only the shell of
this portal's Hyprland may change it.

xdg-desktop-portal forwards org.freedesktop.portal.Wallpaper calls here, for example from
"Set as Background" in Nautilus or Loupe. The image goes to the shell, which keeps it and has it shown.

It also answers the accent color for org.freedesktop.portal.Settings, which libadwaita applications read
their accent from, Flatpaks among them. xdg-desktop-portal-gtk gives the dark style but no accent, so without
this they stay blue. The accent is GNOME's setting, org.gnome.desktop.interface accent-color, green in
HyprDora; libadwaita takes the nearest of its own accents, so it is given as GNOME draws it. Every other
setting comes from xdg-desktop-portal-gtk.

For org.freedesktop.portal.Background, which Flatpak applications ask to start at login and to run without
a window, xdg-desktop-portal does most itself: it keeps each application's permission, writes the autostart
entry, and watches the running Flatpak instances. It needs three things from here: each application's state
in the compositor (GetAppState: a window, or the focused one), a signal when that changes
(RunningApplicationsChanged, from Hyprland's events), and asking the user about an application found running
without a window (NotifyBackground, a notification to allow it, forbid it, or let it be this time). A window
belongs to a Flatpak application by its cgroup, app-flatpak-<app id>-<n>.scope, as its class may differ.
The portal asks every few seconds while applications change, so the service stays for the session rather
than leaving when idle.

It is also the user's Geoclue agent, which lets applications have the location only while the shell's setting
allows it, and it follows the location for the automatic time zone (hyprdora_portal.location). The shell
calls org.hyprdora.Location.Configure when either setting changes.

It is org.freedesktop.ScreenSaver as well, where applications ask for the screen to stay on, as while a video
plays, and learn whether it is locked (hyprdora_portal.idle). The shell calls org.hyprdora.Lock.SetLocked when
it locks and unlocks.

QML cannot export a D-Bus object, so this small service does it. It runs as hyprdora-portal.service for the
session, which brings it back after a crash.
"""

import json
import os
import re
import shutil
import socket
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse

from gi.repository import Gio, GLib
from hyprdora_portal import idle
from hyprdora_portal import location as geoclue

BUS_NAME = "org.freedesktop.impl.portal.desktop.hyprdora"
OBJECT_PATH = "/org/freedesktop/portal/desktop"
INTERFACE = """
<node>
  <interface name="org.freedesktop.impl.portal.Settings">
    <method name="ReadAll">
      <arg type="as" name="namespaces" direction="in"/>
      <arg type="a{sa{sv}}" name="value" direction="out"/>
    </method>
    <method name="Read">
      <arg type="s" name="namespace" direction="in"/>
      <arg type="s" name="key" direction="in"/>
      <arg type="v" name="value" direction="out"/>
    </method>
    <signal name="SettingChanged">
      <arg type="s" name="namespace"/>
      <arg type="s" name="key"/>
      <arg type="v" name="value"/>
    </signal>
    <property name="version" type="u" access="read"/>
  </interface>
  <interface name="org.freedesktop.impl.portal.Background">
    <method name="GetAppState">
      <arg type="a{sv}" name="apps" direction="out"/>
    </method>
    <method name="NotifyBackground">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="name" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
    <method name="EnableAutostart">
      <arg type="s" name="app_id" direction="in"/>
      <arg type="b" name="enable" direction="in"/>
      <arg type="as" name="commandline" direction="in"/>
      <arg type="u" name="flags" direction="in"/>
      <arg type="b" name="result" direction="out"/>
    </method>
    <signal name="RunningApplicationsChanged"/>
  </interface>
  <interface name="org.freedesktop.impl.portal.Wallpaper">
    <method name="SetWallpaperURI">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="uri" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
    </method>
  </interface>
  <interface name="org.hyprdora.Location">
    <method name="Configure">
      <arg type="b" name="enabled" direction="in"/>
      <arg type="b" name="follow" direction="in"/>
      <arg type="s" name="instance" direction="in"/>
    </method>
  </interface>
  <interface name="org.hyprdora.Lock">
    <method name="SetLocked">
      <arg type="b" name="locked" direction="in"/>
      <arg type="s" name="instance" direction="in"/>
    </method>
  </interface>
  <interface name="org.hyprdora.Wallpaper">
    <method name="Show">
      <arg type="s" name="path" direction="in"/>
      <arg type="s" name="instance" direction="in"/>
      <arg type="b" name="shown" direction="out"/>
    </method>
  </interface>
</node>
"""
REQUEST = """
<node>
  <interface name="org.freedesktop.impl.portal.Request">
    <method name="Close"/>
  </interface>
</node>
"""
BACKGROUND = "org.freedesktop.impl.portal.Background"
# Portal response codes.
SUCCESS = 0
CANCELLED = 1
FAILED = 2
SETTINGS_VERSION = 2
# Application states for GetAppState.
RUNNING = 1
ACTIVE = 2
# Choices for NotifyBackground.
FORBID = 0
ALLOW = 1
ALLOW_ONCE = 2
# Hyprland's events that change which applications have windows, or the focused one.
WINDOW_EVENTS = {"openwindow", "closewindow", "activewindowv2"}
# Several events come together, as when a window opens and takes the focus.
SETTLE_MS = 300
FLATPAK_SCOPE = re.compile(r"app-flatpak-(.+)-\d+\.scope")
NOTIFICATIONS = "org.freedesktop.Notifications"
NOTIFICATIONS_PATH = "/org/freedesktop/Notifications"
LABELS = {
    "en": {
        "title": "Running in the background",
        "body": "{name} is running with no window open.",
        "allow": "Allow",
        "forbid": "Forbid",
    },
    "pl": {
        "title": "Działa w tle",
        "body": "{name} działa bez otwartego okna.",
        "allow": "Zezwól",
        "forbid": "Zabroń",
    },
}
APPEARANCE = "org.freedesktop.appearance"
# GNOME's accents as libadwaita draws them, by their name in accent-color.
ACCENTS = {
    "blue": "#3584e4",
    "teal": "#2190a4",
    "green": "#3a944a",
    "yellow": "#c88800",
    "orange": "#ed5b00",
    "red": "#e62d42",
    "pink": "#d56199",
    "purple": "#9141ac",
    "slate": "#6f8396",
}


def kept_copy(path):
    """Copies a file from the runtime directory, which is cleared at logout, to a lasting place.

    Args:
        path: image path given by the portal.

    Returns:
        A path that stays valid across sessions.
    """
    runtime = os.environ.get("XDG_RUNTIME_DIR", "/run/user")
    if not path.startswith(runtime + "/"):
        return path
    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    folder = data / "hyprdora" / "wallpapers"
    folder.mkdir(parents=True, exist_ok=True)
    target = folder / Path(path).name
    shutil.copyfile(path, target)
    return str(target)


def set_wallpaper(uri, options):
    """Hands an image to the shell.

    Args:
        uri: file URI of the image.
        options: portal options; "set-on" may name the lock screen only.

    Returns:
        A portal response code.
    """
    if options.get("set-on", "both") == "lockscreen":
        return FAILED
    parsed = urlparse(uri)
    if parsed.scheme != "file":
        return FAILED
    try:
        path = kept_copy(unquote(parsed.path))
        result = subprocess.run(
            ["qs", "-c", "hyprdora", "ipc", "call", "wallpaper", "set", path],
            capture_output=True,
            text=True,
            timeout=10,
            check=False,
        )
    except (OSError, subprocess.SubprocessError) as error:
        print(f"hyprdora-portal: {error}", file=sys.stderr)
        return FAILED
    return SUCCESS if result.stdout.strip() == "true" else FAILED


def accent():
    """Reads GNOME's accent setting.

    Returns:
        The accent as the portal gives it: red, green and blue from 0 to 1.
    """
    name = Gio.Settings.new("org.gnome.desktop.interface").get_string("accent-color")
    color = ACCENTS.get(name, ACCENTS["green"])
    return GLib.Variant("(ddd)", tuple(int(color[i : i + 2], 16) / 255 for i in (1, 3, 5)))


def label(key):
    """Returns a text in the session language.

    Args:
        key: text name in LABELS.

    Returns:
        The translated text, English when the language has none.
    """
    for variable in ("LC_ALL", "LC_MESSAGES", "LANG"):
        value = os.environ.get(variable, "")
        if value:
            return LABELS.get(value.split("_")[0], LABELS["en"])[key]
    return LABELS["en"][key]


def hyprland(command):
    """Asks Hyprland through its request socket.

    Args:
        command: such as "j/clients".

    Returns:
        The parsed JSON reply, or None when Hyprland cannot be reached.
    """
    path = Path(os.environ.get("XDG_RUNTIME_DIR", "")) / "hypr" / os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "") / ".socket.sock"
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
            connection.settimeout(2)
            connection.connect(str(path))
            connection.sendall(command.encode())
            reply = b""
            while chunk := connection.recv(65536):
                reply += chunk
        return json.loads(reply)
    except (OSError, ValueError) as error:
        print(f"hyprdora-portal: Hyprland {command}: {error}", file=sys.stderr)
        return None


def flatpak_app(pid):
    """Finds the Flatpak application a process belongs to.

    Args:
        pid: process id.

    Returns:
        The application id, or None for a process outside Flatpak.
    """
    try:
        found = FLATPAK_SCOPE.search(Path(f"/proc/{pid}/cgroup").read_text())
    except OSError:
        return None
    return found.group(1) if found else None


def app_states():
    """Reads which applications have windows, and which has the focused one.

    Returns:
        GetAppState's reply: each application id with its state. An application with no window is left out,
        which the portal takes as running in the background.
    """
    states = {}
    clients = hyprland("j/clients") or []
    focused = (hyprland("j/activewindow") or {}).get("address")
    for client in clients:
        app = flatpak_app(client.get("pid", 0)) or client.get("initialClass") or client.get("class")
        if app:
            states[app] = max(states.get(app, 0), ACTIVE if client.get("address") == focused else RUNNING)
    return GLib.Variant("(a{sv})", ({app: GLib.Variant("u", state) for app, state in states.items()},))


class Notice:
    """Asks the user, by a notification, about an application running in the background.

    The answer goes back to the portal when an action is chosen; a notification dismissed or closed by the
    portal lets the application be this time.
    """

    def __init__(self, connection, invocation, handle, app_id, name):
        self.connection = connection
        self.invocation = invocation
        self.handle = handle
        self.id = 0
        self.subscriptions = [
            connection.signal_subscribe(NOTIFICATIONS, NOTIFICATIONS, signal, NOTIFICATIONS_PATH, None, Gio.DBusSignalFlags.NONE, self.on_signal)
            for signal in ("ActionInvoked", "NotificationClosed")
        ]
        info = Gio.DBusNodeInfo.new_for_xml(REQUEST).interfaces[0]
        self.request = connection.register_object_with_closures2(handle, info, self.on_close, None, None)
        actions = ["allow", label("allow"), "forbid", label("forbid")]
        connection.call(
            NOTIFICATIONS,
            NOTIFICATIONS_PATH,
            NOTIFICATIONS,
            "Notify",
            GLib.Variant(
                "(susssasa{sv}i)",
                (name, 0, app_id, label("title"), label("body").format(name=name), actions, {"desktop-entry": GLib.Variant("s", app_id)}, 0),
            ),
            GLib.VariantType("(u)"),
            Gio.DBusCallFlags.NONE,
            -1,
            None,
            self.on_shown,
        )

    def on_shown(self, connection, result):
        try:
            (self.id,) = connection.call_finish(result).unpack()
        except GLib.Error as error:
            print(f"hyprdora-portal: notification: {error.message}", file=sys.stderr)
            self.finish(FAILED, ALLOW_ONCE)

    def on_signal(self, _connection, _sender, _path, _interface, signal, parameters):
        values = parameters.unpack()
        if values[0] != self.id or self.invocation is None:
            return
        if signal == "ActionInvoked":
            self.finish(SUCCESS, ALLOW if values[1] == "allow" else FORBID if values[1] == "forbid" else ALLOW_ONCE)
        else:
            self.finish(SUCCESS, ALLOW_ONCE)

    def on_close(self, _connection, _sender, _path, _interface, _method, _parameters, invocation):
        if self.id:
            self.connection.call(NOTIFICATIONS, NOTIFICATIONS_PATH, NOTIFICATIONS, "CloseNotification", GLib.Variant("(u)", (self.id,)), None, Gio.DBusCallFlags.NONE, -1, None, None)
        invocation.return_value(None)
        self.finish(CANCELLED, ALLOW_ONCE)

    def finish(self, response, choice):
        """Answers the portal once, and lets go of the notification and the request."""
        if self.invocation is None:
            return
        self.invocation.return_value(GLib.Variant("(ua{sv})", (response, {"result": GLib.Variant("u", choice)})))
        self.invocation = None
        for subscription in self.subscriptions:
            self.connection.signal_unsubscribe(subscription)
        self.connection.unregister_object(self.request)


def watch_windows(connection):
    """Emits RunningApplicationsChanged when Hyprland's windows open, close or change focus.

    Hyprland's event socket gives a line per event; the signal waits for a burst to settle. When the socket
    closes, as Hyprland ends with the session, the watch ends.

    Args:
        connection: the session bus.

    Returns:
        The socket connection, which must be kept while watching, or None when Hyprland cannot be reached.
    """
    path = Path(os.environ.get("XDG_RUNTIME_DIR", "")) / "hypr" / os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "") / ".socket2.sock"
    pending = {"source": 0}

    def emit():
        pending["source"] = 0
        connection.emit_signal(None, OBJECT_PATH, BACKGROUND, "RunningApplicationsChanged", None)
        return GLib.SOURCE_REMOVE

    def on_line(stream, result):
        line, _length = stream.read_line_finish_utf8(result)
        if line is None:
            print("hyprdora-portal: Hyprland's events ended", file=sys.stderr)
            return
        if line.split(">>", 1)[0] in WINDOW_EVENTS and not pending["source"]:
            pending["source"] = GLib.timeout_add(SETTLE_MS, emit)
        stream.read_line_async(GLib.PRIORITY_DEFAULT, None, on_line)

    try:
        events = Gio.SocketClient().connect(Gio.UnixSocketAddress.new(str(path)), None)
    except GLib.Error as error:
        print(f"hyprdora-portal: Hyprland's events: {error.message}", file=sys.stderr)
        return None
    stream = Gio.DataInputStream.new(events.get_input_stream())
    stream.read_line_async(GLib.PRIORITY_DEFAULT, None, on_line)
    return events


def wanted(namespace, patterns):
    """Tells whether ReadAll asks for a namespace.

    Args:
        namespace: a settings namespace.
        patterns: namespaces asked for, each whole or ending in "*"; none means all.

    Returns:
        True when the namespace is asked for.
    """
    if not patterns:
        return True
    return any(namespace.startswith(p[:-1]) if p.endswith("*") else namespace == p for p in patterns)


def main():
    """Draws the wallpaper, registers the portal backend on the session bus and serves calls for the session.

    Returns:
        The exit status: 1 when the connection to Hyprland failed, so the service starts again; 0 when Hyprland
        closed it, as at the end of the session.
    """
    loop = GLib.MainLoop()
    kept = {"status": 0}

    def on_lost(failed):
        kept["status"] = 1 if failed else 0
        loop.quit()

    wallpaper = None
    if os.environ.get("WAYLAND_DISPLAY"):
        # Imported here, so the accent color and the applications in the background are still served when the
        # wallpaper cannot be drawn, as without pywayland.
        try:
            from hyprdora_portal.wallpaper import Wallpaper, configured

            wallpaper = Wallpaper(configured(), on_lost)
        except (ImportError, ValueError) as error:
            print(f"hyprdora-portal: wallpaper: {error}", file=sys.stderr)

    screensaver = None
    if wallpaper is not None:
        # Without the wallpaper's surfaces nothing could keep the screen on, so the name is left alone.
        try:
            screensaver = idle.ScreenSaver(wallpaper.keep_awake)
        except GLib.Error as error:
            print(f"hyprdora-portal: screen saver: {error.message}", file=sys.stderr)

    location = geoclue.Location(*geoclue.configured())

    def on_call(connection, _sender, _path, _interface, method, parameters, invocation):
        if method == "GetAppState":
            invocation.return_value(app_states())
        elif method == "NotifyBackground":
            handle, app_id, name = parameters.unpack()
            Notice(connection, invocation, handle, app_id, name)
        elif method == "EnableAutostart":
            # Deprecated, and no longer called: xdg-desktop-portal writes the autostart entry itself.
            invocation.return_value(GLib.Variant("(b)", (False,)))
        elif method == "Show":
            # A nested Hyprland's shell, in a test or make dev, shares the session bus but not the monitors.
            path, instance = parameters.unpack()
            shown = wallpaper is not None and instance == os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and wallpaper.show(path)
            invocation.return_value(GLib.Variant("(b)", (shown,)))
        elif method == "Configure":
            # As for Show: a nested shell's settings are not the session's.
            enabled, follow, instance = parameters.unpack()
            if instance == os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
                location.configure(enabled, follow)
            invocation.return_value(None)
        elif method == "SetLocked":
            # As for Show: a nested shell's lock is not the session's.
            locked, instance = parameters.unpack()
            if screensaver is not None and instance == os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
                screensaver.set_locked(locked)
            invocation.return_value(None)
        elif method == "SetWallpaperURI":
            _handle, _app_id, _window, uri, options = parameters.unpack()
            invocation.return_value(GLib.Variant("(u)", (set_wallpaper(uri, options),)))
        elif method == "ReadAll":
            (patterns,) = parameters.unpack()
            found = {APPEARANCE: {"accent-color": accent()}} if wanted(APPEARANCE, patterns) else {}
            invocation.return_value(GLib.Variant("(a{sa{sv}})", (found,)))
        elif method == "Read":
            namespace, key = parameters.unpack()
            if (namespace, key) == (APPEARANCE, "accent-color"):
                invocation.return_value(GLib.Variant("(v)", (accent(),)))
            else:
                # xdg-desktop-portal then asks the next backend, xdg-desktop-portal-gtk.
                invocation.return_dbus_error("org.freedesktop.portal.Error.NotFound", f"{namespace} {key}")
        else:
            invocation.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)

    def on_property(_connection, _sender, _path, _interface, _name):
        return GLib.Variant("u", SETTINGS_VERSION)

    def on_bus(connection, _name):
        for info in Gio.DBusNodeInfo.new_for_xml(INTERFACE).interfaces:
            connection.register_object_with_closures2(OBJECT_PATH, info, on_call, on_property, None)
        kept["events"] = watch_windows(connection)

    Gio.bus_own_name(Gio.BusType.SESSION, BUS_NAME, Gio.BusNameOwnerFlags.NONE, on_bus, None, lambda *_: loop.quit())
    loop.run()
    return kept["status"]


if __name__ == "__main__":
    sys.exit(main())
