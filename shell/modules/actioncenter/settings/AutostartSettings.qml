import QtQuick
import qs.config
import qs.components
import qs.services

// Applications started at login. A system entry has a switch, as it cannot be removed, only switched off for
// this user; the user's own, added here or by an application's "start at login", has a bin. An application
// with a workspace of its own says which, and a click on it opens Application workspaces. Below, whether each
// Flatpak application may run in the background, with no window: allowed, forbidden, or asked each time.
Column {
    id: root

    // The settings menu, which shows a row's choices.
    property Item menu: null
    readonly property var permissions: [
        {
            value: "yes",
            label: I18n.t("background.allow")
        },
        {
            value: "ask",
            label: I18n.t("background.ask")
        },
        {
            value: "no",
            label: I18n.t("background.forbid")
        }
    ]

    spacing: 4

    Component.onCompleted: {
        Autostart.viewers++;
        BackgroundPermissions.viewers++;
    }
    Component.onDestruction: {
        Autostart.viewers--;
        BackgroundPermissions.viewers--;
    }

    Label {
        width: root.width
        bottomPadding: 4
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

    SectionTitle {
        topPadding: 10
        visible: BackgroundPermissions.apps.length > 0
        text: I18n.t("background.title")
    }

    Label {
        width: root.width
        visible: BackgroundPermissions.apps.length > 0
        bottomPadding: 4
        text: I18n.t("background.note")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    Repeater {
        model: BackgroundPermissions.apps

        ItemRow {
            id: app

            required property var modelData

            width: root.width
            image: modelData.icon
            title: modelData.name
            interactive: false

            trailing: TextButton {
                id: choice
                anchors.verticalCenter: parent.verticalCenter
                text: root.permissions.find(o => o.value === app.modelData.permission)?.label ?? I18n.t("background.undecided")
                onClicked: root.menu?.openSubmenu(choice, root.permissions, app.modelData.permission, value => BackgroundPermissions.set(app.modelData.id, value))
                // Every change in the permission store gives a new list, so the open choices would tick the old one.
                Component.onDestruction: {
                    if (root.menu?.submenu?.owner === choice)
                        root.menu.submenu = null;
                }
            }
        }
    }

    ErrorBanner {
        width: root.width
        text: BackgroundPermissions.error
    }
}
