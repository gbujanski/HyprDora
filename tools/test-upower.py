"""UPower for tools/nested-test.sh with UPOWER: a laptop's battery on the test's own system bus.

The battery, BAT0, is at 85% and charging from mains power, with a charge limit at 50 and 90 that is off; the
display device follows it. The test's body changes it through an interface of the test's own on the battery,
org.hyprdora.Test, whose Set(name, value) sets one of the battery's properties, and Mains(bool) plugs mains
power in or out. EnableChargeThreshold, which the shell calls, only notes the value.

Usage: test-upower.py, once the test's system bus is DBUS_SYSTEM_BUS_ADDRESS; it prints "ready" once it owns
its name.
"""

import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

NAME = "org.freedesktop.UPower"
ROOT = "/org/freedesktop/UPower"
BATTERY = f"{ROOT}/devices/battery_BAT0"
MAINS = f"{ROOT}/devices/line_power_AC"
DISPLAY = f"{ROOT}/devices/DisplayDevice"

# The properties Quickshell and the shell read, with their D-Bus types.
DEVICE_TYPES = {
    "NativePath": "s",
    "Vendor": "s",
    "Model": "s",
    "Type": "u",
    "PowerSupply": "b",
    "Online": "b",
    "IsPresent": "b",
    "IsRechargeable": "b",
    "State": "u",
    "Percentage": "d",
    "Energy": "d",
    "EnergyFull": "d",
    "EnergyFullDesign": "d",
    "EnergyRate": "d",
    "TimeToEmpty": "x",
    "TimeToFull": "x",
    "Capacity": "d",
    "IconName": "s",
    "ChargeThresholdSupported": "b",
    "ChargeThresholdEnabled": "b",
    "ChargeThresholdSettingsSupported": "u",
    "ChargeStartThreshold": "u",
    "ChargeEndThreshold": "u",
}

INTROSPECTION = f"""
<node>
  <interface name="org.freedesktop.UPower">
    <method name="EnumerateDevices"><arg type="ao" direction="out"/></method>
    <method name="GetDisplayDevice"><arg type="o" direction="out"/></method>
    <method name="GetCriticalAction"><arg type="s" direction="out"/></method>
    <signal name="DeviceAdded"><arg type="o"/></signal>
    <signal name="DeviceRemoved"><arg type="o"/></signal>
    <property name="DaemonVersion" type="s" access="read"/>
    <property name="OnBattery" type="b" access="read"/>
    <property name="LidIsClosed" type="b" access="read"/>
    <property name="LidIsPresent" type="b" access="read"/>
  </interface>
  <interface name="org.freedesktop.UPower.Device">
    <method name="Refresh"/>
    <method name="EnableChargeThreshold"><arg type="b" direction="in"/></method>
    {"".join(f'<property name="{key}" type="{kind}" access="read"/>' for key, kind in DEVICE_TYPES.items())}
  </interface>
  <interface name="org.hyprdora.Test">
    <method name="Set"><arg type="s" direction="in"/><arg type="v" direction="in"/></method>
    <method name="Mains"><arg type="b" direction="in"/></method>
  </interface>
</node>
"""

battery = {
    "NativePath": "BAT0",
    "Vendor": "Test",
    "Model": "Test battery",
    "Type": 2,
    "PowerSupply": True,
    "Online": False,
    "IsPresent": True,
    "IsRechargeable": True,
    "State": 1,
    "Percentage": 85.0,
    "Energy": 42.5,
    "EnergyFull": 50.0,
    "EnergyFullDesign": 55.0,
    "EnergyRate": 20.0,
    "TimeToEmpty": 0,
    "TimeToFull": 1350,
    "Capacity": 90.9,
    "IconName": "battery-full-charging-symbolic",
    "ChargeThresholdSupported": True,
    "ChargeThresholdEnabled": False,
    "ChargeThresholdSettingsSupported": 7,
    "ChargeStartThreshold": 50,
    "ChargeEndThreshold": 90,
}
mains = dict(battery, NativePath="AC", Type=1, PowerSupply=True, Online=True, IsPresent=False, ChargeThresholdSupported=False)
daemon = {"DaemonVersion": "1.91.5", "OnBattery": False, "LidIsClosed": False, "LidIsPresent": True}
devices = {BATTERY: battery, MAINS: mains, DISPLAY: battery}
connection = None


def changed(path, interface, values):
    """Emits PropertiesChanged for the values given."""
    types = DEVICE_TYPES | {"DaemonVersion": "s", "OnBattery": "b", "LidIsClosed": "b", "LidIsPresent": "b"}
    variants = {key: GLib.Variant(types[key], value) for key, value in values.items()}
    connection.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged", GLib.Variant("(sa{sv}as)", (interface, variants, [])))


def set_battery(values):
    """Changes the battery and the display device, which shows it, and says so for both."""
    battery.update(values)
    for path in (BATTERY, DISPLAY):
        changed(path, "org.freedesktop.UPower.Device", values)


def call(_connection, _sender, path, interface, method, parameters, invocation):
    """Answers the daemon's, a device's and the test's methods."""
    if method == "EnumerateDevices":
        invocation.return_value(GLib.Variant("(ao)", ([MAINS, BATTERY],)))
    elif method == "GetDisplayDevice":
        invocation.return_value(GLib.Variant("(o)", (DISPLAY,)))
    elif method == "GetCriticalAction":
        invocation.return_value(GLib.Variant("(s)", ("PowerOff",)))
    elif method == "EnableChargeThreshold" and path == BATTERY:
        set_battery({"ChargeThresholdEnabled": parameters.unpack()[0]})
        invocation.return_value(None)
    elif method == "Set" and path == BATTERY:
        key, value = parameters.unpack()
        if key not in DEVICE_TYPES:
            invocation.return_dbus_error("org.hyprdora.Test.Error", f"no property {key}")
            return
        set_battery({key: GLib.Variant(DEVICE_TYPES[key], value).unpack()})
        invocation.return_value(None)
    elif method == "Mains" and path == BATTERY:
        online = parameters.unpack()[0]
        mains["Online"] = online
        daemon["OnBattery"] = not online
        changed(MAINS, "org.freedesktop.UPower.Device", {"Online": online})
        changed(ROOT, "org.freedesktop.UPower", {"OnBattery": not online})
        invocation.return_value(None)
    elif method == "Refresh":
        invocation.return_value(None)
    else:
        invocation.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", f"{interface}.{method} is not here")


def get(_connection, _sender, path, interface, key):
    """Returns a property of the daemon or of a device."""
    if interface == "org.freedesktop.UPower":
        kinds = {"DaemonVersion": "s", "OnBattery": "b", "LidIsClosed": "b", "LidIsPresent": "b"}
        return GLib.Variant(kinds[key], daemon[key])
    return GLib.Variant(DEVICE_TYPES[key], devices[path][key])


def acquired(bus, _name):
    """Exports the daemon and its devices once the bus is there."""
    global connection
    connection = bus
    info = Gio.DBusNodeInfo.new_for_xml(INTROSPECTION)
    upower, device, test = (info.lookup_interface(name) for name in ("org.freedesktop.UPower", "org.freedesktop.UPower.Device", "org.hyprdora.Test"))
    bus.register_object(ROOT, upower, call, get, None)
    for path in devices:
        bus.register_object(path, device, call, get, None)
    bus.register_object(BATTERY, test, call, None, None)


def owned(_bus, _name):
    """Tells the test that UPower answers."""
    print("ready", flush=True)


def lost(_bus, _name):
    """Ends when the name cannot be owned, as when the bus is gone."""
    sys.exit(1)


Gio.bus_own_name(Gio.BusType.SYSTEM, NAME, Gio.BusNameOwnerFlags.NONE, acquired, owned, lost)
GLib.MainLoop().run()
