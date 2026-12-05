import QtQuick
import qs.config
import qs.components
import qs.services

// One task: its circle ticks it off with its subtasks, its title and dates; a subtask sits indented under
// its task, with its details, by depth times the indent. A click unfolds its details under it: the notes, the dates in full, the list, and Edit.
Expandable {
    id: root

    required property var task
    property int depth: 0
    readonly property int indent: Theme.px(18)
    // Whether the list name shows, with more than one list.
    property bool showList: Tasks.lists.length > 1

    signal editRequested(var task)

    /**
     * Describes a start or due time: today, tomorrow or the date, with the time when it has one.
     * @param {string} value  YYYY-MM-DD or YYYY-MM-DDTHH:MM
     * @returns {string}
     */
    function moment(value) {
        if (value === "")
            return "";
        const day = new Date(`${value.slice(0, 10)}T00:00`);
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        const days = Math.round((day - today) / 86400000);
        const date = days === 0 ? I18n.t("tasks.today") : days === 1 ? I18n.t("tasks.tomorrow") : day.toLocaleDateString(I18n.locale, "d MMM");
        return value.length > 10 ? `${date}, ${I18n.clock(value.slice(11, 16))}` : date;
    }

    readonly property bool overdue: {
        if (task.due === "")
            return false;
        const now = new Date();
        return task.due.length > 10 ? new Date(task.due) < now : task.due < CalendarEvents.key(now);
    }
    readonly property string dates: [task.start !== "" ? I18n.t("tasks.from", {
            time: moment(task.start)
        }) : "", task.due !== "" ? I18n.t("tasks.until", {
            time: moment(task.due)
        }) : ""].filter(Boolean).join(" · ")

    header: Rectangle {
        width: root.width
        height: Math.max(Theme.px(36), texts.implicitHeight + Theme.px(10))
        radius: Theme.radius
        color: root.expanded || rowArea.containsMouse ? Theme.surface : "transparent"

        MouseArea {
            id: rowArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
        }

        // The circle ticks the task off, in its list's color.
        Rectangle {
            id: tick
            anchors {
                left: parent.left
                leftMargin: Theme.px(6)
                verticalCenter: parent.verticalCenter
            }
            width: Theme.px(18)
            height: Theme.px(18)
            radius: Theme.px(9)
            color: tickArea.containsMouse ? Theme.accentSoft : "transparent"
            border.width: 1.5
            border.color: root.task.color || Theme.accent

            Icon {
                anchors.centerIn: parent
                visible: tickArea.containsMouse
                text: Icons.check
                color: Theme.accent
                font.pixelSize: Theme.px(13)
            }

            MouseArea {
                id: tickArea
                anchors.fill: parent
                anchors.margins: -Theme.px(4)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Tasks.complete(root.task)
            }
        }

        Column {
            id: texts
            anchors {
                left: tick.right
                right: parent.right
                leftMargin: Theme.px(10)
                rightMargin: Theme.px(6)
                verticalCenter: parent.verticalCenter
            }
            spacing: 1

            Label {
                width: parent.width
                text: root.task.summary
                wrapMode: Text.WordWrap
            }

            Label {
                width: parent.width
                visible: text !== ""
                text: [root.dates, root.showList ? root.task.listName : ""].filter(Boolean).join(" · ")
                color: root.overdue ? Theme.warning : Theme.muted
                font.pixelSize: Theme.fontSizeSmall
                elide: Text.ElideRight
            }
        }
    }

    // The notes, then the list and Edit.
    Column {
        width: root.contentWidth
        spacing: Theme.px(6)

        Label {
            width: parent.width
            leftPadding: Theme.px(6)
            rightPadding: Theme.px(6)
            text: root.task.description !== "" ? root.task.description : I18n.t("tasks.noNotes")
            color: root.task.description !== "" ? Theme.foreground : Theme.dim
            font.pixelSize: Theme.fontSizeSmall
            wrapMode: Text.WordWrap
        }

        Item {
            width: parent.width
            height: editButton.height

            Label {
                anchors {
                    left: parent.left
                    leftMargin: Theme.px(6)
                    verticalCenter: parent.verticalCenter
                }
                text: root.task.listName
                color: Theme.muted
                font.pixelSize: Theme.fontSizeSmall
            }

            TextButton {
                id: editButton
                anchors.right: parent.right
                text: I18n.t("tasks.edit")
                onClicked: root.editRequested(root.task)
            }
        }
    }
}
