import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

Scope {
    // Toasts wait while the action center, which opens where they appear, or the notification panel, which
    // lists the same notifications, is open.
    LazyLoader {
        active: Notifications.popups.length > 0 && !Panels.isOpen("actioncenter") && !Panels.isOpen("notifications")

        PanelWindow {
            screen: Displays.mainScreen
            anchors {
                top: true
                right: true
            }
            margins {
                top: Theme.panelMargin
                right: Theme.panelMargin
            }
            exclusionMode: ExclusionMode.Normal
            implicitWidth: Theme.panelWidth
            implicitHeight: Math.max(1, column.implicitHeight)
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            // Hyprland leaves the private ones out of what it captures, by this name (hypr/rules.lua). A window
            // keeps the name it opened with, which is enough: the setting's switch is in the action center, and
            // this window is closed while that is open.
            WlrLayershell.namespace: Settings.privateNotifications ? "hyprdora-notifications-private" : "hyprdora-notifications"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Column {
                id: column
                width: parent.width
                spacing: Theme.px(6)

                Repeater {
                    model: ScriptModel {
                        values: Notifications.popups
                    }

                    NotificationCard {
                        id: card

                        required property var modelData

                        width: column.width
                        notification: modelData
                        floating: true
                        opacity: 0
                        Component.onCompleted: opacity = 1
                        onActivated: Notifications.endPopup(modelData)

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Theme.animPanel
                            }
                        }

                        Timer {
                            id: lifetime
                            interval: Notifications.popupTimeout(card.modelData)
                            running: interval > 0 && !card.hovered
                            onTriggered: Notifications.endPopup(card.modelData)
                        }

                        // Replacing the content (replaces_id) extends the toast's lifetime.
                        Connections {
                            target: card.modelData
                            function onSummaryChanged() {
                                lifetime.restart();
                            }
                            function onBodyChanged() {
                                lifetime.restart();
                            }
                        }
                    }
                }
            }
        }
    }
}
