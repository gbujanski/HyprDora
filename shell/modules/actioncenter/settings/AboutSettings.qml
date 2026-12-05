import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services

// HyprDora's mark beside the computer's name, which a click turns into a field, and what the computer is,
// with a button that copies it all as text.
Column {
    id: root

    spacing: Theme.px(2)

    Component.onCompleted: SystemInfo.refresh()

    EditableTitle {
        id: title
        width: root.width
        text: SystemInfo.name
        busy: SystemInfo.saving
        onEdited: text => SystemInfo.setName(text)

        Image {
            width: Theme.px(40)
            height: Theme.px(40)
            sourceSize: Qt.size(Theme.px(80), Theme.px(80))
            source: Quickshell.iconPath("hyprdora", true)
        }
    }

    Label {
        width: root.width
        visible: title.editing && SystemInfo.networkName(title.editText) !== ""
        leftPadding: Theme.px(8)
        bottomPadding: Theme.px(4)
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
        height: Theme.px(6)
    }

    Repeater {
        model: SystemInfo.rows

        Item {
            required property var modelData

            width: root.width
            height: Math.max(Theme.px(22), value.implicitHeight + Theme.px(4))

            Label {
                id: label
                anchors {
                    left: parent.left
                    leftMargin: Theme.px(8)
                    top: parent.top
                    topMargin: Theme.px(2)
                }
                width: Theme.px(110)
                text: parent.modelData.label
                color: Theme.muted
                elide: Text.ElideRight
            }

            Label {
                id: value
                anchors {
                    left: label.right
                    right: parent.right
                    leftMargin: Theme.px(8)
                    rightMargin: Theme.px(8)
                    top: parent.top
                    topMargin: Theme.px(2)
                }
                text: parent.modelData.value
                horizontalAlignment: Text.AlignRight
                wrapMode: Text.Wrap
            }
        }
    }

    Item {
        width: 1
        height: Theme.px(6)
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
