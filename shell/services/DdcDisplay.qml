import QtQuick
import Quickshell
import Quickshell.Io
import "Levels.js" as Levels

// One external monitor's brightness over DDC/CI, with ddcutil (VCP feature 0x10, luminance). The level is the
// monitor's own scale taken linearly: monitors already fit it to the eye, and 0 is their darkest, not a dark
// screen. A monitor does not report a change made with its own buttons, so refresh() reads the value again.
// Detection has already checked that the monitor answers, so reads and writes skip ddcutil's own checks, which
// cost about a third of each write's time; DDC/CI itself waits some 50 ms after each write.
Scope {
    id: root

    // Hyprland's name for the monitor's connector, such as DP-1.
    required property string connector
    // The I2C bus ddcutil reaches the monitor on.
    required property int bus

    property int maxRaw: 0
    property int raw: 0
    property int pendingRaw: -1
    // The value the monitor is known to have, from the last read or write that succeeded.
    property int confirmedRaw: 0

    // The monitor has taken the last level asked for.
    signal written

    readonly property bool available: maxRaw > 0
    readonly property real level: available ? raw / maxRaw : 0

    /**
     * Sets the monitor to a level.
     * @param {real} value  level, 0..1
     */
    function setLevel(value) {
        if (!available)
            return;
        pendingRaw = Math.round(Math.max(0, Math.min(1, value)) * maxRaw);
        raw = pendingRaw;
        flush();
    }

    /**
     * Changes the level by a delta, aligned to multiples of its size.
     * @param {real} delta  signed step size
     */
    function step(delta) {
        if (!available || delta === 0)
            return;
        // A monitor with a short scale, 0..10 say, still moves by at least one of its units.
        setLevel(Levels.stepped(level, Math.sign(delta) * Math.max(Math.abs(delta), 1 / maxRaw)));
    }

    /** Reads the monitor's value again, unless a write is on its way, which would make the value read stale. */
    function refresh() {
        if (!reader.running && !writer.running && pendingRaw < 0)
            reader.running = true;
    }

    /** Writes the latest pending value. A DDC/CI write takes up to a few hundred milliseconds, so only one runs at a time and the last value always wins. */
    function flush() {
        if (writer.running || reader.running || pendingRaw < 0)
            return;
        writer.value = pendingRaw;
        writer.command = ["ddcutil", "--skip-ddc-checks", "setvcp", "10", String(pendingRaw), "--bus", String(bus)];
        pendingRaw = -1;
        writer.running = true;
    }

    Component.onCompleted: refresh()

    Process {
        id: reader
        command: ["ddcutil", "--skip-ddc-checks", "getvcp", "10", "--brief", "--bus", String(root.bus)]
        stdout: StdioCollector {
            // "VCP 10 C <current> <maximum>"
            onStreamFinished: {
                const match = /^VCP 10 C (\d+) (\d+)/m.exec(text);
                if (!match || root.pendingRaw >= 0)
                    return;
                root.raw = parseInt(match[1]);
                root.confirmedRaw = root.raw;
                // Last, as it makes the monitor available, and a level may be set on it at once.
                root.maxRaw = parseInt(match[2]);
            }
        }
        onExited: root.flush()
    }

    Process {
        id: writer

        property int value: 0

        onExited: code => {
            if (code === 0) {
                root.confirmedRaw = value;
                if (root.pendingRaw < 0)
                    root.written();
            }
            // A failed write leaves the monitor where it was; showing that beats showing the wish.
            if (code !== 0 && root.pendingRaw < 0)
                root.refresh();
            else
                root.flush();
        }
    }
}
