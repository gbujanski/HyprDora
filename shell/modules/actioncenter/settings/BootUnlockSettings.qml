import QtQuick
import qs.config
import qs.components
import qs.services

// One password at start, under the account's password: a switch that unlocks the disk through the TPM with
// the account's password and logs in with it, a new recovery key, and binding the TPM again after it refused.
// Only for an administrator, and only where the disk is encrypted and the computer has a TPM 2.0; otherwise
// a line says why. A recovery key just made shows until the user says it is saved, even across closing.
Column {
    id: root

    // The form open: "", "enable", "disable", "recoveryKey" or "rebind".
    property string form: ""
    property bool copied: false
    // Turning off with the recovery key, once the TPM refused the password; until the form closes.
    property bool keyNeeded: false
    // The TPM refused the password: binding again is the way back.
    readonly property bool refused: BootUnlock.startState === "none" || BootUnlock.startState === "mismatch" || BootUnlock.wrongField === "pin"
    readonly property bool needsKey: form === "rebind" || (form === "disable" && keyNeeded)
    readonly property bool matching: form !== "disable" || newDisk.text === repeatDisk.text
    readonly property bool ready: BootUnlock.busy === "" && password.text !== "" && matching && (form !== "enable" || disk.text !== "") && (form !== "disable" || newDisk.text !== "") && (!needsKey || recoveryKey.text !== "")

    function open(name) {
        BootUnlock.reset();
        clear();
        keyNeeded = false;
        form = name;
        Qt.callLater(() => (name === "enable" ? disk : name === "rebind" ? recoveryKey : password).focusInput());
    }

    function close() {
        BootUnlock.reset();
        clear();
        keyNeeded = false;
        form = "";
    }

    function clear() {
        disk.clear();
        password.clear();
        newDisk.clear();
        repeatDisk.clear();
        recoveryKey.clear();
    }

    function submit() {
        if (!ready)
            return;
        switch (form) {
        case "enable":
            BootUnlock.enable(disk.text, password.text);
            break;
        case "disable":
            BootUnlock.disable(password.text, newDisk.text, needsKey ? recoveryKey.text : "");
            break;
        case "recoveryKey":
            BootUnlock.newRecoveryKey(password.text);
            break;
        case "rebind":
            BootUnlock.rebind(recoveryKey.text, password.text);
            break;
        }
    }

    function errorText() {
        if (form === "disable" && !matching && repeatDisk.text !== "")
            return I18n.t("user.passwordsDiffer");
        switch (BootUnlock.wrongField) {
        case "disk":
            return I18n.t("bootUnlock.wrongDisk");
        case "password":
            return I18n.t("user.passwordWrong");
        case "recoveryKey":
            return I18n.t("bootUnlock.wrongRecoveryKey");
        case "pin":
            return I18n.t(BootUnlock.lastCommand === "change-password" ? "bootUnlock.notChanged" : "bootUnlock.refused");
        }
        return BootUnlock.error;
    }

    visible: BootUnlock.admin
    spacing: Theme.px(8)

    Component.onCompleted: {
        BootUnlock.refresh();
        Printers.readAdded();
    }
    // A recovery key not yet saved stays, and shows again when the settings open.
    Component.onDestruction: BootUnlock.reset()

    // A finished command closes its form; its passwords leave the fields.
    Connections {
        target: BootUnlock
        function onDoneChanged() {
            if (BootUnlock.done && root.form !== "") {
                root.clear();
                root.keyNeeded = false;
                root.form = "";
            }
        }
        function onWrongFieldChanged() {
            if (BootUnlock.wrongField === "pin" && root.form === "disable") {
                root.keyNeeded = true;
                Qt.callLater(() => recoveryKey.focusInput());
            }
        }
    }

    SectionTitle {
        topPadding: Theme.px(6)
        text: I18n.t("bootUnlock.title")
    }

    Label {
        width: root.width
        visible: text !== ""
        text: {
            switch (BootUnlock.support) {
            case "unencrypted":
            case "unsupported":
            case "noTpm":
                return I18n.t(`bootUnlock.${BootUnlock.support}`);
            case "ready":
                return BootUnlock.owner !== "" && !BootUnlock.enabled ? I18n.t("bootUnlock.otherAccount", {
                    login: BootUnlock.owner
                }) : "";
            }
            return "";
        }
        color: Theme.muted
        wrapMode: Text.WordWrap
    }

    SwitchRow {
        width: root.width
        visible: BootUnlock.support === "ready" && (BootUnlock.owner === "" || BootUnlock.enabled)
        icon: Icons.lock
        iconColor: Theme.muted
        title: I18n.t("bootUnlock.switch")
        checked: BootUnlock.enabled
        onToggled: {
            if (BootUnlock.busy === "" && BootUnlock.recoveryKey === "")
                root.form === "" ? root.open(BootUnlock.enabled ? "disable" : "enable") : root.close();
        }
    }

    Flow {
        width: root.width
        visible: BootUnlock.enabled && root.form === "" && BootUnlock.recoveryKey === ""
        spacing: Theme.px(8)

        TextButton {
            visible: root.refused
            text: I18n.t("bootUnlock.bindAgain")
            primary: true
            onClicked: root.open("rebind")
        }

        TextButton {
            text: I18n.t("bootUnlock.newRecoveryKey")
            onClicked: root.open("recoveryKey")
        }
    }

    // Outside a form, a refusal the password change met.
    ErrorBanner {
        width: root.width
        text: root.form === "" ? root.errorText() : ""
    }

    Column {
        width: root.width
        visible: root.form !== ""
        spacing: Theme.px(8)

        Label {
            visible: root.form === "enable"
            text: I18n.t("bootUnlock.diskPassword")
            color: Theme.muted
            font.pixelSize: Theme.fontSizeSmall
        }

        TextField {
            id: disk
            width: root.width
            visible: root.form === "enable"
            secret: true
            onAccepted: password.focusInput()
        }

        Label {
            visible: root.needsKey
            text: I18n.t("bootUnlock.recoveryKey")
            color: Theme.muted
            font.pixelSize: Theme.fontSizeSmall
        }

        TextField {
            id: recoveryKey
            width: root.width
            visible: root.needsKey
            secret: true
            onAccepted: root.form === "rebind" ? password.focusInput() : root.submit()
        }

        Label {
            text: I18n.t("bootUnlock.yourPassword")
            color: Theme.muted
            font.pixelSize: Theme.fontSizeSmall
        }

        TextField {
            id: password
            width: root.width
            secret: true
            onAccepted: root.form === "disable" ? newDisk.focusInput() : root.submit()
        }

        Label {
            visible: root.form === "disable"
            text: I18n.t("bootUnlock.newDiskPassword")
            color: Theme.muted
            font.pixelSize: Theme.fontSizeSmall
        }

        TextField {
            id: newDisk
            width: root.width
            visible: root.form === "disable"
            secret: true
            onAccepted: repeatDisk.focusInput()
        }

        Label {
            visible: root.form === "disable"
            text: I18n.t("user.repeatPassword")
            color: Theme.muted
            font.pixelSize: Theme.fontSizeSmall
        }

        TextField {
            id: repeatDisk
            width: root.width
            visible: root.form === "disable"
            secret: true
            onAccepted: root.submit()
        }

        ErrorBanner {
            width: root.width
            text: root.errorText()
        }

        Row {
            spacing: Theme.px(8)

            TextButton {
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.t(`bootUnlock.submit.${root.form}`)
                primary: true
                active: root.ready
                onClicked: root.submit()
            }

            TextButton {
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.t("common.cancel")
                active: BootUnlock.busy === ""
                onClicked: root.close()
            }

            Spinner {
                anchors.verticalCenter: parent.verticalCenter
                running: BootUnlock.busy !== ""
            }
        }
    }

    // A new recovery key, until the user says it is saved: copying or printing it leaves it shown.
    Column {
        width: root.width
        visible: BootUnlock.recoveryKey !== ""
        spacing: Theme.px(8)

        Label {
            text: I18n.t("bootUnlock.recoveryKey")
            font.pixelSize: Theme.fontSizeTitle
        }

        // Two groups a line, to read and write down; not selectable, so it leaves only through the sensitive
        // copy.
        Label {
            width: root.width
            text: BootUnlock.recoveryKey.split("-").reduce((lines, group, i) => lines + (i === 0 ? "" : i % 2 === 0 ? "\n" : "-") + group, "")
            font.family: "monospace"
            font.pixelSize: Theme.fontSizeLarge
        }

        Label {
            width: root.width
            text: I18n.t("bootUnlock.keepKey")
            color: Theme.muted
            wrapMode: Text.WordWrap
        }

        Row {
            spacing: Theme.px(8)

            TextButton {
                text: root.copied ? I18n.t("bootUnlock.copied") : I18n.t("bootUnlock.copy")
                onClicked: {
                    Clipboard.copySecret(BootUnlock.recoveryKey);
                    root.copied = true;
                }
            }

            TextButton {
                visible: Printers.printers.length > 0
                text: I18n.t("bootUnlock.print")
                onClicked: BootUnlock.printRecoveryKey()
            }

            TextButton {
                text: I18n.t("bootUnlock.saved")
                primary: true
                onClicked: {
                    root.copied = false;
                    BootUnlock.forgetRecoveryKey();
                }
            }
        }
    }
}
