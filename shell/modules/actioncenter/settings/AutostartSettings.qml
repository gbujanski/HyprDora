import QtQuick
import qs.config
import qs.components
import qs.services

// Applications started at login. A system entry has a switch, as it cannot be removed, only switched off for
// this user; the user's own, added here or by an application's "start at login", has a bin. Add application
// unfolds the installed applications, with a search. Below, whether each Flatpak application may run in the
// background, with no window.
Column {
    id: root

    property bool adding: false
    readonly property var matching: {
        const query = search.text.trim().toLowerCase();
        return Autostart.addable.filter(app => query === "" || app.name.toLowerCase().includes(query));
    }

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
            subtitle: [modelData.system ? I18n.t("autostart.system") : "", modelData.enabled || modelData.system ? "" : I18n.t("autostart.off"), modelData.comment].filter(Boolean).join(" · ")
            interactive: false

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

    TextButton {
        anchors.right: parent.right
        visible: !root.adding
        text: I18n.t("autostart.add")
        onClicked: {
            root.adding = true;
            search.clear();
            search.focusInput();
        }
    }

    Column {
        width: root.width
        visible: root.adding
        spacing: 4

        TextField {
            id: search
            width: parent.width
            placeholder: I18n.t("autostart.search")
            onCancelled: root.adding = false
            onAccepted: {
                if (root.matching.length > 0) {
                    Autostart.add(root.matching[0].id);
                    root.adding = false;
                }
            }
        }

        ScrollArea {
            id: apps
            width: parent.width
            height: Math.min(appList.implicitHeight, 240)
            contentHeight: appList.implicitHeight

            Column {
                id: appList
                width: apps.usableWidth

                Repeater {
                    model: root.adding ? root.matching : []

                    ItemRow {
                        required property var modelData

                        width: appList.width
                        image: modelData.icon || "application-x-executable"
                        title: modelData.name
                        onClicked: {
                            Autostart.add(modelData.id);
                            root.adding = false;
                        }
                    }
                }
            }
        }

        EmptyState {
            visible: root.matching.length === 0
            width: parent.width
            text: I18n.t("autostart.noApps")
        }

        TextButton {
            anchors.right: parent.right
            text: I18n.t("common.cancel")
            onClicked: root.adding = false
        }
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
            subtitle: modelData.permission === "yes" || modelData.permission === "no" ? "" : I18n.t("background.asks")
            interactive: false

            trailing: Switch {
                anchors.verticalCenter: parent.verticalCenter
                checked: app.modelData.permission !== "no"
                onToggled: BackgroundPermissions.set(app.modelData.id, app.modelData.permission === "no")
            }
        }
    }

    ErrorBanner {
        width: root.width
        text: BackgroundPermissions.error
    }
}
