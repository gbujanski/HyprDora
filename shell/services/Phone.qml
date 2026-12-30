pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import qs.config

// What the phones paired through KDE Connect get of the clipboard. KDE Connect sends all of it unless told
// otherwise, passwords marked as such too, and keeps that for each phone on its own: here a marked password is
// never sent, and the rest only while the setting is on. It is written for a phone as soon as KDE Connect finds
// it, before anyone can pair it, as pairing alone sends what the clipboard holds.
Singleton {
    id: root

    // Whether any phone is paired.
    property bool paired: false
    // The setting was turned on since the last write, which then also turns on phones it had turned off; at any other
    // time a phone turned off in KDE Connect's own window stays off.
    property bool turnedOn: false
    // KDE Connect's settings could not be written, so a phone may get more than the setting says.
    property bool failed: false
    // Something changed while the last change was still being dealt with.
    property bool again: false

    /** Lists the phones, then writes for each what it gets. */
    function apply() {
        if (reader.running || writer.running) {
            again = true;
            return;
        }
        again = false;
        reader.running = true;
    }

    /**
     * Reads busctl's answer to a call of devices().
     * @param {string} line  JSON, or nothing when KDE Connect does not run
     * @returns {list} the phones' ids
     */
    function ids(line) {
        try {
            return JSON.parse(line).data[0];
        } catch (e) {
            return [];
        }
    }

    readonly property bool ready: Settings.fileReady
    readonly property bool sending: Settings.clipboardToPhone

    onReadyChanged: {
        if (ready)
            apply();
    }
    onSendingChanged: {
        // Read at the start rather than turned on.
        if (!ready)
            return;
        turnedOn = sending;
        apply();
    }
    Component.onCompleted: {
        if (ready)
            apply();
    }

    EventSubscription {
        stream: "phones"
        enabled: root.ready
        onEvent: root.apply()
    }

    // Every phone KDE Connect knows, then the paired ones, a line each.
    Process {
        id: reader
        command: ["sh", "-c", 'for paired in false true; do busctl --user --auto-start=no --json=short call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon devices bb false "$paired" 2>/dev/null || echo; done']
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                root.paired = root.ids(lines[1]).length > 0;
                const share = !root.sending ? "false" : root.turnedOn ? "true" : "";
                writer.command = ["sh", Quickshell.shellPath("scripts/phone-clipboard.sh"), share, ...root.ids(lines[0])];
                writer.running = true;
            }
        }
    }

    Process {
        id: writer
        onExited: code => {
            root.failed = code !== 0;
            // Kept after a failure, for the next try, and when the setting changed meanwhile.
            if (!root.failed && !root.again)
                root.turnedOn = false;
            if (root.failed)
                console.warn(log, "cannot write what the phones get of the clipboard");
            if (root.again)
                Qt.callLater(root.apply);
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.phone"
    }
}
