import QtQuick
import qs.config

// A name as a title with a pencil, which a click turns into a field: Enter saves it, Esc leaves it as it was.
// What goes before the name, such as a logo, is given as children, 40 pixels square.
Item {
    id: root

    property string text: ""
    // What the field starts with, when it differs from what is shown, as a login shown for a missing name.
    property string value: text
    // Saving: the name cannot be edited until it is done.
    property bool busy: false
    readonly property bool editing: field.visible
    // What is typed while editing.
    readonly property alias editText: field.text
    default property alias leading: leadingSlot.data

    signal edited(string text)

    /** Turns the name into a field with it typed in. */
    function startEditing() {
        field.text = value;
        field.visible = true;
        field.focusInput();
    }

    implicitHeight: Theme.px(40)

    Item {
        id: leadingSlot
        width: children.length > 0 ? Theme.px(40) : 0
        height: Theme.px(40)
    }

    // The name, with a pencil; a click starts editing.
    Rectangle {
        anchors {
            fill: parent
            leftMargin: leadingSlot.width > 0 ? leadingSlot.width + Theme.px(8) : 0
        }
        visible: !root.editing
        radius: Theme.radius
        color: area.containsMouse ? Theme.surface : "transparent"

        Title {
            anchors {
                left: parent.left
                right: pencil.left
                leftMargin: Theme.px(8)
                rightMargin: Theme.px(8)
                verticalCenter: parent.verticalCenter
            }
            text: root.text
            elide: Text.ElideRight
        }

        Spinner {
            anchors {
                right: pencil.left
                rightMargin: Theme.px(6)
                verticalCenter: parent.verticalCenter
            }
            running: root.busy
        }

        Icon {
            id: pencil
            anchors {
                right: parent.right
                rightMargin: Theme.px(10)
                verticalCenter: parent.verticalCenter
            }
            text: Icons.edit
            color: Theme.muted
        }

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            enabled: !root.busy
            onClicked: root.startEditing()
        }
    }

    TextField {
        id: field
        anchors {
            left: parent.left
            leftMargin: leadingSlot.width > 0 ? leadingSlot.width + Theme.px(8) : 0
            right: parent.right
            verticalCenter: parent.verticalCenter
        }
        visible: false
        onAccepted: {
            visible = false;
            if (text.trim() !== root.value)
                root.edited(text);
        }
        onCancelled: visible = false
    }
}
