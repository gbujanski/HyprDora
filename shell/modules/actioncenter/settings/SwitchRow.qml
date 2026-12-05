import QtQuick
import qs.components

// A setting with a switch, the whole row toggling it.
ItemRow {
    id: row

    property bool checked: false

    signal toggled

    onClicked: row.toggled()

    trailing: Switch {
        anchors.verticalCenter: parent.verticalCenter
        checked: row.checked
        onToggled: row.toggled()
    }
}
