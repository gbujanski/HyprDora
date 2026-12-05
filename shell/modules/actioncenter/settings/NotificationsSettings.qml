import QtQuick
import qs.config
import qs.components
import qs.services

// Do Not Disturb, then the applications that sent notifications, each with how its notifications show: with
// a pop-up and in the history, in the history only, as a pop-up only, or not at all, chosen beside it.
Column {
    id: root

    // The settings menu, which shows the choices.
    property Item menu: null

    readonly property var modes: ["all", "history", "popup", "off"].map(mode => ({
                value: mode,
                label: I18n.t(`notificationSettings.mode.${mode}`)
            }))

    spacing: Theme.px(2)

    ItemRow {
        width: root.width
        icon: Notifications.dnd ? Icons.bellOff : Icons.bell
        iconColor: Notifications.dnd ? Theme.accent : Theme.muted
        title: I18n.t("notifications.dnd")
        onClicked: Notifications.dnd = !Notifications.dnd

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: Notifications.dnd
            onToggled: Notifications.dnd = !Notifications.dnd
        }
    }

    SectionTitle {
        topPadding: Theme.px(8)
        text: I18n.t("notificationSettings.apps")
    }

    Repeater {
        model: Notifications.apps

        ItemRow {
            id: app

            required property var modelData

            width: root.width
            image: modelData.icon || "application-x-executable"
            title: modelData.name
            interactive: false

            trailing: TextButton {
                id: choice
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.t(`notificationSettings.mode.${app.modelData.mode}`)
                onClicked: root.menu?.openSubmenu(choice, root.modes, app.modelData.mode, value => Notifications.setMode(app.modelData.app, value), I18n.t("notificationSettings.modeNote"))
            }
        }
    }

    EmptyState {
        visible: Notifications.apps.length === 0
        width: root.width
        text: I18n.t("notificationSettings.none")
    }
}
