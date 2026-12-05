import QtQuick
import qs.config
import qs.components
import qs.services

// Tasks from Nextcloud, the calendar's tasks tab: a field to add one quickly, or + for the whole form
// with dates, notes and the task it belongs under; then the tasks not yet done, those due first, each
// subtask under its task. A click on a task unfolds its notes and Edit; its circle ticks it off. Without a
// Nextcloud account it points to the settings; with no task list, it offers to make one.
Item {
    id: root

    // The height the tab may take; a long list scrolls within it.
    property real maxHeight: Theme.px(400)
    // The form: closed, a new task, or a task being changed.
    property bool formOpen: false
    property var formTask: null
    property string formSummary: ""

    /**
     * Opens the form, for a new task or one to change.
     * @param {var} task  the task, or null for a new one
     */
    function openForm(task) {
        formTask = task;
        formSummary = task ? "" : field.text.trim();
        field.clear();
        formOpen = true;
    }

    implicitHeight: column.implicitHeight

    Component.onCompleted: {
        if (Tasks.requestedEdit) {
            openForm(Tasks.requestedEdit);
            Tasks.requestedEdit = null;
        }
        Tasks.refresh();
        if (Tasks.writableLists.length > 0)
            Qt.callLater(() => field.focusInput());
    }

    Column {
        id: column

        width: parent.width
        spacing: Theme.px(8)

        ErrorBanner {
            width: parent.width
            text: Tasks.error
        }

        // No Nextcloud account: tasks come from one.
        Column {
            width: parent.width
            visible: Tasks.accounts.length === 0
            spacing: Theme.px(8)

            EmptyState {
                width: parent.width
                text: I18n.t("tasks.noAccount")
            }

            TextButton {
                anchors.horizontalCenter: parent.horizontalCenter
                text: I18n.t("tasks.addAccount")
                onClicked: Panels.openSettings("accounts")
            }
        }

        // An account, but no task list on it yet.
        Column {
            width: parent.width
            visible: Tasks.accounts.length > 0 && Tasks.loaded && Tasks.lists.length === 0
            spacing: Theme.px(8)

            EmptyState {
                width: parent.width
                text: I18n.t("tasks.noLists")
            }

            TextButton {
                anchors.horizontalCenter: parent.horizontalCenter
                text: I18n.t("tasks.createList")
                active: Tasks.busy === ""
                onClicked: Tasks.createList()
            }
        }

        // Made for each opening, so it starts from the task given. Hidden when closed, as a loader keeps the
        // height of what it showed last.
        Loader {
            width: parent.width
            active: root.formOpen
            visible: active

            sourceComponent: TaskForm {
                task: root.formTask
                initialSummary: root.formSummary
                onDone: root.formOpen = false
            }
        }

        Row {
            width: parent.width
            visible: Tasks.writableLists.length > 0 && !root.formOpen
            spacing: Theme.px(6)

            TextField {
                id: field
                width: parent.width - addButton.width - parent.spacing
                placeholder: I18n.t("tasks.new")
                onAccepted: {
                    Tasks.add({
                        summary: text.trim(),
                        description: "",
                        start: "",
                        due: "",
                        parent: ""
                    }, Tasks.preferredList());
                    clear();
                }
            }

            IconButton {
                id: addButton
                anchors.verticalCenter: parent.verticalCenter
                icon: Icons.plus
                tooltip: I18n.t("tasks.addWithDetails")
                onClicked: root.openForm(null)
            }
        }

        Item {
            width: parent.width
            height: Theme.px(20)
            visible: Tasks.loading && Tasks.tasks.length === 0 && !root.formOpen

            Spinner {
                anchors.centerIn: parent
                running: parent.visible
            }
        }

        EmptyState {
            width: parent.width
            visible: Tasks.writableLists.length > 0 && Tasks.loaded && Tasks.shown.length === 0 && !root.formOpen
            text: I18n.t("tasks.allDone")
        }

        ScrollArea {
            id: list
            width: parent.width
            height: Math.min(listColumn.implicitHeight, Math.max(Theme.px(80), root.maxHeight - Theme.px(60)))
            visible: Tasks.shown.length > 0 && !root.formOpen
            contentHeight: listColumn.implicitHeight

            Column {
                id: listColumn
                width: list.usableWidth
                spacing: Theme.px(2)

                Repeater {
                    model: Tasks.rows

                    TaskRow {
                        required property var modelData
                        x: depth * indent
                        width: listColumn.width - x
                        task: modelData.task
                        depth: modelData.depth
                        onEditRequested: task => root.openForm(task)
                    }
                }
            }
        }
    }
}
