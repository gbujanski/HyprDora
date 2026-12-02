pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.base
import qs.config

// System sounds from the freedesktop sound theme, played with pw-play through the default output, so they follow
// its volume. Each event is on or off in Settings.sounds. The services that know of an event play its sound;
// devices and the charger, which no service follows otherwise, are watched here.
Singleton {
    id: root

    readonly property string themeDir: "/usr/share/sounds/freedesktop/stereo"
    // The sounds' stream, by a name the list of applications' volumes leaves out.
    readonly property string streamName: "hyprdora-sound"
    // Sounds playing now, by name: a sound asked for again while it plays, as with a volume key held or a dock
    // bringing several devices at once, is heard once.
    property var playing: ({})

    /**
     * Plays a sound of the theme when its event is on.
     * @param {string} event  key in Settings.sounds
     * @param {string} name  sound's name in the theme, such as "screen-capture"
     */
    function play(event, name) {
        if (!Settings.sounds[event] || playing[name])
            return;
        playing[name] = true;
        player.createObject(root, {
            name: name,
            command: ["pw-play", "--media-role=Notification", "--properties", `{ node.name = "${streamName}" }`, `${themeDir}/${name}.oga`],
            running: true
        });
    }

    Component {
        id: player

        Process {
            property string name
            property bool started: false

            onStarted: started = true
            onExited: exitCode => {
                if (exitCode !== 0)
                    console.warn(log, "pw-play failed for", name);
            }
            // Ended either way: a program that cannot start never exits.
            onRunningChanged: {
                if (running)
                    return;
                if (!started)
                    console.warn(log, "pw-play did not start");
                delete root.playing[name];
                destroy();
            }
        }
    }

    // The charger is followed once UPower has read the battery, as the battery warning waits for it; until then
    // it reports the charger as unplugged, which would sound at every start.
    Connections {
        target: UPower
        enabled: Power.hasBattery && (Power.battery?.ready ?? false)

        function onOnBatteryChanged() {
            root.play("power", UPower.onBattery ? "power-unplug" : "power-plug");
        }
    }

    // A USB device plugged in or out; its interfaces bring events of their own, which the subsystem leaves out.
    EventSubscription {
        stream: "usbDevices"
        enabled: Settings.sounds.devices
        onEvent: line => {
            const action = line.match(/^UDEV\s+\[[^\]]*\]\s+(add|remove)\s/)?.[1];
            if (action)
                root.play("devices", action === "add" ? "device-added" : "device-removed");
        }
    }

    IpcHandler {
        target: "sounds"

        // The events on, and the sounds playing now.
        function describe(): string {
            return JSON.stringify({
                sounds: Settings.sounds,
                playing: Object.keys(root.playing)
            });
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.sounds"
    }
}
