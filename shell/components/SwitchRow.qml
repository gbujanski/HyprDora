import QtQuick

// A setting with a switch, the whole row toggling it. Paused, the switch is dimmed, as what it turns on waits for
// something else that is off; the row still toggles it.
ItemRow {
    id: row

    property bool checked: false
    property bool paused: false

    signal toggled

    onClicked: row.toggled()

    trailing: Switch {
        anchors.verticalCenter: parent.verticalCenter
        checked: row.checked
        active: !row.paused
        onToggled: row.toggled()
    }
}
