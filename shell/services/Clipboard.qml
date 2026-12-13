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
        runWith(["wl-copy", "--sensitive"], text);
        clearCheck.sum = Qt.md5(text);
        clearCheck.restart();
    }

    /**
     * Runs a program with a text on its standard input, which other users cannot see, unlike its arguments.
     * @param {list<string>} command  the program and its arguments
     * @param {string} input  the text
     */
    function runWith(command, input) {
        const call = caller.createObject(root, {
            input: input
        });
        call.command = command;
        call.running = true;
    }

    Component {
        id: caller

        Process {
            property string input: ""

            stdinEnabled: true

            // The text is not kept.
            onStarted: {
                write(input);
                input = "";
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
        // The sum goes on standard input too, as a short secret can be guessed from it.
        onTriggered: root.runWith(["sh", "-c", 'read -r sum; [ "$(wl-paste --no-newline 2>/dev/null | md5sum | cut -d " " -f 1)" = "$sum" ] && wl-copy --clear'], sum + "\n")
    }
}
