import QtQuick
import qs.config
import qs.components
import qs.services

// What is kept of the clipboard, and whether it goes to the paired phones, asked only once there is one.
Column {
    id: root

    spacing: Theme.px(2)

    component Note: Label {
        width: root.width
        leftPadding: Theme.px(6)
        rightPadding: Theme.px(6)
        bottomPadding: Theme.px(6)
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    ErrorBanner {
        width: root.width
        text: Settings.saveFailed ? I18n.t("privacySettings.saveFailed") : ""
    }

    SwitchRow {
        width: root.width
        icon: Icons.clipboard
        iconColor: Theme.muted
        title: I18n.t("privacySettings.history")
        checked: Settings.clipboardHistory
        onToggled: Settings.set("clipboardHistory", Settings.clipboardHistory ? false : undefined)
    }

    Note {
        text: I18n.t("privacySettings.historyNote")
    }

    SwitchRow {
        width: root.width
        visible: Phone.paired
        icon: Icons.phone
        iconColor: Theme.muted
        title: I18n.t("privacySettings.phone")
        checked: Settings.clipboardToPhone
        onToggled: Settings.set("clipboardToPhone", Settings.clipboardToPhone ? false : undefined)
    }

    Note {
        visible: Phone.paired
        text: I18n.t("privacySettings.phoneNote")
    }

    ErrorBanner {
        width: root.width
        text: Phone.paired && Phone.failed ? I18n.t("privacySettings.phoneFailed") : ""
    }

    // Tried again when the page opens, as what stopped it may be gone.
    Component.onCompleted: {
        if (Phone.failed)
            Phone.apply();
    }
}
