pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Copies secrets, such as a secret note or a recovery key: the copy is marked sensitive, so the clipboard
// history leaves it out, and the clipboard is cleared 30 seconds later if it still holds it.
Singleton {
    id: root

    /**
     * Copies a secret.
     * @param {string} text  the secret
     */
    function copySecret(text) {
        copier.createObject(root, {
            secret: text
        }).running = true;
        clearCheck.sum = Qt.md5(text);
        clearCheck.restart();
    }

    Component {
        id: copier

        Process {
            property string secret: ""

            command: ["wl-copy", "--sensitive"]
            stdinEnabled: true

            // The secret goes only through stdin and is not kept.
            onStarted: {
                write(secret);
                secret = "";
                stdinEnabled = false;
            }
            // wl-copy leaves a child holding the clipboard behind and exits.
            onExited: destroy()
        }
    }

    Timer {
        id: clearCheck

        property string sum: ""

        interval: 30 * 1000
        onTriggered: Quickshell.execDetached(["sh", "-c", '[ "$(wl-paste --no-newline 2>/dev/null | md5sum | cut -d " " -f 1)" = "$1" ] && wl-copy --clear', "hyprdora-clipboard", sum])
    }
}
