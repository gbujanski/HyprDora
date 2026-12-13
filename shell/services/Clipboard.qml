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
    }

    Component {
        id: copier

        Process {
            property string secret: ""

            // The clipboard holds the secret only while this wl-copy runs: it ends by itself once something
            // else is copied, and the time limit clears the secret even if the shell has stopped meanwhile.
            // sh reads all of it before it leaves wl-copy behind; the x keeps line breaks at its end.
            command: ["sh", "-c", 'text=$(cat; echo x); printf %s "${text%x}" | timeout 30 wl-copy --foreground --sensitive &']
            stdinEnabled: true

            // The secret goes only through stdin and is not kept.
            onStarted: {
                write(secret);
                secret = "";
                stdinEnabled = false;
            }
            onExited: destroy()
        }
    }
}
