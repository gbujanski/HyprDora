import QtQuick
import qs.config
import qs.components
import qs.services

// A page of the privacy settings: the installed Flatpak applications, where a click shows what one may do. First what it asks through the portal, which applies at once: the camera, the
// location, its notifications and running in the background. Then what its manifest grants for good, which
// can only be taken away or given back, from its next start: sound with the microphone, all devices and its
// folders.
Column {
    id: root

    readonly property var app: AppPermissions.apps.find(a => a.id === AppPermissions.selected) ?? null
    readonly property var details: AppPermissions.details
    // The camera and the location: allowed, asked on the next try, or forbidden.
    readonly property var portalOptions: [
        {
            value: "yes",
            label: I18n.t("appPermissions.allow")
        },
        {
            value: "",
            label: I18n.t("appPermissions.ask")
        },
        {
            value: "no",
            label: I18n.t("appPermissions.forbid")
        }
    ]
    readonly property var backgroundOptions: [
        {
            value: "yes",
            label: I18n.t("appPermissions.allow")
        },
        {
            value: "ask",
            label: I18n.t("appPermissions.ask")
        },
        {
            value: "no",
            label: I18n.t("appPermissions.forbid")
        }
    ]
    readonly property var notificationOptions: ["all", "history", "popup", "off"].map(mode => ({
                value: mode,
                label: I18n.t(`notificationSettings.mode.${mode}`)
            }))
    // Folders flatpak names by a keyword, by their names here.
    readonly property var folders: ["home", "host", "host-os", "host-etc", "xdg-desktop", "xdg-documents", "xdg-download", "xdg-music", "xdg-pictures", "xdg-videos", "xdg-run/pipewire-0"]

    /**
     * A folder by its name here: a keyword's name, with what follows it, such as "Downloads/Books".
     * @param {string} path  as flatpak names it
     */
    function folderName(path) {
        const known = folders.find(f => path === f || path.startsWith(`${f}/`));
        return known ? I18n.t(`appPermissions.folder.${known}`) + path.slice(known.length) : path;
    }

    spacing: Theme.px(2)

    // Unfolded choices belong to the application as it was: another one, or a change in the store, folds them.
    onAppChanged: {
        for (const choice of [cameraChoice, locationChoice, notificationsChoice, backgroundChoice])
            choice.expanded = false;
    }

    Component.onCompleted: AppPermissions.viewers++
    Component.onDestruction: {
        AppPermissions.viewers--;
        AppPermissions.selected = "";
    }

    Row {
        visible: !root.app
        width: root.width
        spacing: Theme.px(4)

        IconButton {
            anchors.verticalCenter: parent.verticalCenter
            icon: Icons.back
            tooltip: I18n.t("nav.back")
            onClicked: Panels.showSettings("privacy", "")
        }

        ItemRow {
            width: parent.width - x
            icon: Icons.permissions
            iconColor: Theme.muted
            title: I18n.t("settings.appPermissions")
            interactive: false
        }
    }

    // The list of applications.
    Label {
        width: root.width
        visible: !root.app
        bottomPadding: Theme.px(4)
        text: I18n.t("appPermissions.note")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    Repeater {
        model: root.app ? [] : AppPermissions.apps

        ItemRow {
            required property var modelData

            width: root.width
            image: modelData.icon
            title: modelData.name
            onClicked: AppPermissions.selected = modelData.id

            trailing: Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: Icons.chevronRight
                color: Theme.muted
            }
        }
    }

    EmptyState {
        visible: !root.app && AppPermissions.apps.length === 0
        width: root.width
        text: I18n.t("appPermissions.none")
    }

    // One application.
    Row {
        visible: root.app !== null
        width: root.width
        spacing: Theme.px(4)

        IconButton {
            anchors.verticalCenter: parent.verticalCenter
            icon: Icons.back
            tooltip: I18n.t("nav.back")
            onClicked: AppPermissions.selected = ""
        }

        ItemRow {
            width: parent.width - x
            image: root.app?.icon ?? ""
            title: root.app?.name ?? ""
            interactive: false
        }
    }

    Column {
        visible: root.app !== null
        width: root.width
        spacing: Theme.px(2)

        SectionTitle {
            topPadding: Theme.px(8)
            text: I18n.t("appPermissions.asked")
        }

        Dropdown {
            id: cameraChoice
            width: root.width
            title: I18n.t("appPermissions.camera")
            options: root.portalOptions
            currentValue: root.app?.camera === "ask" ? "" : root.app?.camera ?? ""
            valueText: root.portalOptions.find(o => o.value === currentValue)?.label ?? ""
            note: I18n.t("appPermissions.portalNote")
            onSelected: value => AppPermissions.setPortal(AppPermissions.selected, "camera", value)
        }

        Label {
            width: root.width
            visible: root.details?.devices?.on ?? false
            leftPadding: Theme.px(8)
            bottomPadding: Theme.px(4)
            text: I18n.t("appPermissions.cameraDirect")
            color: Theme.muted
            font.pixelSize: Theme.fontSizeSmall
            wrapMode: Text.WordWrap
        }

        Dropdown {
            id: locationChoice
            width: root.width
            title: I18n.t("appPermissions.location")
            options: root.portalOptions
            currentValue: root.app?.location ?? ""
            valueText: root.portalOptions.find(o => o.value === currentValue)?.label ?? ""
            note: I18n.t("appPermissions.portalNote")
            onSelected: value => AppPermissions.setPortal(AppPermissions.selected, "location", value)
        }

        LocationOffNote {
            width: root.width
        }

        Dropdown {
            id: notificationsChoice
            width: root.width
            title: I18n.t("appPermissions.notifications")
            options: root.notificationOptions
            currentValue: Notifications.modeOf(root.app?.id ?? "")
            valueText: I18n.t(`notificationSettings.mode.${currentValue}`)
            note: I18n.t("notificationSettings.modeNote")
            onSelected: value => {
                if (root.app)
                    Notifications.setMode(root.app.id, value);
            }
        }

        Dropdown {
            id: backgroundChoice
            width: root.width
            title: I18n.t("appPermissions.background")
            options: root.backgroundOptions
            currentValue: root.app?.background ?? ""
            valueText: root.backgroundOptions.find(o => o.value === currentValue)?.label ?? I18n.t("appPermissions.undecided")
            note: I18n.t("appPermissions.backgroundNote")
            onSelected: value => AppPermissions.setPortal(AppPermissions.selected, "background", value)
        }

        SectionTitle {
            topPadding: Theme.px(10)
            visible: root.details !== null && (root.details.sound !== null || root.details.devices !== null || root.details.files.length > 0)
            text: I18n.t("appPermissions.granted")
        }

        SwitchRow {
            width: root.width
            visible: (root.details?.sound ?? null) !== null
            title: I18n.t("appPermissions.sound")
            subtitle: I18n.t("appPermissions.soundNote")
            checked: root.details?.sound?.on ?? false
            onToggled: AppPermissions.setGrant("sound", "", !checked)
        }

        SwitchRow {
            width: root.width
            visible: (root.details?.devices ?? null) !== null
            title: I18n.t("appPermissions.devices")
            subtitle: I18n.t("appPermissions.devicesNote")
            checked: root.details?.devices?.on ?? false
            onToggled: AppPermissions.setGrant("devices", "", !checked)
        }

        Repeater {
            model: root.details?.files ?? []

            SwitchRow {
                required property var modelData

                width: root.width
                title: root.folderName(modelData.path)
                subtitle: modelData.readOnly ? I18n.t("appPermissions.readOnly") : ""
                checked: modelData.on
                onToggled: AppPermissions.setGrant("file", modelData.path, !modelData.on)
            }
        }

        Label {
            width: root.width
            visible: root.details !== null && (root.details.sound !== null || root.details.devices !== null || root.details.files.length > 0)
            topPadding: Theme.px(4)
            text: I18n.t("appPermissions.grantedNote")
            color: Theme.muted
            font.pixelSize: Theme.fontSizeSmall
            wrapMode: Text.WordWrap
        }
    }

    ErrorBanner {
        width: root.width
        text: AppPermissions.error
    }
}
