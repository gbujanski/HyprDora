pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.config

// Dims the screen, locks and suspends after inactivity, with the times for battery or mains power. The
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
    // Screen level from before dimming, -1 when not dimmed.
    property real dimmedFrom: -1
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

    /** Lowers the screen brightness and remembers the previous level. */
    function dim() {
        if (dev) {
            console.debug(log, "would dim the screen");
            return;
        }
        const screen = Brightness.display;
        if (!screen.available || screen.level <= dimLevel)
            return;
        dimmedFrom = screen.level;
        screen.setLevel(dimLevel);
    }

    /** Restores the brightness from before dimming. */
    function undim() {
        if (dimmedFrom < 0)
            return;
        Brightness.display.setLevel(dimmedFrom);
        dimmedFrom = -1;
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
