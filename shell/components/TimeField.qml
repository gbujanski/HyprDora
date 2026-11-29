import QtQuick
import qs.config

// A time to type or pick, such as 14:30. A click on it opens, in a window of its own, the hours and the
// minutes as two wheels, as on a digital clock: the frame across them holds the time, turned by the wheel,
// the arrows above and below or a click on a nearer value, and taken with Choose; a click outside leaves
// the time as it was. Typing closes the window: only digits go in, the colon stays, and a time past 23:59
// marks the field and is not taken. The field's own arrows move it a minute. Times wrap around midnight.
StepperInput {
    id: root

    // Minutes after midnight.
    property int minutes: 0
    // The time turned on the wheels, taken with Choose.
    property int pending: 0

    // Emitted with a new value; the owner decides whether to take it.
    signal edited(int minutes)

    /**
     * Moves the time by minutes, around midnight.
     * @param {int} delta  how many, negative for earlier
     */
    function shift(delta) {
        edited(((minutes + delta) % 1440 + 1440) % 1440);
    }

    /**
     * Reads a typed time.
     * @param {string} value  what was typed
     * @returns {int} minutes after midnight, or -1 when it is not a time
     */
    function parse(value) {
        const m = /^(\d{2}):(\d{2})$/.exec(value);
        if (!m)
            return -1;
        const hours = Number(m[1]);
        const mins = Number(m[2]);
        return hours < 24 && mins < 60 ? hours * 60 + mins : -1;
    }

    function format(value) {
        return `${String(Math.floor(value / 60)).padStart(2, "0")}:${String(value % 60).padStart(2, "0")}`;
    }

    // Typing breaks a binding, so the text follows the time here.
    onMinutesChanged: {
        invalid = false;
        text = format(minutes);
    }
    Component.onCompleted: text = format(minutes)

    implicitWidth: 74
    inputMask: "99:99;_"
    catchEscape: picker.open
    onStep: delta => shift(delta)
    onTapped: {
        pending = minutes;
        picker.open = true;
    }
    onTyped: picker.open = false
    onEscaped: picker.open = false
    // Takes what was typed, or marks the field when it is not a time.
    onFinished: {
        const value = parse(text);
        invalid = value < 0;
        if (value >= 0 && value !== minutes)
            edited(value);
        else if (value >= 0)
            text = format(minutes);
    }

    // A column of numbers, the chosen one in the middle with two on each side.
    component Wheel: Column {
        id: wheel

        property int count: 60
        property int value: 0
        // Scrolling builds up until a notch, so a touchpad turns it no faster than a mouse wheel.
        property real scrolled: 0

        signal moved(int value)

        function turn(delta) {
            moved(((value + delta) % count + count) % count);
        }

        width: 44

        StepButton {
            width: wheel.width
            height: 20
            icon: Icons.chevronUp
            onStep: wheel.turn(-1)
        }

        Item {
            width: wheel.width
            height: slots.height

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: event => {
                    wheel.scrolled += event.angleDelta.y;
                    while (Math.abs(wheel.scrolled) >= 120) {
                        wheel.turn(wheel.scrolled > 0 ? -1 : 1);
                        wheel.scrolled -= Math.sign(wheel.scrolled) * 120;
                    }
                }
            }

            Column {
                id: slots
                width: wheel.width

                Repeater {
                    model: [-2, -1, 0, 1, 2]

                    Item {
                        id: slot

                        required property int modelData

                        width: wheel.width
                        height: 30

                        Label {
                            anchors.centerIn: parent
                            text: String(((wheel.value + slot.modelData) % wheel.count + wheel.count) % wheel.count).padStart(2, "0")
                            color: slot.modelData === 0 ? Theme.foreground : Theme.muted
                            opacity: [1, 0.75, 0.45][Math.abs(slot.modelData)]
                            font.pixelSize: slot.modelData === 0 ? Theme.fontSizeTitle : Theme.fontSize
                            font.weight: slot.modelData === 0 ? Font.Medium : Font.Normal
                            font.features: {
                                "tnum": 1
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: slot.modelData !== 0
                            cursorShape: Qt.PointingHandCursor
                            onClicked: wheel.turn(slot.modelData)
                        }
                    }
                }
            }
        }

        StepButton {
            width: wheel.width
            height: 20
            icon: Icons.chevronDown
            onStep: wheel.turn(1)
        }
    }

    Picker {
        id: picker
        anchorItem: root

        content: Component {
            Column {
                spacing: 8

                Item {
                    implicitWidth: wheels.width
                    implicitHeight: wheels.height

                    // The frame across the middle row, where the time is read.
                    Rectangle {
                        x: 0
                        y: 20 + 2 * 30
                        width: wheels.width
                        height: 30
                        radius: Theme.radius
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.accent
                    }

                    Row {
                        id: wheels

                        Wheel {
                            count: 24
                            value: Math.floor(root.pending / 60)
                            onMoved: value => root.pending = value * 60 + root.pending % 60
                        }

                        Label {
                            y: 20 + 2 * 30
                            height: 30
                            verticalAlignment: Text.AlignVCenter
                            text: ":"
                            font.pixelSize: Theme.fontSizeTitle
                            font.weight: Font.Medium
                        }

                        Wheel {
                            count: 60
                            value: root.pending % 60
                            onMoved: value => root.pending = Math.floor(root.pending / 60) * 60 + value
                        }
                    }
                }

                TextButton {
                    width: wheels.width
                    primary: true
                    text: I18n.t("common.choose")
                    onClicked: {
                        if (root.pending !== root.minutes)
                            root.edited(root.pending);
                        picker.open = false;
                    }
                }
            }
        }
    }
}
