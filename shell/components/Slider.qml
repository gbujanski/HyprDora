import QtQuick
import qs.config

Item {
    id: root

    property real value: 0
    // Levels above 0 where the slider stops, marked on its track, as for a light with few; 0 moves freely.
    property int levels: 0
    property real step: levels > 0 ? 1 / levels : 0.05
    property bool active: true

    signal moved(real value)

    readonly property real shownValue: area.pressed ? dragValue : Math.max(0, Math.min(1, value))
    property real dragValue: 0

    function emitValue(newValue) {
        if (active)
            moved(snapped(Math.max(0, Math.min(1, newValue))));
    }

    /**
     * Returns the nearest level to a value, or the value itself on a slider without levels.
     * @param {real} value  0..1
     * @returns {real}
     */
    function snapped(value) {
        return levels > 0 ? Math.round(value * levels) / levels : value;
    }

    function valueAt(x) {
        return snapped(Math.max(0, Math.min(1, (x - knob.width / 2) / (width - knob.width))));
    }

    implicitWidth: Theme.px(200)
    implicitHeight: Theme.px(22)
    activeFocusOnTab: true

    Keys.onLeftPressed: emitValue(value - step)
    Keys.onRightPressed: emitValue(value + step)

    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Theme.px(6)
        radius: height / 2
        color: Theme.surface

        Rectangle {
            height: parent.height
            width: knob.x + knob.width / 2
            radius: parent.radius
            color: root.active ? Theme.accent : Theme.dim
        }
    }

    Repeater {
        model: root.levels > 0 ? root.levels + 1 : 0

        Rectangle {
            required property int index
            anchors.verticalCenter: parent.verticalCenter
            x: index / root.levels * (root.width - knob.width) + (knob.width - width) / 2
            width: Theme.px(4)
            height: Theme.px(4)
            radius: height / 2
            color: index / root.levels <= root.shownValue ? Theme.background : Theme.muted
        }
    }

    Rectangle {
        id: knob
        anchors.verticalCenter: parent.verticalCenter
        x: root.shownValue * (root.width - width)
        width: Theme.px(14)
        height: Theme.px(14)
        radius: height / 2
        color: root.active ? Theme.foreground : Theme.muted
        border.width: root.activeFocus ? 2 : 0
        border.color: Theme.accent
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.active
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        onPressed: mouse => {
            root.dragValue = root.valueAt(mouse.x);
            root.emitValue(root.dragValue);
        }
        onPositionChanged: mouse => {
            // Hover is tracked for the wheel, so moving over the slider without a press must not change it.
            if (!pressed)
                return;
            root.dragValue = root.valueAt(mouse.x);
            root.emitValue(root.dragValue);
        }
        hoverEnabled: true

        // When the pointer was brought here by scrolling the page, the wheel keeps scrolling the page: wheel
        // events right after entering, and every one that follows without a pause, go to the parent.
        property real enteredAt: 0
        property real passedAt: 0

        onContainsMouseChanged: {
            if (containsMouse)
                enteredAt = Date.now();
        }
        onWheel: wheel => {
            const now = Date.now();
            if (now - enteredAt < 400 || now - passedAt < 300) {
                passedAt = now;
                wheel.accepted = false;
                return;
            }
            root.emitValue(root.value + (wheel.angleDelta.y > 0 ? root.step : -root.step));
        }
    }
}
