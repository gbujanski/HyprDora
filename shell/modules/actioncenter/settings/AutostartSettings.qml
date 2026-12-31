import QtQuick
import qs.config
import qs.components
import qs.services

// Applications started at login. A system entry has a switch, as it cannot be removed, only switched off for
// this user; the user's own, added here or by an application's "start at login", has a bin. An application
// with a workspace of its own says which, and a click on it opens Application workspaces. Below, the way to
// App permissions, where running in the background is set.
Column {
    id: root

    spacing: Theme.px(4)

    Component.onCompleted: Autostart.viewers++
    Component.onDestruction: Autostart.viewers--

    Label {
        width: root.width
        bottomPadding: Theme.px(4)
        text: I18n.t("autostart.note")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    Repeater {
        model: Autostart.entries

        ItemRow {
            id: entry

            required property var modelData

            width: root.width
            image: modelData.icon || "application-x-executable"
            title: modelData.name
            readonly property int workspace: Settings.appWorkspaces[modelData.file.replace(/\.desktop$/, "")] ?? 0

            subtitle: [entry.workspace > 0 ? I18n.t("appWorkspaces.workspace", {
                    number: entry.workspace
                }) : "", modelData.system ? I18n.t("autostart.system") : "", modelData.enabled || modelData.system ? "" : I18n.t("autostart.off"), modelData.comment].filter(Boolean).join(" · ")
            onClicked: Panels.settingsCategory = "appWorkspaces"

            trailing: [
                Switch {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: entry.modelData.system
                    checked: entry.modelData.enabled
                    onToggled: Autostart.setEnabled(entry.modelData, !entry.modelData.enabled)
                },
                DeleteButton {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !entry.modelData.system
                    label: I18n.t("autostart.remove")
                    onConfirmed: Autostart.remove(entry.modelData)
                }
            ]
        }
    }

    EmptyState {
        visible: Autostart.loaded && Autostart.entries.length === 0
        width: root.width
        text: I18n.t("autostart.none")
    }

    ErrorBanner {
        width: root.width
        text: Autostart.error
    }

    AppPicker {
        width: root.width
        label: I18n.t("autostart.add")
        excluded: Autostart.entries.map(e => e.file.replace(/\.desktop$/, ""))
        onPicked: id => Autostart.add(id)
    }

    // Running in the background is set under App permissions, with the rest of what an application may do.
    ItemRow {
        width: root.width
        icon: Icons.permissions
        title: I18n.t("settings.appPermissions")
        subtitle: I18n.t("autostart.background")
        onClicked: Panels.showSettings("privacy", "appPermissions")

        trailing: Icon {
            anchors.verticalCenter: parent.verticalCenter
            text: Icons.chevronRight
            color: Theme.muted
        }
    }
}
