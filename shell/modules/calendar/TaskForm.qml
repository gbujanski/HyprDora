import QtQuick
import qs.config
import qs.components
import qs.services

// A task to add or change: its title, a start and a due day, each optional, with a time for both or none,
// its notes, its list for a new one, and the task it belongs under. A start and a due day share whether they
// have a time, as iCalendar needs the two of one kind.
Column {
    id: root

    // The task being changed, or null for a new one.
    property var task: null
    // A new task's title, as typed in the field before the form opened.
    property string initialSummary: ""
    property string list: task?.list ?? Tasks.preferredList()

    property bool hasStart: false
    property bool hasDue: false
    property bool withTime: false
    property date startDay: new Date()
    property date dueDay: new Date()
    property int startMinutes: 9 * 60
    property int dueMinutes: 17 * 60
    property string parentUid: ""

    // The tasks of the list a task may belong under: not itself nor one of its own subtasks.
    readonly property var parents: {
        const own = task ? new Set(Tasks.withSubtasks(task).map(t => t.uid)) : new Set();
        return Tasks.shown.filter(t => t.list === list && !own.has(t.uid));
    }

    signal done

    /**
     * A day, with the time when the form has times, as the helper takes it.
     * @param {date} day  the day
     * @param {int} minutes  the time, in minutes after midnight
     * @returns {string}
     */
    function stamp(day, minutes) {
        const date = CalendarEvents.key(day);
        return withTime ? `${date}T${String(Math.floor(minutes / 60)).padStart(2, "0")}:${String(minutes % 60).padStart(2, "0")}` : date;
    }

    /**
     * Reads a start or due time into a day and minutes.
     * @param {string} value  YYYY-MM-DD or YYYY-MM-DDTHH:MM
     * @returns {object} { day, minutes }
     */
    function parse(value) {
        return {
            day: new Date(`${value.slice(0, 10)}T00:00`),
            minutes: value.length > 10 ? Number(value.slice(11, 13)) * 60 + Number(value.slice(14, 16)) : -1
        };
    }

    function save() {
        const values = {
            summary: title.text.trim(),
            description: notes.text.trim(),
            start: hasStart ? stamp(startDay, startMinutes) : "",
            due: hasDue ? stamp(dueDay, dueMinutes) : "",
            parent: parentUid
        };
        if (values.summary === "")
            return;
        if (task)
            Tasks.edit(task, values);
        else
            Tasks.add(values, list);
        done();
    }

    Component.onCompleted: {
        title.text = task?.summary ?? initialSummary;
        notes.text = task?.description ?? "";
        parentUid = task?.parent ?? "";
        if (task?.start) {
            const start = parse(task.start);
            hasStart = true;
            startDay = start.day;
            if (start.minutes >= 0)
                startMinutes = start.minutes;
        }
        if (task?.due) {
            const due = parse(task.due);
            hasDue = true;
            dueDay = due.day;
            if (due.minutes >= 0)
                dueMinutes = due.minutes;
        }
        withTime = (task?.start ?? "").length > 10 || (task?.due ?? "").length > 10;
        title.focusInput();
    }

    // A row with a label and a switch, as in the event form.
    component SwitchLine: Item {
        id: line

        property string text: ""
        property bool checked: false

        signal toggled

        width: root.width
        height: Theme.px(30)

        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: line.text
            color: Theme.muted
        }

        Switch {
            anchors {
                right: parent.right
                verticalCenter: parent.verticalCenter
            }
            checked: line.checked
            onToggled: line.toggled()
        }
    }

    spacing: Theme.px(6)

    TextField {
        id: title
        width: root.width
        placeholder: I18n.t("tasks.title")
        onAccepted: root.save()
        onCancelled: root.done()
    }

    SwitchLine {
        text: I18n.t("tasks.start")
        checked: root.hasStart
        onToggled: root.hasStart = !root.hasStart
    }

    Row {
        anchors.right: parent.right
        visible: root.hasStart
        spacing: Theme.px(8)

        DateField {
            date: root.startDay
            onEdited: value => root.startDay = value
        }

        TimeField {
            visible: root.withTime
            minutes: root.startMinutes
            onEdited: value => root.startMinutes = value
        }
    }

    SwitchLine {
        text: I18n.t("tasks.due")
        checked: root.hasDue
        onToggled: root.hasDue = !root.hasDue
    }

    Row {
        anchors.right: parent.right
        visible: root.hasDue
        spacing: Theme.px(8)

        DateField {
            date: root.dueDay
            onEdited: value => root.dueDay = value
        }

        TimeField {
            visible: root.withTime
            minutes: root.dueMinutes
            onEdited: value => root.dueMinutes = value
        }
    }

    SwitchLine {
        visible: root.hasStart || root.hasDue
        text: I18n.t("tasks.withTime")
        checked: root.withTime
        onToggled: root.withTime = !root.withTime
    }

    Rectangle {
        width: root.width
        height: Math.max(Theme.px(60), notes.implicitHeight + Theme.px(16))
        radius: Theme.radius
        color: Theme.surface
        border.width: 1
        border.color: notes.activeFocus ? Theme.accent : Theme.surfaceHover

        TextEdit {
            id: notes
            anchors {
                fill: parent
                margins: Theme.px(8)
            }
            wrapMode: TextEdit.Wrap
            color: Theme.foreground
            selectionColor: Theme.accent
            selectedTextColor: Theme.accentText
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
        }

        Label {
            anchors {
                left: parent.left
                top: parent.top
                margins: Theme.px(8)
            }
            visible: notes.text === "" && !notes.activeFocus
            text: I18n.t("tasks.notes")
            color: Theme.muted
        }
    }

    Dropdown {
        width: root.width
        visible: !root.task && Tasks.writableLists.length > 1
        title: I18n.t("tasks.list")
        options: Tasks.writableLists.map(l => ({
                    value: l.href,
                    label: l.name
                }))
        currentValue: root.list
        onSelected: value => {
            root.list = value;
            root.parentUid = "";
        }
    }

    Dropdown {
        width: root.width
        visible: root.parents.length > 0
        title: I18n.t("tasks.parent")
        options: [
            {
                value: "",
                label: I18n.t("common.none")
            },
            ...root.parents.map(t => ({
                        value: t.uid,
                        label: t.summary
                    }))]
        currentValue: root.parentUid
        onSelected: value => root.parentUid = value
    }

    Row {
        anchors.right: parent.right
        spacing: Theme.px(6)
        topPadding: Theme.px(4)

        TextButton {
            text: I18n.t("common.cancel")
            onClicked: root.done()
        }

        TextButton {
            primary: true
            text: root.task ? I18n.t("tasks.save") : I18n.t("tasks.add")
            active: title.text.trim() !== ""
            onClicked: root.save()
        }
    }
}
