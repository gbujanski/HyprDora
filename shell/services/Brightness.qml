pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.base
import qs.config

Singleton {
    id: root

    readonly property BacklightDevice display: BacklightDevice {
        deviceClass: "backlight"
        exponent: 3
        minimumFraction: Settings.brightnessMinimum
    }

    readonly property BacklightDevice keyboard: BacklightDevice {
        deviceClass: "leds"
        nameContains: "kbd_backlight"
    }

    // External monitors that answer DDC/CI, as DdcDisplay objects; with no ddcutil installed, none.
    readonly property var externals: Array.from(externalVariants.instances)
    // Connectors of the external monitors that are on, which ddcutil is asked about whenever they change.
    readonly property string externalNames: Displays.monitors.filter(m => m.enabled && !Displays.isInternal(m)).map(m => m.name).join(" ")
    // { connector, bus } of each monitor ddcutil found.
    property var detected: []
    // The screen the brightness keys changed last, which the indicator shows.
    property var stepped: display
    // Names changed while ddcutil was asking about the old ones, so it asks again when done.
    property bool detectAgain: false

    // An external monitor has taken the last level asked for; the argument is its DdcDisplay.
    signal externalWritten(var display)

    onExternalNamesChanged: Qt.callLater(detect)

    /** Asks ddcutil which external monitors answer DDC/CI, unless it is already asking. */
    function detect() {
        if (externalNames === "") {
            detected = [];
            return;
        }
        if (detector.running)
            detectAgain = true;
        else
            detector.running = true;
    }

    /**
     * Reads ddcutil's terse list: a "Display N" block for each monitor that answers, with its I2C bus and
     * DRM connector, such as card1-DP-1 for Hyprland's DP-1. A monitor that does not answer is listed as
     * "Invalid display" and left out.
     * @param {string} text  output of ddcutil detect --terse
     * @returns {list}  { connector, bus }
     */
    function parseDetected(text) {
        const found = [];
        let current = null;
        for (const line of text.split("\n")) {
            if (/^\S/.test(line)) {
                // A block starts at an unindented line; only "Display N" ones answer.
                current = /^Display \d+/.test(line) ? {
                    connector: "",
                    bus: -1
                } : null;
                if (current)
                    found.push(current);
                continue;
            }
            const bus = /I2C bus:\s+\/dev\/i2c-(\d+)/.exec(line);
            const connector = /DRM connector:\s+card\d+-(\S+)/.exec(line);
            if (current && bus)
                current.bus = parseInt(bus[1]);
            if (current && connector)
                current.connector = connector[1];
        }
        return found.filter(d => d.connector !== "" && d.bus >= 0);
    }

    /**
     * Returns the brightness control of a screen: the built-in screen's for the built-in one, the DDC/CI one
     * for an external monitor, or null for an external monitor without DDC/CI, which nothing can change.
     * @param {string} name  connector name
     * @returns {object}  DdcDisplay, BacklightDevice or null
     */
    function forScreen(name) {
        if (!externalNames.split(" ").includes(name))
            return display;
        return externals.find(d => d.connector === name && d.available) ?? null;
    }

    Variants {
        id: externalVariants
        model: root.detected

        DdcDisplay {
            id: external

            required property var modelData
            onWritten: root.externalWritten(external)
            connector: modelData.connector
            bus: modelData.bus
        }
    }

    Process {
        id: detector
        // ddcutil is a weak dependency: without it there is nothing to find.
        command: ["sh", "-c", "command -v ddcutil >/dev/null || exit 0; exec ddcutil detect --terse"]
        stdout: StdioCollector {
            onStreamFinished: {
                const names = root.externalNames.split(" ");
                const found = root.parseDetected(text).filter(d => names.includes(d.connector));
                // A new list makes new objects, which read their monitors again.
                if (JSON.stringify(found) !== JSON.stringify(root.detected)) {
                    // The indicator must not read a monitor's object after it is gone.
                    root.stepped = root.display;
                    root.detected = found;
                }
            }
        }
        onExited: {
            if (root.detectAgain) {
                root.detectAgain = false;
                running = true;
            }
        }
    }

    // A monitor's own buttons change its brightness without telling anyone, so the sliders read it anew
    // when the action center opens.
    Connections {
        target: Panels

        function onCurrentChanged() {
            if (!Panels.isOpen("actioncenter"))
                return;
            root.externals.forEach(d => d.refresh());
            // A monitor that did not answer yet when it was plugged in gets another chance.
            if (root.detected.length < root.externalNames.split(" ").filter(n => n !== "").length)
                root.detect();
        }
    }

    // A laptop's own key for the keyboard's light changes it in the firmware, and the kernel reports that
    // through brightness_hw_changed alone, which the light's own watch does not see.
    EventSubscription {
        stream: "keyboardLight"
        enabled: root.keyboard.available
        onEvent: root.keyboard.reread()
    }

    IpcHandler {
        target: "brightness"

        function describe(): string {
            return JSON.stringify({
                display: {
                    device: root.display.device,
                    raw: root.display.raw,
                    max: root.display.maxRaw,
                    level: root.display.level
                },
                keyboard: {
                    device: root.keyboard.device,
                    raw: root.keyboard.raw,
                    max: root.keyboard.maxRaw,
                    level: root.keyboard.level
                },
                externals: root.externals.map(d => ({
                            connector: d.connector,
                            bus: d.bus,
                            raw: d.raw,
                            max: d.maxRaw,
                            level: d.level
                        }))
            });
        }
        // For the brightness keys, which change the screen with the focused window and show the indicator:
        // step 0.05 / step -0.05.
        function step(delta: real): void {
            const target = root.forScreen(Hyprland.focusedMonitor?.name ?? "");
            if (!target)
                return;
            target.step(delta);
            if (target === root.display)
                AutoBrightness.learn();
            root.stepped = target;
            Indicator.show("display");
        }
        function set(value: real): void {
            root.display.setLevel(value);
        }
        function get(): real {
            return root.display.level;
        }
        function stepKeyboard(delta: real): void {
            root.keyboard.step(delta);
            Indicator.show("keyboard");
        }
        function setDisplay(value: real): void {
            root.display.setLevel(value);
        }
        function setKeyboard(value: real): void {
            root.keyboard.setLevel(value);
        }
    }
}
