import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

Scope {
    id: root

    // Toasts wait while the action center, which opens where they appear, or the notification panel, which
    // lists the same notifications, is open.
    readonly property bool shown: Notifications.popups.length > 0 && !Panels.isOpen("actioncenter") && !Panels.isOpen("notifications")
    property bool open: false

    onShownChanged: {
        if (shown) {
            emptied.stop();
            open = true;
        } else {
            emptied.restart();
        }
    }

    // The window stays for a moment with nothing in it, as Hyprland can take the box off a shared screen a frame before
    // the closed window. Nothing tells what Hyprland has drawn, so this is a time, enough for a slow computer's frames.
    // Workaround: hyprland-share-closing-layer
    Timer {
        id: emptied
        interval: 500
        onTriggered: root.open = false
    }

    LazyLoader {
        active: root.open

        PanelWindow {
            id: window

            // The most the toasts took since the window opened: it does not get smaller, as the box would before them.
            // Workaround: hyprland-share-closing-layer
            property real tallest: 1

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
            implicitHeight: tallest
            color: "transparent"
            // Clicks beside the toasts go to what is under the window.
            mask: Region {
                item: column
            }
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
                onImplicitHeightChanged: window.tallest = Math.max(window.tallest, implicitHeight)

                Repeater {
                    model: ScriptModel {
                        values: root.shown ? Notifications.popups : []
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
