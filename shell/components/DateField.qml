import QtQuick
import qs.config
import qs.services

// A date to type or pick, such as 29.11.2026. A click on it opens a month in a window of its own, where a
// click on a day takes it. Typing closes the window: only digits go in, the dots stay, and a day that does
// not exist, such as 31.02, marks the field and is not taken. The arrows move it a day.
StepperInput {
    id: root

    property date date: new Date()

    // Emitted with a new date; the owner decides whether to take it.
    signal edited(date date)

    /**
     * Moves the date by days.
     * @param {int} days  how many, negative for earlier
     */
    function shift(days) {
        const next = new Date(date);
        next.setDate(next.getDate() + days);
        edited(next);
    }

    /**
     * Reads a typed date.
     * @param {string} value  what was typed
     * @returns {var} the date, or null when it is not one
     */
    function parse(value) {
        const m = /^(\d{2})\.(\d{2})\.(\d{4})$/.exec(value);
        if (!m)
            return null;
        const day = Number(m[1]);
        const month = Number(m[2]);
        const year = Number(m[3]);
        const result = new Date(year, month - 1, day);
        return result.getMonth() === month - 1 && result.getDate() === day ? result : null;
    }

    function format(value) {
        return value.toLocaleDateString(I18n.locale, "dd.MM.yyyy");
    }

    // Typing breaks a binding, so the text follows the date here.
    onDateChanged: {
        invalid = false;
        text = format(date);
    }
    Component.onCompleted: text = format(date)

    implicitWidth: Theme.px(112)
    inputMask: "99.99.9999;_"
    catchEscape: picker.open
    onStep: delta => shift(delta)
    onTapped: picker.open = true
    onTyped: picker.open = false
    onEscaped: picker.open = false
    // Takes what was typed, or marks the field when it is not a date.
    onFinished: {
        const value = parse(text);
        invalid = value === null;
        if (value && value.getTime() !== date.getTime())
            edited(value);
        else if (value)
            text = format(date);
    }

    Picker {
        id: picker
        anchorItem: root

        content: Component {
            Column {
                id: month

                property int year: root.date.getFullYear()
                property int monthIndex: root.date.getMonth()

                function shiftMonth(delta) {
                    const d = new Date(year, monthIndex + delta, 1);
                    year = d.getFullYear();
                    monthIndex = d.getMonth();
                }

                width: Theme.px(280)
                spacing: Theme.px(6)

                Item {
                    width: parent.width
                    height: Theme.px(30)

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: Theme.px(4)
                        text: `${I18n.monthName(month.monthIndex)} ${month.year}`
                        font.weight: Font.Medium
                    }

                    Row {
                        anchors {
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                        }
                        spacing: Theme.px(2)

                        IconButton {
                            icon: Icons.chevronLeft
                            iconColor: Theme.muted
                            onClicked: month.shiftMonth(-1)
                        }

                        IconButton {
                            icon: Icons.chevronRight
                            iconColor: Theme.muted
                            onClicked: month.shiftMonth(1)
                        }
                    }
                }

                MonthGrid {
                    width: parent.width
                    year: month.year
                    month: month.monthIndex
                    marks: false
                    selectedDay: root.date
                    onDayClicked: day => {
                        root.edited(day);
                        picker.open = false;
                    }
                }
            }
        }
    }
}
