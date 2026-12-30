import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.config
import qs.services

// Low-battery warnings shown as toasts that stay until closed. They stay out of the history, so an old
// warning never lingers there. Each threshold warns once until the battery charges above the low one;
// plugging in closes the warnings.
Scope {
    id: root

    // 0: none, 1: low, 2: critical.
    property int warned: 0
    // Every warning still on screen, so that plugging in closes each of them.
    property var shown: []

    // The level is 0 until UPower data loads, which would be a false alarm. Translations load after
    // startup too, and a warning sent before them would have no text.
    readonly property bool ready: I18n.loaded && Power.hasBattery && (Power.battery?.ready ?? false)
    // UPower's values change one at a time, and a handler run halfway through would read a state that never
    // was, such as plugged in, and warn again: the state is read once every change has arrived.
    readonly property var inputs: [ready, UPower.onBattery, Power.charging, Power.level]

    onInputsChanged: Qt.callLater(evaluate)
    Component.onCompleted: evaluate()

    function evaluate() {
        if (!ready)
            return;
        if (!UPower.onBattery || Power.charging) {
            close();
            // Plugged in only for a moment, the battery has not charged, and its warning is not sent again.
            if (Power.level > Settings.batteryLow)
                warned = 0;
            return;
        }
        const severity = Power.level <= Settings.batteryCritical ? 2 : Power.level <= Settings.batteryLow ? 1 : 0;
        // Escalate only, so jitter around a threshold does not repeat the warning.
        if (severity > warned) {
            warned = severity;
            send(severity);
        }
    }

    function send(level) {
        const critical = level >= 2;
        const percent = Math.round(Power.level * 100);
        const time = Power.secondsLeft > 0 ? I18n.t("battery.warning.timeLeft", {
            time: Power.formatTime(Power.secondsLeft)
        }) : "";
        const summary = critical ? I18n.t("battery.warning.criticalTitle") : I18n.t("battery.warning.lowTitle");
        const body = I18n.t("battery.warning.level", {
            percent,
            time
        }) + " " + (critical ? I18n.t("battery.warning.criticalBody") : I18n.t("battery.warning.lowBody"));
        // Neither level expires on its own, so it cannot be missed, and both show during Do Not Disturb.
        // Its own sound rather than the notification sound.
        const command = ["notify-send", "--print-id", "--transient", `--hint=boolean:${Notifications.ignoreDndHint}:true`, "--hint=boolean:suppress-sound:true", `--app-name=${I18n.t("battery.appName")}`, ...Notifications.glyphArgs(Icons.battery(Power.level, false), critical ? "error" : "warning"), `--urgency=${critical ? "critical" : "normal"}`, "--expire-time=0"];
        // Critical replaces the low warning instead of adding a second one.
        if (shown.length > 0)
            command.push(`--replace-id=${shown[shown.length - 1]}`);
        command.push("--", summary, body);
        sender.command = command;
        sender.running = true;
        Sounds.play("battery", critical ? "dialog-error" : "dialog-warning");
    }

    function close() {
        for (const id of shown)
            Quickshell.execDetached(["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications", "--method", "org.freedesktop.Notifications.CloseNotification", String(id)]);
        shown = [];
    }

    Process {
        id: sender
        stdout: StdioCollector {
            onStreamFinished: {
                const id = parseInt(text.trim());
                if (!isNaN(id) && !root.shown.includes(id))
                    root.shown = [...root.shown, id];
            }
        }
    }

    IpcHandler {
        target: "batterywarning"

        function describe(): string {
            return JSON.stringify({
                ready: root.ready,
                onBattery: UPower.onBattery,
                charging: Power.charging,
                level: Power.level,
                warned: root.warned,
                shown: root.shown
            });
        }
    }
}
