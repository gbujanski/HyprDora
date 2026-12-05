import QtQuick
import qs.config
import qs.services

// Month grid from the first day of the week, Monday or Sunday as Date and time has it, with ISO week numbers. Always six rows, so it keeps its height across months. A
// click selects a day. In the calendar, days with events have a dot and days with tasks due a ring; a date
// field's picker shows the grid without them.
Column {
    id: root

    property int year: 2000
    property int month: 0
    property date today: new Date()

    // Days of the week in the grid's order, as getDay numbers them, 0 for Sunday.
    readonly property var weekOrder: [0, 1, 2, 3, 4, 5, 6].map(i => (i + I18n.firstDayOfWeek) % 7)
    readonly property var dayNames: weekOrder.map(day => I18n.shortDayName(day))
    readonly property real cellWidth: width / 8
    readonly property int cellHeight: Theme.px(32)

    // 42 consecutive days from the first day of the week before the first of the month.
    readonly property var days: {
        const first = new Date(year, month, 1);
        const offset = (first.getDay() - I18n.firstDayOfWeek + 7) % 7;
        const result = [];
        for (let i = 0; i < 42; i++)
            result.push(new Date(year, month, 1 - offset + i));
        return result;
    }

    function isoWeek(day) {
        const t = new Date(Date.UTC(day.getFullYear(), day.getMonth(), day.getDate()));
        // The Thursday of the same week determines the ISO year and week number.
        t.setUTCDate(t.getUTCDate() + 3 - (t.getUTCDay() + 6) % 7);
        const yearStart = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
        return Math.ceil(((t - yearStart) / 86400000 + 1) / 7);
    }

    // The day whose events show under the grid.
    property var selectedDay: new Date()
    // Whether days show their events and tasks.
    property bool marks: true

    signal dayClicked(date day)

    /** Reads the events for the visible days. */
    function loadEvents() {
        const end = new Date(days[41]);
        end.setDate(end.getDate() + 1);
        CalendarEvents.load(days[0], end);
    }

    onDaysChanged: loadEvents()
    Component.onCompleted: loadEvents()

    function sameDay(a, b) {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }

    spacing: 0

    Row {
        Label {
            width: root.cellWidth
            height: Theme.px(24)
            horizontalAlignment: Text.AlignHCenter
            text: I18n.t("calendar.week")
            color: Theme.dim
            font.pixelSize: Theme.fontSizeTiny
        }

        Repeater {
            model: root.dayNames

            Label {
                required property string modelData
                required property int index
                width: root.cellWidth
                height: Theme.px(24)
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                color: root.weekOrder[index] % 6 === 0 ? Theme.dim : Theme.muted
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
            }
        }
    }

    Repeater {
        model: 6

        Row {
            id: week

            required property int index
            readonly property var weekDays: root.days.slice(index * 7, index * 7 + 7)

            Label {
                width: root.cellWidth
                height: root.cellHeight
                horizontalAlignment: Text.AlignHCenter
                // The week of the row's Monday, as a week from Sunday holds the Monday after it.
                text: String(root.isoWeek(week.weekDays[I18n.firstDayOfWeek === 0 ? 1 : 0]))
                color: Theme.dim
                font.pixelSize: Theme.fontSizeTiny
                font.features: {
                    "tnum": 1
                }
            }

            Repeater {
                model: week.weekDays

                Item {
                    id: cell

                    required property var modelData
                    required property int index
                    readonly property bool inMonth: modelData.getMonth() === root.month
                    readonly property bool isToday: root.sameDay(modelData, root.today)
                    readonly property bool isSelected: root.selectedDay !== null && root.sameDay(modelData, root.selectedDay)
                    readonly property var events: root.marks ? CalendarEvents.on(modelData) : []
                    readonly property bool hasTasks: root.marks && Tasks.shown.some(t => t.due.slice(0, 10) === CalendarEvents.key(modelData))

                    width: root.cellWidth
                    height: root.cellHeight

                    Rectangle {
                        anchors.centerIn: parent
                        width: Theme.px(28)
                        height: Theme.px(28)
                        radius: width / 2
                        visible: (dayArea.containsMouse || cell.isSelected) && !cell.isToday
                        color: Theme.surface
                        border.width: cell.isSelected ? 1 : 0
                        border.color: Theme.accent
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: Theme.px(28)
                        height: Theme.px(28)
                        radius: width / 2
                        color: cell.isToday ? Theme.accent : "transparent"
                    }

                    Label {
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter
                        text: String(cell.modelData.getDate())
                        font.features: {
                            "tnum": 1
                        }
                        font.weight: cell.isToday ? Font.DemiBold : Font.Normal
                        color: cell.isToday ? Theme.accentText : !cell.inMonth ? Theme.dim : cell.modelData.getDay() % 6 === 0 ? Theme.muted : Theme.foreground
                    }

                    // Under the number: a dot for events, a ring for tasks due, as a task's own circle.
                    Row {
                        anchors {
                            horizontalCenter: parent.horizontalCenter
                            bottom: parent.bottom
                            bottomMargin: Theme.px(3)
                        }
                        spacing: Theme.px(3)

                        Rectangle {
                            visible: cell.events.length > 0
                            width: Theme.px(4)
                            height: Theme.px(4)
                            radius: height / 2
                            color: cell.isToday ? Theme.accentText : Theme.accent
                        }

                        Rectangle {
                            visible: cell.hasTasks
                            width: Theme.px(5)
                            height: Theme.px(5)
                            radius: height / 2
                            color: "transparent"
                            border.width: 1
                            border.color: cell.isToday ? Theme.accentText : Theme.accent
                        }
                    }

                    MouseArea {
                        id: dayArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: CalendarEvents.enabled
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.selectedDay = cell.modelData;
                            root.dayClicked(cell.modelData);
                        }
                    }
                }
            }
        }
    }
}
