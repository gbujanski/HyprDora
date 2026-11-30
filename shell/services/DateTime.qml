pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The system's time zone and clock, through systemd's timedated, as timedatectl reaches it: the zone, the
// time from the network (NTP), and the time set by hand while that is off. A change asks for an
// administrator's password, as timedated's polkit rules have it; the shell's own clocks follow a new zone at
// once. Read when the settings show it.
Singleton {
    id: root

    property string timezone: ""
    property bool ntp: false
    property bool ntpSynchronized: false
    // Whether an NTP service is installed for the switch to turn on.
    property bool canNtp: false
    // Every zone, such as Europe/Warsaw, read when a zone is being chosen.
    property var zones: []
    property bool busy: false
    property string error: ""

    /** Reads the zone and the clock's state again. */
    function refresh() {
        if (!reader.running)
            reader.running = true;
    }

    /** Reads the list of zones, once. */
    function loadZones() {
        if (zones.length === 0 && !zoneReader.running)
            zoneReader.running = true;
    }

    /**
     * Sets the system's time zone.
     * @param {string} zone  such as Europe/Warsaw
     */
    function setTimezone(zone) {
        run("timezone", ["timedatectl", "set-timezone", zone]);
    }

    /**
     * Turns the time from the network on or off.
     * @param {bool} on  whether the clock follows the network
     */
    function setNtp(on) {
        run("ntp", ["timedatectl", "set-ntp", on ? "true" : "false"]);
    }

    /**
     * Sets the clock by hand, while the time from the network is off.
     * @param {date} day  the date
     * @param {int} minutes  the time, in minutes after midnight
     */
    function setTime(day, minutes) {
        const hh = String(Math.floor(minutes / 60)).padStart(2, "0");
        const mm = String(minutes % 60).padStart(2, "0");
        run("time", ["timedatectl", "set-time", `${CalendarEvents.key(day)} ${hh}:${mm}:00`]);
    }

    function run(action, command) {
        if (writer.running)
            return;
        busy = true;
        error = "";
        writer.action = action;
        writer.command = command;
        writer.running = true;
    }

    // key=value lines.
    Process {
        id: reader

        command: ["timedatectl", "show", "-p", "Timezone", "-p", "NTP", "-p", "NTPSynchronized", "-p", "CanNTP"]

        stdout: StdioCollector {
            onStreamFinished: {
                const values = {};
                for (const line of text.split("\n")) {
                    const at = line.indexOf("=");
                    if (at > 0)
                        values[line.slice(0, at)] = line.slice(at + 1);
                }
                root.timezone = values.Timezone ?? "";
                root.ntp = values.NTP === "yes";
                root.ntpSynchronized = values.NTPSynchronized === "yes";
                root.canNtp = values.CanNTP === "yes";
            }
        }
    }

    Process {
        id: zoneReader

        command: ["timedatectl", "list-timezones"]

        stdout: StdioCollector {
            onStreamFinished: root.zones = text.split("\n").filter(Boolean)
        }
    }

    Process {
        id: writer

        property string action: ""

        stderr: StdioCollector {
            id: writerErrors
        }

        onExited: exitCode => {
            root.busy = false;
            if (exitCode !== 0) {
                root.error = I18n.t(`dateTime.error.${action}`);
                console.warn(log, `timedatectl ${action}: ${writerErrors.text.trim()}`);
            } else if (action === "timezone") {
                // The script engine keeps the zone it started with until told.
                Date.timeZoneUpdated();
            }
            root.refresh();
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.datetime"
    }
}
