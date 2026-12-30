pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// One password at start: the TPM opens the disk with the account's password, and SDDM logs in with the same
// password, which opens the keyring too. /usr/libexec/hyprdora/boot-unlock, run as root through pkexec, sets
// it up; every password goes to it on stdin. It is for one account at a time, and only on a LUKS2 disk with
// a TPM 2.0. When the start went otherwise, the TPM having refused or the password typed being an old one,
// a notification after login offers to bind it again with the recovery key.
Singleton {
    id: root

    // "" until read, "unencrypted", "unsupported" (the root file system not straight on LUKS2, as with LVM
    // between them), "noTpm" or "ready".
    property string support: ""
    property bool admin: false
    // The account the disk opens for, or "" when it is off.
    property string owner: ""
    readonly property bool enabled: owner !== "" && owner === UserAccount.login
    // The TPM does not take the account's password: the start went without it, it refused the password since,
    // or a password change did not reach it. Until it is set up again.
    property bool refused: false
    // The command running, or "".
    property string busy: ""
    property string error: ""
    // The field the helper found wrong: "disk", "password", "recoveryKey", or "pin" when the TPM refused.
    property string wrongField: ""
    // A recovery key just made, kept only until the user says it is saved.
    property string recoveryKey: ""
    // Whether the last command finished.
    property bool done: false
    // The start is read once, when the shell starts; set up again since, the helper notes a new start.
    property bool startChecked: false
    // A password change waiting for another command to end, with both passwords.
    property var pendingPasswordChange: null

    /** Reads again whether the disk can be unlocked this way, and for whom. */
    function refresh() {
        if (!supportReader.running)
            supportReader.running = true;
        tpmFile.reload();
        autologinFile.reload();
    }

    /**
     * Turns it on.
     * @param {string} disk  the disk's current passphrase
     * @param {string} password  the account's password
     */
    function enable(disk, password) {
        run("enable", {
            disk: disk,
            password: password
        });
    }

    /**
     * Turns it off, giving the disk a passphrase of its own again.
     * @param {string} password  the account's password
     * @param {string} disk  the new passphrase
     * @param {string} key  the recovery key, when the TPM no longer takes the password; "" otherwise
     */
    function disable(password, disk, key) {
        const request = {
            password: password,
            disk: disk
        };
        if (key !== "")
            request.recoveryKey = key;
        run("disable", request);
    }

    /**
     * Makes a new recovery key in place of the old one.
     * @param {string} password  the account's password
     */
    function newRecoveryKey(password) {
        run("recovery-key", {
            password: password
        });
    }

    /**
     * Binds the TPM again, after it refused or the password changed elsewhere.
     * @param {string} key  the recovery key
     * @param {string} password  the account's password
     */
    function rebind(key, password) {
        run("rebind", {
            recoveryKey: key,
            password: password
        });
    }

    /**
     * Gives the TPM the account's new password, right after passwd changed it; nothing when it is off. While
     * another command runs it waits, turning it on included, which binds the TPM to the old password.
     * @param {string} current  the old password, which the TPM takes now
     * @param {string} next  the new one
     */
    function changePassword(current, next) {
        if (!enabled && busy !== "enable")
            return;
        const request = {
            // Of two changes waiting, the TPM has the password from before the first.
            current: pendingPasswordChange?.current ?? current,
            new: next
        };
        if (busy !== "")
            pendingPasswordChange = request;
        else
            run("change-password", request);
    }

    /** Forgets the recovery key shown, once the user has saved it. */
    function forgetRecoveryKey() {
        recoveryKey = "";
    }

    /** Forgets the outcome of the last command, as when its form closes. */
    function reset() {
        if (busy !== "")
            return;
        error = "";
        wrongField = "";
        done = false;
    }

    /**
     * Prints a recovery key on the default printer, or the first one.
     * @param {string} key  the key, as the settings or the update screen show it
     */
    function printRecoveryKey(key) {
        const printer = Printers.printers.find(p => p.isDefault) ?? Printers.printers[0];
        if (!printer || key === "")
            return;
        printJob.createObject(root, {
            secret: `${I18n.t("bootUnlock.printTitle", {
                host: SystemInfo.name
            })}\n\n${key}\n`
        }).start(printer.name);
    }

    function run(command, request) {
        if (busy !== "")
            return;
        busy = command;
        error = "";
        wrongField = "";
        done = false;
        helper.pendingRequest = JSON.stringify(request);
        helper.command = ["pkexec", "/usr/libexec/hyprdora/boot-unlock", command];
        helper.running = true;
    }

    /**
     * Offers in a notification to bind the TPM again, as the start did not go through it.
     * @param {string} state  "none", the TPM refused, or "mismatch", the password was an old one
     */
    function announce(state) {
        announcement.command = ["notify-send", `--app-name=${I18n.t("settings.user")}`, ...Notifications.glyphArgs(Icons.lock, "warning"), `--action=show=${I18n.t("bootUnlock.bindAgain")}`, "--", I18n.t(`bootUnlock.start.${state}`), I18n.t("bootUnlock.start.body")];
        announcement.running = true;
    }

    Component.onCompleted: refresh()

    onEnabledChanged: {
        if (enabled && !startChecked) {
            startChecked = true;
            startReader.running = true;
        }
    }

    Process {
        id: supportReader

        command: ["sh", "-c", 'lsblk --json --inverse --output NAME,TYPE,FSTYPE,FSVER "$(findmnt --noheadings --nofsroot --output SOURCE /)"; echo; id -Gn']

        stdout: StdioCollector {
            onStreamFinished: {
                const [json, groups] = text.split("\n}\n");
                let encrypted = false;
                let direct = false;
                try {
                    // The root file system's device first, what it lies on as its children; lsblk nests them only
                    // with NAME among the columns.
                    const devices = JSON.parse(json + "}").blockdevices ?? [];
                    const visit = list => (list ?? []).some(d => (d.fstype === "crypto_LUKS" && d.fsver === "2") || visit(d.children));
                    encrypted = visit(devices);
                    direct = devices[0]?.type === "crypt" && visit(devices[0].children);
                } catch (e) {
                    console.warn(log, "unreadable lsblk output");
                }
                root.admin = (groups ?? "").trim().split(/\s+/).includes("wheel");
                root.support = !encrypted ? "unencrypted" : !direct ? "unsupported" : tpmFile.text().trim() !== "2" ? "noTpm" : "ready";
            }
        }
    }

    FileView {
        id: tpmFile

        path: "/sys/class/tpm/tpm0/tpm_version_major"
        printErrors: false
    }

    FileView {
        id: autologinFile

        path: "/etc/sddm.conf.d/zz-hyprdora-boot-unlock.conf"
        printErrors: false
        onLoaded: root.owner = (/^User=(.*)$/m.exec(text()) ?? [])[1]?.trim() ?? ""
        onLoadFailed: root.owner = ""
    }

    // The newest entry root wrote to the journal in this start: SDDM's autologin, or the helper having set it
    // up again since; any program may write an entry, but only root's count. A member of wheel reads them.
    Process {
        id: startReader

        command: ["journalctl", "--boot", "--lines=1", "--output=json", "--output-fields=HYPRDORA_BOOT_UNLOCK", "MESSAGE_ID=742a13f111d145a0ba21c36352987ea6", "_UID=0"]

        stdout: StdioCollector {
            onStreamFinished: {
                let state = "";
                try {
                    state = JSON.parse(text).HYPRDORA_BOOT_UNLOCK ?? "";
                } catch (e) {
                    // No entry: SDDM did not try to log in by itself at this start.
                }
                // Otherwise "tpm", or "expired": the password was kept no longer, which says nothing of the TPM.
                if (state === "none" || state === "mismatch") {
                    root.refused = true;
                    root.announce(state);
                }
            }
        }
    }

    Process {
        id: helper

        property string pendingRequest: ""
        property bool answered: false
        // A key the helper made, which opens the disk only if the command then finishes.
        property string newKey: ""
        // An earlier password or key of the disk could not be removed.
        property bool leftover: false

        stdinEnabled: true

        // The request holds passwords: it goes only through stdin and is never stored.
        onStarted: {
            answered = false;
            newKey = "";
            leftover = false;
            write(pendingRequest + "\n");
            pendingRequest = "";
        }

        stdout: SplitParser {
            onRead: line => {
                let answer = {};
                try {
                    answer = JSON.parse(line);
                } catch (e) {
                    return;
                }
                if (answer.recoveryKey) {
                    helper.newKey = answer.recoveryKey;
                    return;
                }
                if (answer.leftover) {
                    helper.leftover = true;
                    return;
                }
                helper.answered = true;
                console.debug(log, root.busy, answer.result, answer.field ?? answer.message ?? "");
                if (answer.result === "done") {
                    root.done = true;
                    root.startChecked = true;
                    // Each has just had the TPM take the password, or turned it off.
                    root.refused = false;
                    if (helper.newKey !== "")
                        root.recoveryKey = helper.newKey;
                    if (helper.leftover) {
                        console.warn(log, root.busy, "left an earlier password or key on the disk");
                        // Not an error of a form, which closes with it: critical, so it shows during Do Not Disturb too.
                        Quickshell.execDetached(["notify-send", `--app-name=${I18n.t("settings.user")}`, "--urgency=critical", ...Notifications.glyphArgs(Icons.lock, "warning"), "--", I18n.t("bootUnlock.leftover.title"), root.busy === "recovery-key" ? I18n.t("bootUnlock.leftover.newKey") : I18n.t("bootUnlock.leftover.switch")]);
                    }
                } else if (answer.result === "wrong") {
                    root.wrongField = answer.field;
                    if (answer.field === "pin")
                        root.refused = true;
                } else {
                    console.warn(log, root.busy, "failed:", answer.message);
                    root.error = I18n.t("bootUnlock.failed");
                }
            }
        }

        onExited: exitCode => {
            // 126 is pkexec's for a password not given.
            if (!answered && exitCode !== 126)
                root.error = I18n.t("bootUnlock.failed");
            newKey = "";
            if (root.busy === "change-password" && !root.done) {
                // The account's password has changed already, whatever stopped the TPM's.
                root.refused = true;
                root.wrongField = "";
                root.error = I18n.t("bootUnlock.notChanged");
            }
            const on = root.busy === "enable" ? root.done : root.busy !== "disable" || !root.done;
            const request = root.pendingPasswordChange;
            root.pendingPasswordChange = null;
            root.busy = "";
            autologinFile.reload();
            if (request !== null && on)
                root.run("change-password", request);
        }
    }

    Process {
        id: announcement

        stdout: SplitParser {
            onRead: line => {
                if (line === "show")
                    Panels.openSettings("user");
            }
        }
    }

    // lp, given the recovery key on stdin. CUPS keeps a copy of a job, readable by root alone, for a day.
    Component {
        id: printJob

        Process {
            property string secret: ""

            function start(name) {
                command = ["lp", "-d", name, "-t", "HyprDora", "-"];
                running = true;
            }

            stdinEnabled: true
            onStarted: {
                write(secret);
                secret = "";
                stdinEnabled = false;
            }
            onExited: exitCode => {
                if (exitCode !== 0)
                    console.warn(log, "the recovery key was not printed");
                destroy();
            }
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.bootunlock"
    }
}
