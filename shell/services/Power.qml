pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.config

Singleton {
    id: root

    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: battery?.isLaptopBattery ?? false
    readonly property real level: battery?.percentage ?? 0
    // On mains power with the charge limit on, a battery that waits at or above the level where charging starts
    // again is held by the limit; UPower reports it as pending, or as full from 90% up. A battery with only an
    // end level reports no start, so there the end counts.
    readonly property bool held: chargeLimitEnabled && !UPower.onBattery && (battery?.state === UPowerDeviceState.PendingCharge || battery?.state === UPowerDeviceState.FullyCharged) && Math.round(level * 100) >= Math.min(chargeLimitStart, chargeLimitEnd)
    readonly property bool charging: !held && (battery?.state === UPowerDeviceState.Charging || battery?.state === UPowerDeviceState.PendingCharge)
    readonly property bool full: !held && battery?.state === UPowerDeviceState.FullyCharged

    // Seconds until empty or full; 0 when unknown.
    readonly property real secondsLeft: charging ? (battery?.timeToFull ?? 0) : (battery?.timeToEmpty ?? 0)

    // Draw or charging power in watts; 0 when unknown.
    readonly property real rate: Math.abs(battery?.changeRate ?? 0)

    // Only the physical battery reports health, not UPower's aggregate device.
    readonly property var physicalBattery: UPower.devices.values.find(d => d.isLaptopBattery) ?? null
    readonly property real health: physicalBattery?.healthSupported ? physicalBattery.healthPercentage / 100 : 0

    // The charge limit, where the battery has one: UPower keeps it for the whole computer, at the levels the
    // battery holds or its own default, and turns it on or off without a password for the user at the computer.
    property string chargeLimitPath: ""
    property bool chargeLimitSupported: false
    property bool chargeLimitEnabled: false
    property real chargeLimitStart: 0
    property int chargeLimitEnd: 100
    property bool chargeLimitBusy: false
    property bool chargeLimitReading: false
    // A read asked for while another runs, or one that a write made stale.
    property bool chargeLimitReadAgain: false

    readonly property string stateText: held ? I18n.t("battery.state.held", {
        percent: chargeLimitEnd
    }) : full ? I18n.t("battery.full") : charging ? I18n.t("battery.state.charging") : !UPower.onBattery ? I18n.t("battery.state.notCharging") : I18n.t("battery.state.discharging")

    // Whether the time to empty or to full is known and worth showing.
    readonly property bool timeKnown: !full && secondsLeft > 0

    // State with the time left, such as "Discharging · 3 h 20 min left".
    readonly property string summary: stateText + (!timeKnown ? "" : " · " + I18n.t(charging ? "battery.untilFull" : "battery.remaining", {
            time: formatTime(secondsLeft)
        }))

    // Clock time of empty or full, power and health, as one line; empty when none is known.
    readonly property string details: {
        const parts = [];
        if (timeKnown)
            parts.push(I18n.t(charging ? "battery.fullAt" : "battery.emptyAt", {
                time: endClock(secondsLeft)
            }));
        if (rate > 0.05)
            parts.push(I18n.t(charging ? "battery.chargeRate" : "battery.drawRate", {
                watts: rate.toLocaleString(I18n.locale, "f", 1)
            }));
        if (health > 0)
            parts.push(I18n.t("battery.health", {
                percent: Math.round(health * 100)
            }));
        const text = parts.join(" · ");
        return text === "" ? "" : text[0].toUpperCase() + text.slice(1);
    }

    readonly property int profile: PowerProfiles.profile
    readonly property bool hasPerformance: PowerProfiles.hasPerformanceProfile

    /**
     * Sets the power profile.
     * @param {int} value  PowerProfile value
     */
    function setProfile(value) {
        PowerProfiles.profile = value;
    }

    /** Reads the charge limit again, as when the battery panel opens; another tool may have changed it. */
    function readChargeLimit() {
        if (!hasBattery)
            return;
        if (chargeLimitReading || chargeLimitBusy) {
            chargeLimitReadAgain = true;
            return;
        }
        chargeLimitReading = true;
        batteryFinder.running = true;
    }

    /**
     * Turns the charge limit on or off.
     * @param {bool} enabled  whether the battery stops charging below full
     */
    function setChargeLimit(enabled) {
        if (!chargeLimitSupported || chargeLimitBusy || enabled === chargeLimitEnabled)
            return;
        chargeLimitBusy = true;
        if (chargeLimitReading)
            chargeLimitReadAgain = true;
        chargeLimitWriter.command = ["busctl", "call", "--", "org.freedesktop.UPower", chargeLimitPath, "org.freedesktop.UPower.Device", "EnableChargeThreshold", "b", enabled ? "true" : "false"];
        chargeLimitWriter.running = true;
    }

    /**
     * Returns the clock time when the battery empties or fills.
     * @param {real} seconds  time remaining
     * @returns {string} empty when unknown
     */
    function endClock(seconds) {
        if (!(seconds > 0))
            return "";
        return I18n.time(new Date(Date.now() + seconds * 1000));
    }

    /**
     * Formats a duration in hours and minutes.
     * @param {real} seconds  duration
     * @returns {string}
     */
    function formatTime(seconds) {
        const minutes = Math.round(seconds / 60);
        const h = Math.floor(minutes / 60);
        const m = minutes % 60;
        return h > 0 ? I18n.t("time.hoursMinutes", {
            hours: h,
            minutes: m
        }) : I18n.t("time.minutes", {
            minutes: m
        });
    }

    onHasBatteryChanged: readChargeLimit()
    Component.onCompleted: readChargeLimit()

    // UPower's batteries; the first that offers a limit is the one switched, as a second battery shares its
    // charger.
    Process {
        id: batteryFinder

        command: ["busctl", "--json=short", "call", "org.freedesktop.UPower", "/org/freedesktop/UPower", "org.freedesktop.UPower", "EnumerateDevices"]

        stdout: StdioCollector {
            onStreamFinished: {
                let paths = [];
                try {
                    paths = JSON.parse(text).data[0].filter(path => path.startsWith("/org/freedesktop/UPower/devices/battery_"));
                } catch (e) {
                    console.warn(log, "UPower lists no devices");
                }
                chargeLimitReader.command = ["sh", "-c", 'for path; do busctl --json=short get-property org.freedesktop.UPower "$path" org.freedesktop.UPower.Device ChargeThresholdSupported ChargeThresholdEnabled ChargeStartThreshold ChargeEndThreshold || exit 1; done', "sh"].concat(paths);
                chargeLimitReader.running = true;
            }
        }
    }

    // Four values a battery, one per line, as {"type":"b","data":true}.
    Process {
        id: chargeLimitReader

        onExited: {
            root.chargeLimitReading = false;
            if (root.chargeLimitReadAgain && !root.chargeLimitBusy) {
                root.chargeLimitReadAgain = false;
                root.readChargeLimit();
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                // Values read before a write ended are stale; the read after it sets them.
                if (root.chargeLimitReadAgain || root.chargeLimitBusy)
                    return;
                const values = text.split("\n").filter(Boolean);
                let found = false;
                try {
                    for (let i = 0; i + 3 < values.length && !found; i += 4) {
                        if (!JSON.parse(values[i]).data)
                            continue;
                        found = true;
                        root.chargeLimitPath = chargeLimitReader.command[4 + i / 4];
                        root.chargeLimitEnabled = JSON.parse(values[i + 1]).data;
                        root.chargeLimitStart = JSON.parse(values[i + 2]).data;
                        root.chargeLimitEnd = JSON.parse(values[i + 3]).data;
                    }
                } catch (e) {
                    console.warn(log, "unreadable charge limit");
                }
                root.chargeLimitSupported = found;
                if (!found)
                    root.chargeLimitEnabled = false;
            }
        }
    }

    Process {
        id: chargeLimitWriter

        onExited: code => {
            if (code !== 0)
                console.warn(log, "UPower refused the charge limit");
            root.chargeLimitBusy = false;
            root.chargeLimitReadAgain = false;
            root.readChargeLimit();
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.power"
    }

    IpcHandler {
        target: "power"

        function describe(): string {
            return JSON.stringify({
                level: root.level,
                state: root.stateText,
                secondsLeft: root.secondsLeft,
                rate: root.rate,
                health: root.health,
                chargeLimit: !root.chargeLimitSupported ? null : {
                    enabled: root.chargeLimitEnabled,
                    end: root.chargeLimitEnd
                }
            });
        }
        function profile(): string {
            return PowerProfile.toString(root.profile);
        }
        function setProfile(name: string): bool {
            const values = {
                saver: PowerProfile.PowerSaver,
                balanced: PowerProfile.Balanced,
                performance: PowerProfile.Performance
            };
            if (values[name] === undefined)
                return false;
            root.setProfile(values[name]);
            return true;
        }
    }
}
