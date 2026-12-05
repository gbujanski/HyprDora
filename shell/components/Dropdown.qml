import QtQuick
import qs.config

// Row showing the current value that expands into options: [{ value, label }].
Expandable {
    id: root

    property string title: ""
    property var options: []
    property var currentValue

    signal selected(var value)

    readonly property var currentOption: options.find(o => o.value === currentValue) ?? null

    header: Rectangle {
        width: parent.width
        height: Theme.px(34)
        radius: Theme.radius
        color: headerArea.containsMouse ? Theme.surfaceHover : "transparent"

        Label {
            anchors {
                left: parent.left
                leftMargin: Theme.px(8)
                verticalCenter: parent.verticalCenter
            }
            text: root.title
            color: Theme.muted
        }

        Row {
            anchors {
                right: parent.right
                rightMargin: Theme.px(6)
                verticalCenter: parent.verticalCenter
            }
            spacing: Theme.px(4)

            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: root.currentOption?.label ?? I18n.t("common.none")
                font.weight: Font.Medium
            }

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: root.expanded ? Icons.chevronUp : Icons.chevronDown
                color: Theme.muted
                visible: root.options.length > 1
            }
        }

        MouseArea {
            id: headerArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: root.options.length > 1
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
        }
    }

    Repeater {
        model: root.expanded ? root.options : []

        ListRow {
            required property var modelData
            width: root.contentWidth
            text: modelData.label
            selected: modelData.value === root.currentValue
            onClicked: {
                // Selected first: collapsing removes this row, and its handler with it.
                root.selected(modelData.value);
                root.expanded = false;
            }
        }
    }
}
