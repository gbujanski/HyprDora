import QtQuick
import qs.config

// A small button that changes a value by one step: once when pressed, then again while held, the faster the
// longer it is held, up to about 25 steps a second, so a held button stays easy to stop on time.
Rectangle {
    id: root

    property string icon: ""

    signal step

    implicitWidth: Theme.px(18)
    implicitHeight: Theme.px(14)
    radius: Theme.px(4)
    color: area.pressed ? Theme.accentSoft : area.containsMouse ? Theme.surfaceHover : "transparent"

    Icon {
        anchors.centerIn: parent
        text: root.icon
        color: Theme.muted
        font.pixelSize: Theme.iconSizeSmall
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: {
            root.step();
            repeat.interval = 400;
            repeat.start();
        }
        onReleased: repeat.stop()
        onCanceled: repeat.stop()
    }

    // Each step comes a fifth sooner than the one before, down to the limit.
    Timer {
        id: repeat
        repeat: true
        onTriggered: {
            root.step();
            interval = Math.max(40, Math.round(interval * 0.8));
        }
    }
}
