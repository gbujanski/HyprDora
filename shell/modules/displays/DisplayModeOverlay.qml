import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.components
import qs.services

// The display modes while their key is being pressed: the one in use framed, the one to come filled.
LazyLoader {
    active: DisplayMode.shown

    PanelWindow {
        screen: Displays.mainScreen
        anchors.bottom: true
        margins.bottom: Theme.px(72)
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: tiles.width + 2 * tiles.x
        implicitHeight: tiles.height + 2 * tiles.y
        color: "transparent"
        // An empty mask lets clicks through to windows below.
        mask: Region {}
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "hyprdora-display-mode"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            radius: Theme.panelRadius
            color: Theme.background
            border.width: 1
            border.color: Theme.surface
        }

        Row {
            id: tiles
            x: Theme.px(12)
            y: Theme.px(12)
            spacing: Theme.px(6)

            Repeater {
                model: DisplayMode.modes

                Rectangle {
                    id: tile

                    required property string modelData
                    readonly property bool chosen: modelData === DisplayMode.chosen
                    readonly property var look: ({
                            internal: [Icons.laptop, "displays.internalOnly"],
                            external: [Icons.monitor, "displays.externalOnly"],
                            mirror: [Icons.displayMirror, "displays.mirror"],
                            extend: [Icons.displayExtend, "displays.extend"]
                        })[modelData]

                    width: Theme.px(124)
                    height: Theme.px(84)
                    radius: Theme.radius
                    color: chosen ? Theme.accent : Theme.surface
                    border.width: modelData === DisplayMode.current ? 1 : 0
                    border.color: Theme.accent

                    Column {
                        anchors.centerIn: parent
                        spacing: Theme.px(6)

                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: tile.look[0]
                            font.pixelSize: Theme.iconSizeHero
                            color: tile.chosen ? Theme.accentText : Theme.foreground
                        }

                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: I18n.t(tile.look[1])
                            color: tile.chosen ? Theme.accentText : Theme.foreground
                        }
                    }
                }
            }
        }
    }
}
