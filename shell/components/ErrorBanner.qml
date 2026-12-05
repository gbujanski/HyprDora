import QtQuick
import qs.config

Rectangle {
    id: root

    property string text: ""

    visible: text !== ""
    implicitHeight: errorText.implicitHeight + Theme.px(16)
    radius: Theme.radius
    color: Theme.surface
    border.width: 1
    border.color: Theme.error

    Icon {
        id: errorIcon
        anchors {
            left: parent.left
            leftMargin: Theme.px(10)
            verticalCenter: parent.verticalCenter
        }
        text: Icons.alert
        color: Theme.error
    }

    Label {
        id: errorText
        anchors {
            left: errorIcon.right
            right: parent.right
            leftMargin: Theme.px(8)
            rightMargin: Theme.px(10)
            verticalCenter: parent.verticalCenter
        }
        wrapMode: Text.Wrap
        text: root.text
    }
}
