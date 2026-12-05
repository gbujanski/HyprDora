import QtQuick
import qs.config

// A field for a value typed by hand, with two small arrows stacked at its right edge, as in a number input,
// that change it by one step, held to repeat faster; the up and down keys do the same. A click on the text
// is reported, for a picker to open, and so is typing, for it to close.
Rectangle {
    id: root

    property alias text: input.text
    // Fixed separators, digits only between them, as 99.99.9999.
    property alias inputMask: input.inputMask
    property bool invalid: false
    // Whether Escape is taken here, as while a picker is open, rather than left to the form.
    property bool catchEscape: false

    signal step(int delta)
    signal tapped
    signal typed
    // Enter was pressed or the field lost the keyboard: time to read what was typed.
    signal finished
    signal escaped

    implicitHeight: Theme.px(30)
    radius: Theme.radius
    color: Theme.surface
    border.width: 1
    border.color: root.invalid ? Theme.error : input.activeFocus ? Theme.accent : Theme.surfaceHover

    TextInput {
        id: input
        anchors {
            left: parent.left
            right: arrows.left
            top: parent.top
            bottom: parent.bottom
            leftMargin: Theme.px(6)
        }
        horizontalAlignment: TextInput.AlignHCenter
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.foreground
        selectionColor: Theme.accent
        selectedTextColor: Theme.accentText
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.features: {
            "tnum": 1
        }
        selectByMouse: true
        onTextEdited: root.typed()
        onAccepted: root.finished()
        onActiveFocusChanged: {
            if (!activeFocus)
                root.finished();
        }
        Keys.onUpPressed: root.step(1)
        Keys.onDownPressed: root.step(-1)
        Keys.onEscapePressed: event => {
            if (root.catchEscape)
                root.escaped();
            else
                event.accepted = false;
        }

        // Passive, so the click still places the cursor.
        TapHandler {
            onTapped: root.tapped()
        }
    }

    Column {
        id: arrows
        anchors {
            right: parent.right
            rightMargin: Theme.px(2)
            verticalCenter: parent.verticalCenter
        }

        StepButton {
            icon: Icons.chevronUp
            onStep: root.step(1)
        }

        StepButton {
            icon: Icons.chevronDown
            onStep: root.step(-1)
        }
    }
}
