pragma Singleton

import QtQuick
import Quickshell

// Restarts the shell's service for what Quickshell reads only at start. The restart waits while the shell
// holds the session lock: stopping then would log out from the lock screen, and leave Hyprland's fallback
// screen in place of the update screen.
Singleton {
    id: root

    property bool pending: false

    /**
     * Restarts the shell, once the screen is unlocked. A development shell leaves the installed one alone
     * and only says so.
     * @param {string} reason  what changed, for the log
     */
    function request(reason) {
        if (Quickshell.env("HYPRDORA_SHELL")) {
            console.info(log, reason, "- restart the shell to see it");
            return;
        }
        console.info(log, reason, "- restarting the shell");
        pending = true;
    }

    // Time for a changed settings file to be written.
    Timer {
        interval: 500
        running: root.pending && !Lock.stopEndsSession && !Updates.updating
        onTriggered: {
            root.pending = false;
            Quickshell.execDetached(["systemctl", "--user", "restart", "hyprdora-shell.service"]);
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.restart"
        defaultLogLevel: LoggingCategory.Info
    }
}
