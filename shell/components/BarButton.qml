import QtQuick
import qs.config

// Bar item: icon, optional text, hover background and tooltip. Items declared inside it come after the text, which
// lets a button show something other than a glyph from the icon font.
Rectangle {
    id: root

    property string icon: ""
    property string label: ""
    // Longer text is cut with an ellipsis; 0 keeps it whole.
    property real labelMaxWidth: 0
    property color contentColor: Theme.foreground
    property string tooltip: ""
    property bool interactive: true
    default property alias content: content.data

    signal clicked
    signal scrolled(int direction)

    // Whole pixels, so the buttons after it in the bar stay on whole pixels too.
    implicitWidth: Math.ceil(content.implicitWidth) + Theme.px(12)
    implicitHeight: Theme.barHeight - Theme.px(6)
    radius: Theme.radius
    color: mouse.containsMouse && interactive ? Theme.surface : "transparent"

    Behavior on color {
        ColorAnimation {
            duration: Theme.animFast
        }
    }

    Row {
        id: content
        anchors.centerIn: parent
        spacing: Theme.px(5)

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            text: root.icon
            color: root.contentColor
            visible: text !== ""
        }

        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: root.labelMaxWidth > 0 ? Math.min(implicitWidth, root.labelMaxWidth) : implicitWidth
            text: root.label
            color: root.contentColor
            elide: Text.ElideRight
            visible: text !== ""
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.interactive)
            root.clicked()
        onWheel: wheel => root.scrolled(wheel.angleDelta.y > 0 ? 1 : -1)
    }

    Tooltip {
        target: root
        text: root.tooltip
        hovered: mouse.containsMouse
    }
}
