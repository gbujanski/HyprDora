pragma Singleton

import QtQuick
import Quickshell

// Restarts the shell's service for what Quickshell reads only at start. The restart waits while the shell
// holds the session lock: stopping then would log out from the lock screen, and leave Hyprland's fallback
// screen in place of the update screen. It waits too while the account's password is being changed, as only the
// shell can then give the TPM the new one, while one password at start is being changed, while its recovery key
// is shown and not yet saved, as only the shell still has it, and while a secret note's text is on its way to the
// keyring or was refused by it, for the same reason; and while the open note has changes not saved, rather than
// close it under the user's hands.
Singleton {
    id: root

    property bool pending: false

    /**
     * Restarts the shell, once nothing needs it any more. A development shell leaves the installed one alone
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
        running: root.pending && !Lock.stopEndsSession && !Updates.updating && UserAccount.passwordState !== "changing" && BootUnlock.busy === "" && BootUnlock.recoveryKey === "" && !Notes.unsettled && !Panels.holding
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
