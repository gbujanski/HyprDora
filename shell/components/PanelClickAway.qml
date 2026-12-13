import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

// A clear window over a screen other than the open panel's, so a click there closes the panel as a click
// beside it does. It keeps clear of the bar, which stays clickable as it does on the panel's own screen, and
// it exists only while a panel is open elsewhere, and not hidden for the keyring's prompt. It lies on the top layer, under the overlays, so a
// notification or a display prompt on that screen keeps taking clicks.
Scope {
    id: root

    required property ShellScreen modelData

    LazyLoader {
        active: Panels.current !== "" && !Panels.away && Panels.currentScreen !== root.modelData

        PanelWindow {
            screen: root.modelData
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Normal
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "hyprdora-clickaway"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                onClicked: Panels.close()
            }
        }
    }
}
