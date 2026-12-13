pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import qs.config
import "LightCurve.js" as LightCurve

// The built-in screen's brightness following the ambient light sensor, along LightCurve. A light that stays
// different for a while moves the level smoothly; the user's own change, with the slider or the keys,
// teaches the curve the level they want in that light. While the screen is dimmed for idleness the light is
// still read, and the screen comes back at the level for the light at that moment.
Singleton {
    id: root

    // Whether iio-sensor-proxy has a light sensor that measures in lux, which the curve is made for; some
    // report in their own units instead.
    property bool available: false
    // The latest light, and the one the level follows; -1 when none.
    property real lux: -1
    property real followed: -1
    // The curve as the user is teaching it, until it is saved; null when it is the saved one.
    property var draft: null

    readonly property var curve: draft ?? LightCurve.valid(Settings.brightnessCurve)
    readonly property bool learned: draft !== null || Settings.brightnessCurve !== null
    readonly property bool internalOn: Displays.monitors.some(m => Displays.isInternal(m) && m.enabled)
    // Reading the sensor, which stays on for as long as it is read.
    readonly property bool listening: available && Settings.automaticBrightness && Brightness.display.available && internalOn
    // Changing the level: not while the user is away, even when the screen is too dark already to be dimmed.
    readonly property bool following: listening && !Idle.dimmed
    // The level a move stopped by idleness was going to, which the screen then comes back at; -1 when none.
    property real aimed: -1
    // A nested session from `make dev` would otherwise change the real laptop's screen, against its own shell.
    readonly property bool dev: (Quickshell.env("HYPRDORA_SHELL") ?? "") !== ""

    onListeningChanged: {
        if (!listening) {
            lux = -1;
            followed = -1;
        }
    }
    onFollowingChanged: {
        if (!following) {
            confirm.stop();
            if (fade.running)
                aimed = fade.to;
            fade.stop();
            return;
        }
        // After idle dimming has taken its level; with nothing dimmed, a move stopped or a light changed
        // meanwhile is taken up now.
        Qt.callLater(() => {
            if (aimed >= 0) {
                aimed = -1;
                follow();
            } else if (lux >= 0 && moved(lux)) {
                confirm.restart();
            }
        });
    }

    /** Turns following the light on or off, from the display settings or a click on the slider's icon. */
    function toggle() {
        Settings.set("automaticBrightness", Settings.automaticBrightness ? false : undefined);
    }

    /** Asks iio-sensor-proxy again whether there is a sensor, as one installed after the start shows up only so. */
    function probe() {
        if (!prober.running)
            prober.running = true;
    }

    /**
     * Takes a line of monitor-sensor's output.
     * @param {string} line
     */
    function read(line) {
        // A sensor gone for a moment, as around waking, leaves the level as it is; the stream goes on and
        // reports it when it is back.
        if (/No ambient light sensor|Light sensor disappeared/.test(line)) {
            lux = -1;
            confirm.stop();
            return;
        }
        const has = /Has ambient light sensor \(value: ([0-9.]+), unit: (\S+)\)/.exec(line);
        if (has && has[2] !== "lux") {
            available = false;
            return;
        }
        // The last value: 0 also when the service has measured nothing yet, but then a first measurement
        // follows within the wait before the level moves.
        // Workaround: iio-sensor-proxy-first-zero
        if (has)
            received(Number(has[1]));
        const changed = /Light changed: ([0-9.]+) \(lux\)/.exec(line);
        if (changed)
            received(Number(changed[1]));
    }

    /**
     * Takes a new light: within the band around the followed one it changes nothing; beyond it, it waits
     * to see that the light lasts.
     * @param {real} value  lux
     */
    function received(value) {
        lux = value;
        if (!moved(value))
            confirm.stop();
        else if (following && !confirm.running)
            confirm.start();
    }

    /**
     * Returns whether a light is beyond the band around the followed one, or nothing is followed yet.
     * @param {real} value  lux
     * @returns {bool}
     */
    function moved(value) {
        return followed < 0 || Math.abs(value - followed) > Math.max(1, Settings.brightnessFollowBand * followed);
    }

    /** Moves the level to the one for the current light, smoothly. */
    function follow() {
        if (!following || lux < 0)
            return;
        followed = lux;
        // A move to an earlier light ends here, also when the screen has barely left the level for this one.
        fade.stop();
        const from = Brightness.display.level;
        const to = LightCurve.levelAt(curve, lux);
        if (dev) {
            console.debug(log, `would move the screen from ${from.toFixed(3)} to ${to.toFixed(3)} at ${lux} lx`);
            return;
        }
        if (Math.abs(to - from) < 0.005)
            return;
        fade.from = from;
        fade.to = to;
        fade.duration = to > from ? Settings.brightnessRaiseTime : Settings.brightnessLowerTime;
        fade.started = Date.now();
        fade.start();
    }

    /**
     * Returns the level the screen comes back at after idle dimming: the one for the light by now when it
     * changed meanwhile, else the one it had, or was moving to.
     * @param {real} before  the level from before dimming
     * @returns {real}
     */
    function levelAfterDimming(before) {
        const was = aimed;
        aimed = -1;
        if (!listening || lux < 0)
            return before;
        if (!moved(lux))
            return was >= 0 ? was : before;
        followed = lux;
        return LightCurve.levelAt(curve, lux);
    }

    /** Learns the level the user just set for the current light; without a light it only keeps that level. */
    function learn() {
        confirm.stop();
        fade.stop();
        if (!following || lux < 0)
            return;
        followed = lux;
        draft = LightCurve.learned(curve, lux, Brightness.display.level);
        save.restart();
    }

    /** Forgets what the curve learned. */
    function reset() {
        save.stop();
        draft = null;
        Settings.set("brightnessCurve", undefined);
        follow();
    }

    // A slider dragged teaches the curve many times a second; the file is written once it stops.
    Timer {
        id: save
        interval: 1000
        onTriggered: {
            Settings.set("brightnessCurve", root.draft.map(level => Math.round(level * 1000) / 1000));
            root.draft = null;
        }
    }

    Timer {
        id: confirm
        interval: Settings.brightnessFollowDelay
        onTriggered: root.follow()
    }

    // Steps along a straight line in the slider's scale, which is already even to the eye. Each step is a
    // write by brightnessctl, which the device runs one at a time, skipping steps it falls behind on.
    Timer {
        id: fade

        property real from: 0
        property real to: 0
        property int duration: 0
        property real started: 0

        interval: 50
        repeat: true
        onTriggered: {
            const along = Math.min(1, (Date.now() - started) / duration);
            Brightness.display.setLevel(from + (to - from) * along);
            if (along >= 1)
                stop();
        }
    }

    // iio-sensor-proxy runs while the computer has a sensor and is not started on demand, so a failed call
    // means none.
    Process {
        id: prober
        command: ["busctl", "--json=short", "get-property", "--system", "net.hadess.SensorProxy", "/net/hadess/SensorProxy", "net.hadess.SensorProxy", "HasAmbientLight", "LightLevelUnit"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const [has, unit] = text.trim().split("\n").map(line => JSON.parse(line).data);
                    root.available = has === true && unit === "lux";
                } catch (e) {
                    root.available = false;
                }
            }
        }
    }

    EventSubscription {
        stream: "light"
        enabled: root.listening
        onEvent: line => root.read(line)
    }

    IpcHandler {
        target: "autoBrightness"

        function describe(): string {
            return JSON.stringify({
                available: root.available,
                enabled: Settings.automaticBrightness,
                listening: root.listening,
                following: root.following,
                lux: root.lux,
                followed: root.followed,
                level: root.lux >= 0 ? LightCurve.levelAt(root.curve, root.lux) : -1,
                curve: root.curve,
                learned: root.learned,
                dev: root.dev
            });
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.autobrightness"
    }
}
