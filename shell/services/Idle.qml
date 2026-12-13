pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.config

// Dims the screens, locks and suspends after inactivity, with the times for battery or mains power. The
// keyboard's light goes off with the dimmed screen, or on its own after a time, and comes back with the
// screen. Inhibitors, such as a playing video, postpone every step.
Singleton {
    id: root

    // "Coffee": while true, nothing dims, locks or suspends. It is not saved, so a restart cannot leave the
    // laptop without its lock for good.
    property bool paused: false
    onPausedChanged: {
        if (paused) {
            undim();
            keyboardBack();
        }
    }

    readonly property bool onBattery: UPower.onBattery
    // Whether the user is away for the dimming step's time, the screen dimmed unless it was too dark already.
    readonly property bool dimmed: dimMonitor.isIdle
    // Screen level from before dimming, -1 when not dimmed.
    property real dimmedFrom: -1
    // External monitors' levels from before dimming, as { monitor, connector, alone, level }: the monitor by its
    // Displays.monitorId, alone when no other of that name was connected. Each stays until its monitor has taken
    // a level again, as one disconnected meanwhile comes back dimmed.
    property var externalsFrom: []
    // Connectors of the monitors that are connected and have been read, to notice one that is back.
    readonly property string externalsReady: Brightness.externals.filter(d => d.available && connectedId(d.connector) !== "").map(d => d.connector).join(" ")
    property var externalsSeen: []
    onExternalsReadyChanged: {
        const ready = externalsReady.split(" ");
        const back = ready.filter(name => !externalsSeen.includes(name));
        externalsSeen = ready;
        if (!dimmed)
            Brightness.externals.filter(d => back.includes(d.connector)).forEach(undimExternal);
    }
    // Keyboard light level from before it went off, -1 when it did not.
    property real keyboardFrom: -1
    readonly property real dimLevel: 0.1
    // A nested session from `make dev` would otherwise dim, lock and suspend the real laptop.
    readonly property bool dev: (Quickshell.env("HYPRDORA_SHELL") ?? "") !== ""

    /**
     * Runs a command, or only logs it in a nested session.
     * @param {array} command  program and arguments
     */
    function run(command) {
        if (dev)
            console.debug(log, "would run", command.join(" "));
        else
            Quickshell.execDetached(command);
    }

    /** Lowers the brightness of the built-in screen and of external monitors, and remembers their levels. */
    function dim() {
        if (dev) {
            console.debug(log, "would dim the screens");
            return;
        }
        const screen = Brightness.display;
        if (screen.available && screen.level > dimLevel && dimmedFrom < 0) {
            dimmedFrom = screen.level;
            screen.setLevel(dimLevel);
        }
        for (const display of Brightness.externals) {
            const monitor = connectedId(display.connector);
            if (monitor === "" || !display.available || display.level <= dimLevel)
                continue;
            if (!dimmedEntry(display)) {
                const entry = {
                    monitor: monitor,
                    connector: display.connector,
                    alone: Displays.monitors.filter(m => Displays.monitorId(m) === monitor).length === 1,
                    level: display.level
                };
                externalsFrom = [...externalsFrom, entry];
            }
            display.setLevel(dimLevel);
        }
    }

    /**
     * Returns what names the monitor now on a connector.
     * @param {string} connector  connector name
     * @returns {string}  its Displays.monitorId, empty when none is connected
     */
    function connectedId(connector) {
        const monitor = Displays.monitors.find(m => m.name === connector);
        return monitor ? Displays.monitorId(monitor) : "";
    }

    /**
     * Finds the level a monitor had before dimming, also when it came back on another connector, unless two of
     * one name were connected, which only the connector tells apart.
     * @param {object} display  DdcDisplay
     * @returns {object}  entry of externalsFrom, or null
     */
    function dimmedEntry(display) {
        const same = externalsFrom.filter(e => e.monitor === connectedId(display.connector));
        return same.find(e => e.connector === display.connector) ?? same.find(e => e.alone && connectedId(e.connector) !== e.monitor) ?? null;
    }

    /** Restores the brightness from before dimming, or the built-in screen's for the light by now. */
    function undim() {
        if (dimmedFrom >= 0) {
            Brightness.display.setLevel(AutoBrightness.levelAfterDimming(dimmedFrom));
            dimmedFrom = -1;
        }
        Brightness.externals.forEach(undimExternal);
    }

    /**
     * Restores an external monitor's level from before dimming, unless it was changed meanwhile, as with the
     * monitor's own buttons.
     * @param {object} display  DdcDisplay
     */
    function undimExternal(display) {
        const entry = dimmedEntry(display);
        if (!entry || !display.available)
            return;
        // A monitor with coarse steps reports a value near the one it was given.
        if (Math.min(display.raw, display.confirmedRaw) / display.maxRaw <= dimLevel + 0.05)
            display.setLevel(entry.level);
        else
            forgetExternal(entry);
    }

    /**
     * Drops a monitor's level from before dimming.
     * @param {object} entry  entry of externalsFrom
     */
    function forgetExternal(entry) {
        externalsFrom = externalsFrom.filter(e => e !== entry);
    }

    // A level taken after the user is back is the one restored, or a newer one the user chose.
    Connections {
        target: Brightness

        function onExternalWritten(display) {
            if (!root.dimmed)
                root.forgetExternal(root.dimmedEntry(display));
        }
    }

    /** Turns the keyboard's light off and remembers its level. */
    function keyboardOff() {
        const keyboard = Brightness.keyboard;
        if (dev || !keyboard.available || keyboard.level <= 0 || keyboardFrom >= 0)
            return;
        keyboardFrom = keyboard.level;
        keyboard.setLevel(0);
    }

    /** Brings the keyboard's light back to its level from before. */
    function keyboardBack() {
        if (keyboardFrom < 0)
            return;
        Brightness.keyboard.setLevel(keyboardFrom);
        keyboardFrom = -1;
    }

    // Quickshell 0.2.1 keeps a monitor's first timeout until it is turned off and on again.
    // Workaround: quickshell-idle-timeout
    component Step: IdleMonitor {
        property bool wanted: true
        property bool restarting: false

        enabled: wanted && timeout > 0 && !restarting
        respectInhibitors: true
        onTimeoutChanged: {
            restarting = true;
            Qt.callLater(() => restarting = false);
        }
    }

    Step {
        id: dimMonitor
        wanted: !root.paused
        timeout: root.onBattery ? Settings.idleDim : Settings.idleAcDim
        onIsIdleChanged: {
            if (isIdle) {
                root.dim();
                if (Settings.idleKeyboardWithScreen)
                    root.keyboardOff();
            } else {
                root.undim();
                root.keyboardBack();
            }
        }
    }

    // The keyboard's light on its own time, when not following the screen.
    Step {
        id: keyboardMonitor
        wanted: !root.paused && !Settings.idleKeyboardWithScreen
        timeout: Settings.idleKeyboardOff
        onIsIdleChanged: isIdle ? root.keyboardOff() : root.keyboardBack()
    }

    Step {
        id: lockMonitor
        wanted: !root.paused
        timeout: root.onBattery ? Settings.idleLock : Settings.idleAcLock
        onIsIdleChanged: {
            if (isIdle)
                root.run(["loginctl", "lock-session"]);
        }
    }

    Step {
        id: suspendMonitor
        wanted: !root.paused
        timeout: root.onBattery ? Settings.idleSuspend : Settings.idleAcSuspend
        onIsIdleChanged: {
            if (isIdle)
                root.run(["systemctl", "suspend"]);
        }
    }

    IpcHandler {
        target: "idle"

        function setPaused(value: bool): void {
            root.paused = value;
        }

        function describe(): string {
            return JSON.stringify({
                dim: {
                    enabled: dimMonitor.enabled,
                    timeout: dimMonitor.timeout,
                    idle: dimMonitor.isIdle
                },
                lock: {
                    enabled: lockMonitor.enabled,
                    timeout: lockMonitor.timeout,
                    idle: lockMonitor.isIdle
                },
                suspend: {
                    enabled: suspendMonitor.enabled,
                    timeout: suspendMonitor.timeout,
                    idle: suspendMonitor.isIdle
                },
                keyboard: {
                    enabled: keyboardMonitor.enabled,
                    timeout: keyboardMonitor.timeout,
                    idle: keyboardMonitor.isIdle
                },
                dimmedFrom: root.dimmedFrom,
                externalsFrom: root.externalsFrom,
                keyboardFrom: root.keyboardFrom,
                paused: root.paused,
                dev: root.dev
            });
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.idle"
    }
}
