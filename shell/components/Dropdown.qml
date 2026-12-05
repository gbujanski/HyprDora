import QtQuick
import qs.config

// Row showing the current value that expands into options: [{ value, label }]. With nothing to choose it only shows
// the value. A compact row sits under another setting, as a detail of it.
Expandable {
    id: root

    property string title: ""
    property var options: []
    property var currentValue
    // The current value as shown; by default the label of its option.
    property string valueText: currentOption?.label ?? I18n.t("common.none")
    // What the setting does, shown above the options; none when empty.
    property string note: ""
    property bool compact: false

    signal selected(var value)

    exclusive: true

    readonly property var currentOption: options.find(o => o.value === currentValue) ?? null
    // A single option unfolds only while it is not already the value, so that it can be chosen.
    readonly property bool choosable: options.length > 1 || (options.length === 1 && currentOption === null)

    header: Rectangle {
        width: parent.width
        height: root.compact ? Theme.px(30) : Theme.px(34)
        radius: Theme.radius
        color: headerArea.containsMouse ? Theme.surfaceHover : "transparent"

        Label {
            id: titleLabel
            anchors {
                left: parent.left
                leftMargin: root.compact ? Theme.px(6) : Theme.px(8)
                verticalCenter: parent.verticalCenter
            }
            text: root.title
            color: Theme.muted
            font.pixelSize: root.compact ? Theme.fontSizeSmall : Theme.fontSize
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
                // Takes the space the title leaves free.
                width: Math.min(implicitWidth, root.width - titleLabel.implicitWidth - Theme.px(50))
                text: root.valueText
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: root.expanded ? Icons.chevronUp : Icons.chevronDown
                color: Theme.muted
                opacity: root.choosable ? 1 : 0
            }
        }

        MouseArea {
            id: headerArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: root.choosable
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
        }
    }

    Label {
        width: root.contentWidth
        visible: root.expanded && root.note !== ""
        leftPadding: Theme.px(6)
        rightPadding: Theme.px(6)
        topPadding: Theme.px(2)
        bottomPadding: Theme.px(4)
        text: root.note
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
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
