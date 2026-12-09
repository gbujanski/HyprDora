pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import qs.config

// The user's own account: the full name, kept by AccountsService, which the login screen and other desktops
// read too and which needs no password to change; and the password, changed through passwd so that PAM checks
// the current one, judges the new one and gives the keyring the new password too, and the TPM when the disk
// opens with it at start.
Singleton {
    id: root

    readonly property string login: Quickshell.env("USER") ?? ""
    property string realName: ""
    // The full name, or the login without one.
    readonly property string name: realName.trim() || login
    property bool savingName: false
    property string nameError: ""
    // "" | "changing" | "changed"
    property string passwordState: ""
    property string passwordError: ""
    // AccountsService's object for the user, found on the first read.
    property string path: ""
    // A change reported during a read, which may have fetched the value from before it.
    property bool readAgain: false

    /** Reads the full name again. */
    function refresh() {
        if (finder.running || reader.running) {
            readAgain = true;
            return;
        }
        if (path === "")
            finder.running = true;
        else
            reader.running = true;
    }

    /**
     * Sets the full name.
     * @param {string} text  such as Anna Kowalska; an empty one leaves only the login
     */
    function setRealName(text) {
        const value = text.trim();
        if (savingName || value === realName)
            return;
        if (path === "") {
            nameError = I18n.t("user.nameFailed");
            return;
        }
        savingName = true;
        nameError = "";
        nameWriter.command = ["busctl", "call", "--", "org.freedesktop.Accounts", path, "org.freedesktop.Accounts.User", "SetRealName", "s", value];
        nameWriter.running = true;
    }

    /**
     * Changes the password.
     * @param {string} current  the current password
     * @param {string} next  the new password
     */
    function changePassword(current, next) {
        if (passwordState === "changing")
            return;
        passwordState = "changing";
        passwordError = "";
        passwordChanger.resultReceived = false;
        passwordChanger.current = current;
        passwordChanger.next = next;
        passwordChanger.pendingRequest = JSON.stringify({
            current: current,
            new: next,
            language: I18n.language
        });
        passwordChanger.running = true;
    }

    /** Forgets the outcome of the last password change, as when its form closes. */
    function resetPassword() {
        if (passwordState !== "changing") {
            passwordState = "";
            passwordError = "";
        }
    }

    Component.onCompleted: refresh()

    // AccountsService reports a change of any user; the name is read again only for ours.
    EventSubscription {
        stream: "accounts"
        onEvent: line => {
            // The path ends there: User1000 is not User10001.
            if (root.path !== "" && new RegExp(`${root.path}(\\D|$)`).test(line))
                root.refresh();
        }
    }

    Process {
        id: finder

        command: ["busctl", "--json=short", "call", "org.freedesktop.Accounts", "/org/freedesktop/Accounts", "org.freedesktop.Accounts", "FindUserByName", "s", root.login]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.path = JSON.parse(text).data[0];
                    reader.running = true;
                } catch (e) {
                    console.warn(log, "AccountsService does not know the user", root.login);
                }
            }
        }
    }

    Process {
        id: reader

        command: ["busctl", "--json=short", "get-property", "org.freedesktop.Accounts", root.path, "org.freedesktop.Accounts.User", "RealName"]

        onExited: {
            if (root.readAgain) {
                root.readAgain = false;
                running = true;
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.realName = JSON.parse(text).data;
                } catch (e) {
                    console.warn(log, "unreadable full name");
                }
            }
        }
    }

    Process {
        id: nameWriter

        stderr: StdioCollector {
            id: nameWriterErrors
        }

        onExited: exitCode => {
            root.savingName = false;
            if (exitCode !== 0) {
                console.warn(log, "the full name was not saved:", nameWriterErrors.text.trim());
                root.nameError = I18n.t("user.nameFailed");
            }
            root.refresh();
        }
    }

    Process {
        id: passwordChanger

        property string pendingRequest: ""
        property bool resultReceived: false
        // Both passwords, until passwd ends: the TPM takes the new one too when the disk opens with it.
        property string current: ""
        property string next: ""

        // It ends with the shell, and passwd with it, as the pseudo-terminal closes.
        command: ["setpriv", "--pdeathsig", "TERM", "python3", "-I", Quickshell.shellPath("scripts/change-password.py")]
        stdinEnabled: true

        // The request holds both passwords: it goes only through stdin and is never stored.
        onStarted: {
            write(pendingRequest + "\n");
            pendingRequest = "";
        }

        stdout: SplitParser {
            onRead: line => {
                passwordChanger.resultReceived = true;
                let result = {};
                try {
                    result = JSON.parse(line);
                } catch (e) {}
                console.debug(log, "password change:", result.result);
                root.passwordState = result.result === "changed" ? "changed" : "";
                switch (result.result) {
                case "changed":
                    BootUnlock.changePassword(passwordChanger.current, passwordChanger.next);
                    break;
                case "wrong":
                    root.passwordError = I18n.t("user.passwordWrong");
                    break;
                case "rejected":
                    // pam_pwquality's reason, in the shell's language, without its "BAD PASSWORD:" prefix.
                    root.passwordError = result.message.split("\n").map(m => {
                        const colon = m.indexOf(": ");
                        const prefix = m.slice(0, colon);
                        return colon > 0 && prefix === prefix.toUpperCase() ? m.slice(colon + 2) : m;
                    }).join("\n");
                    break;
                default:
                    console.warn(log, "the password was not changed:", result.message ?? line);
                    // PAM's reason, such as a password changed too recently, in the shell's language.
                    root.passwordError = result.message || I18n.t("user.passwordFailed");
                }
            }
        }

        onExited: {
            current = "";
            next = "";
            if (!resultReceived) {
                root.passwordState = "";
                root.passwordError = I18n.t("user.passwordFailed");
            }
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.user"
    }

    IpcHandler {
        target: "user"

        function describe(): string {
            return JSON.stringify({
                login: root.login,
                realName: root.realName,
                name: root.name,
                path: root.path,
                passwordState: root.passwordState,
                passwordError: root.passwordError
            });
        }
    }
}
