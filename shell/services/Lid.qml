pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// What closing the laptop's lid does: on battery, on mains power, and while an external monitor is
// connected, as logind's HandleLidSwitch, HandleLidSwitchExternalPower and HandleLidSwitchDocked have it,
// each suspend, lock or ignore (nothing). Read from logind over D-Bus when the settings show them; set
// through lid-settings, which asks for the administrator password and applies at once.
Singleton {
    id: root

    property string battery: "suspend"
    // Empty when it follows battery.
    property string power: ""
    property string docked: "ignore"
    property bool loaded: false
    property bool busy: false
    property string error: ""

    readonly property var actions: ["suspend", "lock", "ignore"]

    /** Reads the three settings from logind again. */
    function refresh() {
        if (!reader.running)
            reader.running = true;
    }

    /**
     * Sets what closing the lid does in one of the three cases.
     * @param {string} which  "battery", "power" or "docked"
     * @param {string} action  "suspend", "lock" or "ignore"
     */
    function set(which, action) {
        if (writer.running)
            return;
        const values = {
            battery: battery,
            power: power || battery,
            docked: docked
        };
        values[which] = action;
        busy = true;
        error = "";
        // Mains power the same as battery stays unset, so it keeps following battery.
        writer.command = ["pkexec", "/usr/libexec/hyprdora/lid-settings", values.battery, values.power === values.battery ? "same" : values.power, values.docked];
        writer.running = true;
    }

    // One value per line, as busctl prints a string: s "suspend".
    Process {
        id: reader

        command: ["sh", "-c", 'for p in HandleLidSwitch HandleLidSwitchExternalPower HandleLidSwitchDocked; do busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager "$p"; done']

        stdout: StdioCollector {
            onStreamFinished: {
                const [battery, power, docked] = text.split("\n").map(line => (/^s "(.*)"$/.exec(line.trim()) ?? [])[1] ?? "");
                root.battery = battery || "suspend";
                root.power = power;
                root.docked = docked || "ignore";
                root.loaded = true;
            }
        }
    }

    Process {
        id: writer

        onExited: exitCode => {
            root.busy = false;
            // 126 is pkexec's for a password not given.
            if (exitCode !== 0 && exitCode !== 126)
                root.error = I18n.t("lid.error");
            root.refresh();
        }
    }
}
