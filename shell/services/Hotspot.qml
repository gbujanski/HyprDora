pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The Wi-Fi hotspot: the computer shares its connection, from a cable or a phone, over its Wi-Fi card, which
// leaves the network it was on meanwhile. The first one is named after the computer, with a random password;
// NetworkManager keeps it as the profile "Hotspot" for the next time. The password goes to the helper only on
// standard input, as for a new network.
Singleton {
    id: root

    readonly property bool active: Network.hotspotActive
    // The profile just made, until a read of NetworkManager's profiles lists it.
    property string madeUuid: ""
    readonly property string uuid: Network.hotspot.uuid ?? madeUuid
    readonly property string ssid: Network.hotspot.ssid ?? ""
    readonly property bool busy: starter.running || stopper.running
    readonly property bool stopping: stopper.running
    property string error: ""

    /** Turns the hotspot on, made first when there is none. */
    function turnOn() {
        start({
            hotspot: true,
            uuid: uuid
        });
    }

    /**
     * Gives the saved hotspot a new name or password and turns it on with them.
     * @param {string} ssid  new name, or empty to keep it
     * @param {string} password  new password, or empty to keep it
     */
    function change(ssid, password) {
        if (uuid !== "")
            start({
                hotspot: true,
                uuid: uuid,
                ssid: ssid,
                password: password
            });
    }

    /** Turns the hotspot off; NetworkManager then joins a saved network again. */
    function turnOff() {
        if (busy || uuid === "")
            return;
        error = "";
        stopper.command = ["nmcli", "connection", "down", "uuid", uuid];
        stopper.running = true;
    }

    /**
     * Sends a request to the helper.
     * @param {object} request  as nm-connect.py takes it
     */
    function start(request) {
        if (busy)
            return;
        error = "";
        starter.pendingRequest = JSON.stringify(request);
        starter.resultReceived = false;
        starter.running = true;
    }

    /**
     * Maps a helper result to a user message.
     * @param {object} result  parsed helper output
     * @returns {string}
     */
    function messageFor(result) {
        switch (result.reason) {
        case "no_device":
            return I18n.t("wifi.error.noDevice");
        case "no_access_point":
            return I18n.t("hotspot.error.noAccessPoint");
        case "no_password":
            return I18n.t("wifi.share.noPassword");
        default:
            return I18n.t("hotspot.error.failed");
        }
    }

    // Kept longer, it would stand for a profile deleted since, and the hotspot could not turn on.
    Connections {
        target: Network
        function onHotspotChanged() {
            // A read begun before the profile was made finds none.
            if (Network.hotspot.uuid !== undefined)
                root.madeUuid = "";
        }
    }

    Process {
        id: starter

        property string pendingRequest: ""
        property bool resultReceived: false

        // It ends with the shell, as the shell's service leaves processes running across a restart.
        command: ["setpriv", "--pdeathsig", "TERM", "python3", "-I", Quickshell.shellPath("scripts/nm-connect.py")]
        stdinEnabled: true

        // The request may hold the password: it goes only through stdin and is never stored.
        onStarted: {
            write(pendingRequest + "\n");
            pendingRequest = "";
        }

        stdout: SplitParser {
            onRead: line => {
                starter.resultReceived = true;
                try {
                    const result = JSON.parse(line);
                    if (result.ok) {
                        if (result.uuid)
                            root.madeUuid = result.uuid;
                        Network.refreshHotspot();
                    } else {
                        root.error = root.messageFor(result);
                    }
                    console.debug(log, "Hotspot helper result:", result.ok ? "ok" : result.reason, result.activeReason ?? "", result.deviceReason ?? "");
                } catch (e) {
                    root.error = I18n.t("hotspot.error.failed");
                }
            }
        }

        onExited: {
            if (!resultReceived)
                root.error = I18n.t("hotspot.error.failed");
        }
    }

    Process {
        id: stopper
        onExited: code => {
            if (code !== 0)
                root.error = I18n.t("hotspot.error.stop");
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.hotspot"
    }
}
