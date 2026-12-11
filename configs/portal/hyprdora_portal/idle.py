"""org.freedesktop.ScreenSaver: applications that keep the computer awake, such as a browser playing a video.

Applications ask here over D-Bus, Flatpaks through xdg-desktop-portal-gtk, while the shell, which dims, locks
and suspends, hears only of Wayland's idle inhibitors. So while anyone asks, the wallpaper's surfaces hold such
an inhibitor (Wallpaper.keep_awake), which Hyprland reports to whoever follows idleness. hypridle would take
the name and keep what it hears to itself; its configuration turns that off.

A locked screen goes idle all the same: a video left playing behind it would otherwise keep a laptop from
suspending until its battery is empty.

The interface also tells whether the screen is locked, which password managers follow to lock themselves. The
shell says so through org.hyprdora.Lock.SetLocked; at the start its marker file tells (shell/services/Lock.qml).

It has a connection to the session bus of its own: a Flatpak allowed to talk to this name may call anything on
the connection that owns it, and the portal's own interfaces are not for applications.
"""

import os
import secrets
import sys
from pathlib import Path

from gi.repository import Gio, GLib

BUS_NAME = "org.freedesktop.ScreenSaver"
# Applications use either path.
PATHS = ("/org/freedesktop/ScreenSaver", "/ScreenSaver")
INTERFACE = """
<node>
  <interface name="org.freedesktop.ScreenSaver">
    <method name="Inhibit">
      <arg type="s" name="application_name" direction="in"/>
      <arg type="s" name="reason_for_inhibit" direction="in"/>
      <arg type="u" name="cookie" direction="out"/>
    </method>
    <method name="UnInhibit">
      <arg type="u" name="cookie" direction="in"/>
    </method>
    <method name="GetActive">
      <arg type="b" name="active" direction="out"/>
    </method>
    <signal name="ActiveChanged">
      <arg type="b" name="active"/>
    </signal>
  </interface>
</node>
"""


def marked_locked():
    """Tells whether the shell has locked the screen, as when this process starts again behind the lock."""
    marker = f"locked-{os.environ.get('HYPRLAND_INSTANCE_SIGNATURE', '')}"
    return (Path(os.environ.get("XDG_RUNTIME_DIR", "")) / "hyprdora" / marker).exists()


class ScreenSaver:
    """Serves the interface, and tells when the computer is to be kept awake."""

    def __init__(self, keep_awake):
        """Takes the name on the session bus.

        Args:
            keep_awake: called with whether to keep the computer awake, after anything that may change it.

        Raises:
            GLib.Error: when the session bus cannot be reached.
        """
        self.keep_awake = keep_awake
        self.locked = marked_locked()
        # Cookies by the connection that asked, with the watch that tells when it goes.
        self.holders = {}
        # Not from 1, or a cookie from before this process started again could let go of another's request.
        self.last_cookie = secrets.randbelow(2**31)
        address = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
        flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
        self.bus = Gio.DBusConnection.new_for_address_sync(address, flags, None, None)
        info = Gio.DBusNodeInfo.new_for_xml(INTERFACE).interfaces[0]
        for path in PATHS:
            self.bus.register_object_with_closures2(path, info, self.on_call, None, None)
        Gio.bus_own_name_on_connection(self.bus, BUS_NAME, Gio.BusNameOwnerFlags.NONE, None, self.on_not_owned)

    def on_not_owned(self, _connection, _name):
        # The bus hands the name over once its owner leaves.
        print(f"hyprdora-portal: {BUS_NAME} is taken, applications cannot keep the screen on", file=sys.stderr)

    def on_call(self, _connection, sender, _path, _interface, method, parameters, invocation):
        if method == "Inhibit":
            invocation.return_value(GLib.Variant("(u)", (self.inhibit(sender),)))
        elif method == "UnInhibit":
            self.release(sender, *parameters.unpack())
            invocation.return_value(None)
        else:
            invocation.return_value(GLib.Variant("(b)", (self.locked,)))

    def inhibit(self, sender):
        """Keeps the computer awake for an application.

        Args:
            sender: the application's connection.

        Returns:
            The cookie it lets go with.
        """
        self.last_cookie += 1
        if sender in self.holders:
            self.holders[sender][1].add(self.last_cookie)
            return self.last_cookie
        # An application that crashed or left without letting go no longer counts.
        watch = Gio.bus_watch_name_on_connection(self.bus, sender, Gio.BusNameWatcherFlags.NONE, None, lambda *_: self.forget(sender))
        self.holders[sender] = (watch, {self.last_cookie})
        self.update()
        return self.last_cookie

    def release(self, sender, cookie):
        """Lets go of one cookie, which only the application that got it can do."""
        _watch, cookies = self.holders.get(sender, (0, set()))
        if cookie in cookies:
            cookies.remove(cookie)
            if not cookies:
                self.forget(sender)

    def forget(self, sender):
        """Lets go of all an application holds."""
        if sender not in self.holders:
            return
        watch, _cookies = self.holders.pop(sender)
        Gio.bus_unwatch_name(watch)
        self.update()

    def update(self):
        """Keeps the computer awake while any application asks, unless the screen is locked."""
        self.keep_awake(bool(self.holders) and not self.locked)

    def set_locked(self, locked):
        """Tells applications that the screen was locked or unlocked."""
        if locked == self.locked:
            return
        self.locked = locked
        self.update()
        for path in PATHS:
            self.bus.emit_signal(None, path, BUS_NAME, "ActiveChanged", GLib.Variant("(b)", (locked,)))
