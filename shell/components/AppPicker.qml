import QtQuick
import Quickshell
import qs.config

// "Add application": a button that unfolds the installed applications, by name, with a search field. Enter
// or a click picks one; Escape or Cancel folds it again. Without a label it has no button, and unfold() opens it.
Column {
    id: root

    property string label: ""
    // Desktop entry ids already chosen, left out of the list.
    property var excluded: []
    property bool open: false

    // Desktop entries load in the background, so the list is made again as they arrive.
    readonly property int entryCount: DesktopEntries.applications.values.length
    readonly property var matching: {
        void entryCount;
        const query = search.text.trim().toLowerCase();
        const left = new Set(excluded);
        return DesktopEntries.applications.values.filter(app => !app.noDisplay && !left.has(app.id) && (query === "" || app.name.toLowerCase().includes(query))).sort((a, b) => a.name.localeCompare(b.name));
    }

    signal picked(string id)

    function unfold() {
        open = true;
        search.clear();
        search.focusInput();
    }

    function pick(id) {
        open = false;
        picked(id);
    }

    spacing: Theme.px(4)

    TextButton {
        anchors.right: parent.right
        visible: !root.open && root.label !== ""
        text: root.label
        onClicked: root.unfold()
    }

    Column {
        width: root.width
        visible: root.open
        spacing: Theme.px(4)

        TextField {
            id: search
            width: parent.width
            placeholder: I18n.t("apps.search")
            onCancelled: root.open = false
            onAccepted: {
                if (root.matching.length > 0)
                    root.pick(root.matching[0].id);
            }
        }

        ScrollArea {
            id: apps
            width: parent.width
            height: Math.min(appList.implicitHeight, Theme.px(240))
            contentHeight: appList.implicitHeight

            Column {
                id: appList
                width: apps.usableWidth

                Repeater {
                    model: root.open ? root.matching : []

                    ItemRow {
                        required property var modelData

                        width: appList.width
                        image: modelData.icon || "application-x-executable"
                        title: modelData.name
                        onClicked: root.pick(modelData.id)
                    }
                }
            }
        }

        EmptyState {
            visible: root.matching.length === 0
            width: parent.width
            text: I18n.t("apps.none")
        }

        TextButton {
            anchors.right: parent.right
            text: I18n.t("common.cancel")
            onClicked: root.open = false
        }
    }
}
