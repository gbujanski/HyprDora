import QtQuick
import qs.config
import qs.components
import qs.services

// Do Not Disturb and whether a shared screen shows the pop-ups, then the applications that sent notifications, each with how its notifications show: with
// a pop-up and in the history, in the history only, as a pop-up only, or not at all, chosen under it.
Column {
    id: root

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

    SwitchRow {
        width: root.width
        icon: Icons.screenShare
        title: I18n.t("notificationSettings.private")
        checked: Settings.privateNotifications
        onToggled: Settings.set("privateNotifications", Settings.privateNotifications ? false : undefined)
    }

    SectionTitle {
        topPadding: Theme.px(8)
        text: I18n.t("notificationSettings.apps")
    }

    Repeater {
        model: Notifications.apps

        Expandable {
            id: app

            required property var modelData

            width: root.width
            exclusive: true

            header: ItemRow {
                width: app.width
                image: app.modelData.icon || "application-x-executable"
                title: app.modelData.name
                interactive: false

                trailing: TextButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t(`notificationSettings.mode.${app.modelData.mode}`)
                    onClicked: app.expanded = !app.expanded
                }
            }

            Label {
                width: app.contentWidth
                leftPadding: Theme.px(6)
                rightPadding: Theme.px(6)
                topPadding: Theme.px(2)
                bottomPadding: Theme.px(4)
                text: I18n.t("notificationSettings.modeNote")
                color: Theme.muted
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.WordWrap
            }

            Repeater {
                model: app.expanded ? root.modes : []

                ListRow {
                    required property var modelData
                    width: app.contentWidth
                    text: modelData.label
                    selected: modelData.value === app.modelData.mode
                    onClicked: {
                        // Set first: collapsing removes this row, and its handler with it.
                        Notifications.setMode(app.modelData.app, modelData.value);
                        app.expanded = false;
                    }
                }
            }
        }
    }

    EmptyState {
        visible: Notifications.apps.length === 0
        width: root.width
        text: I18n.t("notificationSettings.none")
    }
}
