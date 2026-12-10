import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import "Levels.js" as Levels

// One backlight device driven by brightnessctl.
// Level 0..1 is on a perceptual scale (power = p^exponent, p^3 for screens as in CIE L*),
// and 0 means minimumFraction of power rather than an unlit screen.
// The slider, OSD and keys (IPC) share this scale.
Scope {
    id: root

    property string deviceClass: "backlight"
    property string nameContains: ""
    property real exponent: 1
    // Lowest power, as a fraction of maximum, that corresponds to level 0.
    property real minimumFraction: 0

    property string device: ""
    property int maxRaw: 0
    property int raw: 0
    property int pendingRaw: -1

    readonly property bool available: device !== "" && maxRaw > 0
    // A light with few levels, as a keyboard's often has, moves a whole level at a time: their number above
    // off, or 0 for one that changes finely.
    readonly property int levels: exponent === 1 && maxRaw <= 10 ? maxRaw : 0
    readonly property real floorPerceived: Math.pow(minimumFraction, 1 / exponent)
    // A value below the minimum, for example set outside the shell, shows as 0.
    readonly property real level: available ? Math.max(0, Math.min(1, (Math.pow(raw / maxRaw, 1 / exponent) - floorPerceived) / (1 - floorPerceived))) : 0

    /**
     * Converts a level to a raw device value, never below the floor.
     * @param {real} value  level, 0..1
     * @returns {int}
     */
    function rawFor(value) {
        const clamped = Math.max(0, Math.min(1, value));
        const perceived = floorPerceived + (1 - floorPerceived) * clamped;
        const minimumRaw = minimumFraction > 0 ? Math.max(1, Math.round(minimumFraction * maxRaw)) : 0;
        return Math.max(minimumRaw, Math.round(Math.pow(perceived, exponent) * maxRaw));
    }

    /**
     * Sets the device to a level.
     * @param {real} value  level, 0..1
     */
    function setLevel(value) {
        if (!available)
            return;
        pendingRaw = rawFor(value);
        raw = pendingRaw;
        flush();
    }

    // The last level above off, which turning it back on returns to; full before any is seen.
    property real lastOn: 1

    onLevelChanged: {
        if (level > 0)
            lastOn = level;
    }

    /** Turns the light off, or back on at its last level, as a click on a mute icon does for sound. */
    function toggle() {
        setLevel(level > 0 ? 0 : lastOn);
    }

    /**
     * Changes the level by a delta, aligned to multiples of its size so keys give even values; on a light with
     * few levels by whole levels, at least one, so a step never rounds back to where it started.
     * @param {real} delta  signed step size
     */
    function step(delta) {
        if (!available || delta === 0)
            return;
        const size = levels > 0 ? Math.max(1, Math.round(Math.abs(delta) * levels)) / levels : Math.abs(delta);
        setLevel(Levels.stepped(level, delta > 0 ? size : -size));
    }

    /** Reads the level again, after the hardware changed it on its own. */
    function reread() {
        valueFile.reload();
    }

    /** Writes the latest pending value. Slider drags outrun brightnessctl, so only one write runs at a time and the last value always wins. */
    function flush() {
        if (writer.running || pendingRaw < 0)
            return;
        writer.command = ["brightnessctl", "-q", "-d", device, "set", String(pendingRaw)];
        pendingRaw = -1;
        writer.running = true;
    }

    Process {
        command: ["brightnessctl", "-m", "-l", "-c", root.deviceClass]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                for (const line of text.trim().split("\n")) {
                    const fields = line.split(",");
                    if (fields.length >= 5 && fields[0].includes(root.nameContains)) {
                        root.device = fields[0];
                        root.raw = parseInt(fields[2]);
                        root.maxRaw = parseInt(fields[4]);
                        break;
                    }
                }
            }
        }
    }

    Process {
        id: writer
        onExited: {
            settle.restart();
            root.flush();
        }
    }

    // A read started by the write's own change can finish after the write with the value from before it, as
    // some lights, such as Dell's keyboard, take their new level in the kernel's queue and answer a read
    // through the firmware in tens of milliseconds. Reads finishing just after a write are dropped, and the
    // value is read once more when it has settled.
    // Workaround: dell-keyboard-light-read
    Timer {
        id: settle
        interval: 250
        onTriggered: valueFile.reload()
    }

    FileView {
        id: valueFile
        path: root.device !== "" ? `/sys/class/${root.deviceClass === "leds" ? "leds" : "backlight"}/${root.device}/brightness` : ""
        printErrors: false
        onLoaded: {
            const value = parseInt(text());
            if (!isNaN(value) && !writer.running && !settle.running && root.pendingRaw < 0)
                root.raw = value;
        }
    }

    // inotify also sees changes from keys; udev does not report them for keyboards.
    EventSubscription {
        file: valueFile.path
        onChanged: valueFile.reload()
    }
}
