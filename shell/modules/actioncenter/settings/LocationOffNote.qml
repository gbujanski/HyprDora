import QtQuick
import qs.config
import qs.components
import qs.services

// Under a setting that uses the location, while the location is off in the system: that the setting has no effect,
// and a link to where the location is turned on.
Column {
    id: root

    visible: !Location.enabled
    leftPadding: Theme.px(8)
    rightPadding: Theme.px(8)
    bottomPadding: Theme.px(4)

    Label {
        width: root.width - root.leftPadding - root.rightPadding
        text: I18n.t("location.off")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    Label {
        width: root.width - root.leftPadding - root.rightPadding
        text: I18n.t("location.open")
        color: Theme.accent
        font.pixelSize: Theme.fontSizeSmall
        font.underline: area.containsMouse
        wrapMode: Text.WordWrap

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Panels.showSettings("privacy", "")
        }
    }
}
