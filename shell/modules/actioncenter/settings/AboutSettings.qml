import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services

// HyprDora's mark beside the computer's name, which a click turns into a field, and what the computer is,
// with a button that copies it all as text.
Column {
    id: root

    spacing: 2

    Component.onCompleted: SystemInfo.refresh()

    EditableTitle {
        id: title
        width: root.width
        text: SystemInfo.name
        busy: SystemInfo.saving
        onEdited: text => SystemInfo.setName(text)

        Image {
            width: 40
            height: 40
            sourceSize: Qt.size(80, 80)
            source: Quickshell.iconPath("hyprdora", true)
        }
    }

    Label {
        width: root.width
        visible: title.editing && SystemInfo.networkName(title.editText) !== ""
        leftPadding: 8
        bottomPadding: 4
        text: SystemInfo.networkName(title.editText)
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        elide: Text.ElideRight
    }

    ErrorBanner {
        width: root.width
        text: SystemInfo.error
    }

    Item {
        width: 1
        height: 6
    }

    Repeater {
        model: SystemInfo.rows

        Item {
            required property var modelData

            width: root.width
            height: Math.max(22, value.implicitHeight + 4)

            Label {
                id: label
                anchors {
                    left: parent.left
                    leftMargin: 8
                    top: parent.top
                    topMargin: 2
                }
                width: 110
                text: parent.modelData.label
                color: Theme.muted
                elide: Text.ElideRight
            }

            Label {
                id: value
                anchors {
                    left: label.right
                    right: parent.right
                    leftMargin: 8
                    rightMargin: 8
                    top: parent.top
                    topMargin: 2
                }
                text: parent.modelData.value
                horizontalAlignment: Text.AlignRight
                wrapMode: Text.Wrap
            }
        }
    }

    Item {
        width: 1
        height: 6
    }

    TextButton {
        anchors.right: parent.right
        text: copiedTimer.running ? I18n.t("about.copied") : I18n.t("about.copy")
        onClicked: {
            SystemInfo.copy();
            copiedTimer.restart();
        }
    }

    Timer {
        id: copiedTimer
        interval: 1500
    }
}
