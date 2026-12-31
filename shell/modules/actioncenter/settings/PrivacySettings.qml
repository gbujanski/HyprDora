import QtQuick
import qs.config
import qs.components
import qs.services

// What collects something about the user or lets a program at it: the location, on or off for the whole system,
// with what uses it; the applications' permissions, a page of their own in place of the rest; whether a shared
// screen shows notifications, as in their settings too; the list of recent files; what is kept of the clipboard, and whether it goes to the
// paired phones, asked only once there is one.
Column {
    id: root

    readonly property bool main: Panels.settingsPage !== "appPermissions"
    // Applications that asked for the location through the portal and were answered.
    readonly property var locationApps: AppPermissions.apps.filter(a => a.location !== "")
    // The names of what may use the location, as each one's own setting has it.
    readonly property var locationUsers: [...(Settings.automaticTimezone ? [I18n.t("dateTime.automatic")] : []), ...locationApps.filter(a => a.location === "yes").map(a => a.name)]

    component Note: Label {
        width: parent.width
        leftPadding: Theme.px(6)
        rightPadding: Theme.px(6)
        bottomPadding: Theme.px(6)
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    Loader {
        width: root.width
        active: !root.main
        visible: active
        sourceComponent: AppPermissionsSettings {}
    }

    Column {
        width: root.width
        visible: root.main
        spacing: Theme.px(2)

        ErrorBanner {
            width: root.width
            text: Settings.saveFailed ? I18n.t("privacySettings.saveFailed") : ""
        }

        SwitchRow {
            width: root.width
            icon: Icons.location
            iconColor: Theme.muted
            title: I18n.t("privacySettings.location")
            checked: Location.enabled
            onToggled: Location.setEnabled(!Location.enabled)
        }

        Note {
            text: I18n.t("privacySettings.locationNote")
        }

        // Each keeps its own setting while the location is off, and can be changed then too.
        Expandable {
            id: users

            width: root.width

            header: ItemRow {
                width: users.width
                title: I18n.t("privacySettings.locationUsers")
                subtitle: root.locationUsers.join(", ") || I18n.t("privacySettings.locationUsers.none")
                onClicked: users.expanded = !users.expanded

                trailing: Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    rightPadding: Theme.px(4)
                    text: users.expanded ? Icons.chevronUp : Icons.chevronDown
                    color: Theme.muted
                }
            }

            SwitchRow {
                width: users.contentWidth
                icon: Icons.clock
                iconColor: Theme.muted
                title: I18n.t("dateTime.automatic")
                paused: !Location.enabled
                checked: Settings.automaticTimezone
                onToggled: Location.setAutomaticTimezone(!Settings.automaticTimezone)
            }

            Repeater {
                model: root.locationApps

                SwitchRow {
                    required property var modelData

                    width: users.contentWidth
                    image: modelData.icon
                    title: modelData.name
                    paused: !Location.enabled
                    checked: modelData.location === "yes"
                    onToggled: AppPermissions.setPortal(modelData.id, "location", checked ? "no" : "yes")
                }
            }

            Note {
                text: I18n.t("privacySettings.locationUsersNote")
            }
        }

        ItemRow {
            width: root.width
            icon: Icons.permissions
            iconColor: Theme.muted
            title: I18n.t("settings.appPermissions")
            onClicked: Panels.showSettings("privacy", "appPermissions")

            trailing: Icon {
                anchors.verticalCenter: parent.verticalCenter
                rightPadding: Theme.px(4)
                text: Icons.chevronRight
                color: Theme.muted
            }
        }

        SwitchRow {
            width: root.width
            icon: Icons.screenShare
            iconColor: Theme.muted
            title: I18n.t("settings.notifications")
            subtitle: I18n.t("notificationSettings.private")
            checked: Settings.privateNotifications
            onToggled: Settings.set("privateNotifications", Settings.privateNotifications ? false : undefined)
        }

        SwitchRow {
            width: root.width
            icon: Icons.folder
            iconColor: Theme.muted
            title: I18n.t("privacySettings.recentFiles")
            checked: Settings.recentFiles
            onToggled: Settings.set("recentFiles", Settings.recentFiles ? false : undefined)
        }

        Note {
            text: I18n.t("privacySettings.recentFilesNote")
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

        ErrorBanner {
            width: root.width
            text: AppPermissions.error
        }
    }

    Component.onCompleted: {
        AppPermissions.viewers++;
        // Tried again when the page opens, as what stopped it may be gone.
        if (Phone.failed)
            Phone.apply();
    }
    Component.onDestruction: AppPermissions.viewers--
}
