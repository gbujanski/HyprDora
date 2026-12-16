import QtQuick
import qs.config
import qs.services

// A new recovery key for the disk, until the user says it is saved: copying or printing it leaves it shown.
Column {
    id: root

    required property string key
    property bool copied: false

    signal saved

    spacing: Theme.px(8)

    Label {
        text: I18n.t("bootUnlock.recoveryKey")
        font.pixelSize: Theme.fontSizeTitle
    }

    // Two groups a line, to read and write down, with every dash, as the start takes all of them or none; not
    // selectable, so it leaves only through the sensitive copy.
    Label {
        width: root.width
        text: root.key.split("-").reduce((lines, group, i) => lines + (i === 0 ? "" : i % 2 === 0 ? "-\n" : "-") + group, "")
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
                Clipboard.copySecret(root.key);
                root.copied = true;
            }
        }

        TextButton {
            visible: Printers.printers.length > 0
            text: I18n.t("bootUnlock.print")
            onClicked: BootUnlock.printRecoveryKey(root.key)
        }

        TextButton {
            text: I18n.t("bootUnlock.saved")
            primary: true
            onClicked: {
                root.copied = false;
                root.saved();
            }
        }
    }
}
