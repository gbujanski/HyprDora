import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services
import qs.components

PanelWindow {
    id: bar

    required property ShellScreen modelData

    screen: modelData
    anchors {
        top: true
        left: true
        right: true
    }
    implicitHeight: Theme.barHeight
    color: Theme.background
    WlrLayershell.namespace: "hyprdora-bar"

    Workspaces {
        id: workspaces
        anchors {
            left: parent.left
            leftMargin: Theme.px(6)
            verticalCenter: parent.verticalCenter
        }
        screen: bar.modelData
    }

    Row {
        id: middle
        anchors.centerIn: parent
        spacing: Theme.px(2)

        Clock {
            id: clock
            anchors.verticalCenter: parent.verticalCenter
            screen: bar.modelData
        }

        BarButton {
            id: notificationsButton
            anchors.verticalCenter: parent.verticalCenter
            icon: Notifications.dnd ? Icons.bellOff : Notifications.count > 0 ? Icons.bellBadge : Icons.bell
            label: Notifications.count > 0 ? String(Notifications.count) : ""
            contentColor: Panels.isOpen("notifications") || Notifications.count > 0 ? Theme.accent : Theme.foreground
            tooltip: Notifications.dnd ? I18n.t("notifications.dnd") : Notifications.count > 0 ? I18n.t("notifications.count", {
                count: Notifications.count
            }) : I18n.t("notifications.title")
            onClicked: Panels.toggle("notifications", bar.modelData)
        }

        // Shown while something plays or is paused; opens the player controls. The title takes only the room the
        // centred row leaves free up to the nearer side, so it never runs under the workspaces or the status icons.
        // A bar too narrow for the row without it is left as it is.
        BarButton {
            anchors.verticalCenter: parent.verticalCenter
            visible: Media.hasPlayer
            icon: Media.player?.isPlaying ? Icons.music : Icons.pause
            label: Media.player?.trackTitle || Media.player?.identity || ""
            labelMaxWidth: Theme.px(180)
            maxWidth: 2 * Math.min(bar.width / 2 - workspaces.x - workspaces.width, rightSide.x - bar.width / 2) - 2 * Theme.px(8) - clock.width - notificationsButton.width - 2 * middle.spacing
            labelMinChars: 8
            contentColor: Panels.isOpen("media") ? Theme.accent : Theme.foreground
            tooltip: [Media.player?.trackArtist, Media.player?.trackTitle].filter(Boolean).join(" – ") || label
            onClicked: Panels.toggle("media", bar.modelData)
        }
    }

    Row {
        id: rightSide
        anchors {
            right: parent.right
            rightMargin: Theme.px(6)
            verticalCenter: parent.verticalCenter
        }
        spacing: Theme.spacing

        BarButton {
            anchors.verticalCenter: parent.verticalCenter
            visible: Capture.recording
            icon: Icons.record
            label: Capture.elapsedText
            contentColor: Theme.error
            tooltip: I18n.t("capture.stop")
            onClicked: Capture.stopRecording()
        }

        Tray {
            anchors.verticalCenter: parent.verticalCenter
            barWindow: bar
        }

        StatusIcons {
            anchors.verticalCenter: parent.verticalCenter
            screen: bar.modelData
        }
    }
}
