import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config

// A small window of its own under a field, for picking its value, such as a day from a month or a time on
// two wheels. A click anywhere but on it or the field closes it: outside the field's window through
// Hyprland's focus grab, which keeps that window so typing in the field still works, and inside that window
// through a catcher laid over it while the picker is open. It goes above the field where there is no room
// below.
Scope {
    id: root

    required property Item anchorItem
    property bool open: false
    // What the window shows; it is made each time the window opens.
    property Component content: null

    LazyLoader {
        active: root.open

        PopupWindow {
            id: popup

            anchor.item: root.anchorItem
            anchor.edges: Edges.Bottom
            anchor.gravity: Edges.Bottom
            anchor.margins.bottom: -Theme.px(4)
            anchor.adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
            visible: true
            color: "transparent"
            implicitWidth: box.width
            implicitHeight: box.height

            Rectangle {
                id: box

                width: body.implicitWidth + 2 * Theme.panelPadding
                height: body.implicitHeight + 2 * Theme.panelPadding
                radius: Theme.panelRadius
                color: Theme.background
                border.width: 1
                border.color: Theme.surface

                Loader {
                    id: body
                    x: Theme.panelPadding
                    y: Theme.panelPadding
                    sourceComponent: root.content
                }
            }

            // Over the field's window; it only watches, so the click still does what it does there.
            Item {
                parent: root.anchorItem.Window.contentItem
                anchors.fill: parent
                z: 1000

                TapHandler {
                    onTapped: point => {
                        const at = root.anchorItem.mapFromItem(null, point.scenePosition);
                        if (!root.anchorItem.contains(at))
                            root.open = false;
                    }
                }
            }

            // A click outside this window and the field's ends the grab and closes it.
            HyprlandFocusGrab {
                active: true
                windows: [popup, root.anchorItem.QsWindow.window]
                onCleared: root.open = false
            }
        }
    }
}
