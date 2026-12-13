pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The display mode key: each press moves on to the next way to use the laptop's screen and the others, and
// the mode it stops at applies a moment after the last press, pending the same confirmation as any layout.
Singleton {
    id: root

    readonly property int applyDelay: 1500

    // The modes that make sense with the screens there are, as Displays.applyPreset names them.
    readonly property var modes: {
        const hasInternal = Displays.monitors.some(Displays.isInternal);
        if (Displays.monitors.length < 2)
            return current !== "" ? [current] : [];
        // The laptop's screen cannot be seen, and stays off while another one is on.
        if (hasInternal && Displays.lidClosed)
            return ["external"];
        return hasInternal ? ["internal", "external", "mirror", "extend"] : ["mirror", "extend"];
    }
    // The mode in use; "" when the layout is none of them.
    readonly property string current: {
        const all = Displays.monitors;
        const externals = all.filter(m => !Displays.isInternal(m));
        const on = all.filter(m => m.enabled);
        if (on.length === 1 && Displays.isInternal(on[0]))
            return "internal";
        if (on.length === 0 || externals.some(m => !m.enabled))
            return "";
        if (on.some(m => m.mirrorOf))
            return "mirror";
        return all.length > 1 && on.length === all.length ? "extend" : "external";
    }
    // The mode the key stopped at.
    property string chosen: ""
    property bool shown: false

    /** Moves on to the next mode, showing them first. Does nothing while a layout waits for confirmation. */
    function press() {
        if (Displays.pending || modes.length === 0)
            return;
        chosen = modes[(modes.indexOf(shown ? chosen : current) + 1) % modes.length];
        shown = true;
        applyTimer.restart();
    }

    Timer {
        id: applyTimer
        interval: root.applyDelay
        onTriggered: {
            root.shown = false;
            // A screen may have been unplugged since the press.
            if (root.chosen !== root.current && root.modes.includes(root.chosen))
                Displays.applyPreset(root.chosen);
        }
    }

    IpcHandler {
        target: "displaymode"

        function press(): void {
            root.press();
        }
        function describe(): string {
            return JSON.stringify({
                shown: root.shown,
                modes: root.modes,
                current: root.current,
                chosen: root.chosen
            });
        }
    }
}
