pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The system's time zone and clock, through systemd's timedated, as timedatectl reaches it: the zone, the
// time from the network (NTP), and the time set by hand while that is off. A change of the clock asks for an
// administrator's password, as timedated's polkit rules have it, a change of the zone not (HyprDora's rule,
// for the automatic time zone); the shell's own clocks follow a new zone at once. Read when the settings show
// it, and when the automatic time zone has found a zone, which it sets only when it differs, and says so in
// a notification.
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
    // The zone the location asks for, set once the current one is read, if it differs.
    property string followed: ""

    /**
     * A zone's name to read, such as Europe / Warsaw for Europe/Warsaw.
     * @param {string} zone  as the system names it
     * @returns {string}
     */
    function zoneName(zone) {
        return zone.replace(/_/g, " ").replace(/\//g, " / ");
    }

    /** The current offset from UTC, such as UTC+1. */
    function utcOffset() {
        const offset = -new Date().getTimezoneOffset();
        const hours = Math.floor(Math.abs(offset) / 60);
        const mins = Math.abs(offset) % 60;
        return `UTC${offset < 0 ? "−" : "+"}${hours}${mins ? `:${String(mins).padStart(2, "0")}` : ""}`;
    }

    /**
     * Sets the zone of the place the computer is in, unless it is set already.
     * @param {string} zone  such as Europe/Warsaw
     */
    function follow(zone) {
        followed = zone;
        refresh();
    }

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

    /**
     * Tells in a notification that the automatic time zone set a zone, with a button to the settings.
     * @param {string} zone  the zone set
     */
    function announce(zone) {
        // notify-send waits for the answer while the notification shows; a newer one takes its place.
        announcement.running = false;
        announcement.command = ["notify-send", `--app-name=${I18n.t("settings.dateTime")}`, ...Notifications.glyphArgs(Icons.clock, ""), `--action=show=${I18n.t("dateTime.openSettings")}`, "--", I18n.t("dateTime.changed", {
                zone: zoneName(zone),
                offset: utcOffset()
            })];
        announcement.running = true;
    }

    function run(action, command, automatic = false) {
        if (writer.running)
            return;
        writer.automatic = automatic;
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
                // While another change runs, the zone waits for the reading after it.
                const zone = root.followed;
                if (zone !== "" && !writer.running) {
                    root.followed = "";
                    // Never a password prompt out of the blue: without HyprDora's rule, as for a user
                    // outside wheel, the zone stays.
                    if (zone !== root.timezone)
                        root.run("timezone", ["timedatectl", "--no-ask-password", "set-timezone", zone], true);
                }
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
        // Whether the automatic time zone set it, which a notification tells.
        property bool automatic: false

        stderr: StdioCollector {
            id: writerErrors
        }

        onExited: exitCode => {
            root.busy = false;
            if (exitCode !== 0) {
                if (!automatic)
                    root.error = I18n.t(`dateTime.error.${action}`);
                console.warn(log, `timedatectl ${action}: ${writerErrors.text.trim()}`);
            } else if (action === "timezone") {
                // The script engine keeps the zone it started with until told.
                Date.timeZoneUpdated();
                if (automatic)
                    root.announce(command[3]);
            }
            root.refresh();
        }
    }

    Process {
        id: announcement
        stdout: SplitParser {
            onRead: line => {
                if (line === "show")
                    Panels.openSettings("dateTime");
            }
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.datetime"
    }
}
