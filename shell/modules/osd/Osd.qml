import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.config
import qs.components
import qs.services

// Volume, brightness and keyboard layout indicator. It shows only when asked through Indicator, for a change
// the user made (keys, the bar's sound icon), and then follows the current value, so it never shows for a change that
// happens on its own. The one exception reads PipeWire: a Bluetooth headset with its own volume buttons
// changes the volume directly, which counts as the user's when the output has stayed the same for a while,
// so switching outputs, as when headphones disconnect, does not show it.
Scope {
    id: root

    property string kind: ""
    property bool shown: false

    // When the default output last changed, in milliseconds.
    property real sinkChangedAt: Date.now()
    readonly property int settleTime: 3000

    readonly property string icon: {
        switch (kind) {
        case "volume":
            return Icons.volume(Audio.volume, Audio.muted);
        case "microphone":
            return Icons.microphone(Audio.sourceMuted);
        case "display":
            return Brightness.stepped === Brightness.display && AutoBrightness.available ? Icons.brightnessAuto : Icons.brightness;
        case "keyboard":
            return Icons.keyboard;
        case "layout":
            return Icons.keyboardLayout;
        case "touchpad":
            return Icons.touchpad;
        case "copied":
            return Icons.clipboard;
        }
        return "";
    }
    readonly property real value: {
        switch (kind) {
        case "volume":
            return Audio.muted ? 0 : Audio.volume / Audio.maxVolume;
        case "display":
            return Brightness.stepped?.level ?? 0;
        case "keyboard":
            return Brightness.keyboard.level;
        }
        return 0;
    }
    readonly property string title: {
        switch (kind) {
        case "volume":
            return Audio.muted ? I18n.t("osd.muted") : `${Math.round(Audio.volume * 100)}%`;
        case "microphone":
            return Audio.sourceMuted ? I18n.t("osd.micMuted") : I18n.t("osd.micOn");
        case "layout":
            return Input.nameOf(Input.active);
        case "touchpad":
            return Input.touchpadOn ? I18n.t("osd.touchpadOn") : I18n.t("osd.touchpadOff");
        case "copied":
            return I18n.t("osd.copied", {
                text: Emoji.lastCopied
            });
        case "display":
        case "keyboard":
            return `${Math.round(value * 100)}%`;
        }
        return "";
    }
    // The brightness indicator shows on the monitor it changes: an external one by its connector, the laptop's own
    // backlight on the laptop screen, or the main screen while that screen is off.
    readonly property var brightnessScreen: {
        const connector = Brightness.stepped?.connector;
        const changed = Quickshell.screens.find(s => connector ? s.name === connector : Displays.isInternal(s));
        return changed ?? Displays.mainScreen;
    }
    readonly property bool showBar: kind !== "microphone" && kind !== "layout" && kind !== "touchpad" && kind !== "copied"

    /**
     * Shows the indicator for a kind, unless a panel with the same controls is open.
     * @param {string} kindName  "volume", "microphone", "display", "keyboard", "layout", "touchpad" or "copied"
     */
    function show(kindName) {
        if (Panels.isOpen("actioncenter") || (Panels.isOpen("sound") && (kindName === "volume" || kindName === "microphone")))
            return;
        kind = kindName;
        shown = true;
        hideTimer.restart();
    }

    /**
     * Tells whether the default output is a Bluetooth device.
     * @returns {bool}
     */
    function sinkIsBluetooth() {
        return (Audio.sink?.properties?.["device.api"] ?? "") === "bluez5";
    }

    Timer {
        id: hideTimer
        interval: 1500
        onTriggered: root.shown = false
    }

    Timer {
        id: fadeDelay
        interval: Theme.animFast + 20
    }

    onShownChanged: if (!shown)
        fadeDelay.restart()

    Connections {
        target: Indicator

        function onRequested(kind) {
            root.show(kind);
        }
    }

    Connections {
        target: Audio

        function onSinkChanged() {
            root.sinkChangedAt = Date.now();
        }
        // A headset's own volume buttons, on an output that has not just changed.
        function onVolumeChanged() {
            if (root.sinkIsBluetooth() && Date.now() - root.sinkChangedAt > root.settleTime)
                root.show("volume");
        }
    }

    LazyLoader {
        active: root.shown || fadeDelay.running

        PanelWindow {
            screen: root.kind === "display" ? root.brightnessScreen : Displays.mainScreen
            anchors.bottom: true
            margins.bottom: Theme.px(72)
            exclusionMode: ExclusionMode.Ignore
            implicitWidth: Theme.px(300)
            implicitHeight: Theme.px(52)
            color: "transparent"
            // An empty mask lets clicks through to windows below.
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "hyprdora-osd"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Theme.background
                border.width: 1
                border.color: Theme.surface
                opacity: visibleState.on ? 1 : 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: Theme.animFast
                    }
                }

                QtObject {
                    id: visibleState
                    property bool on: false
                    Component.onCompleted: on = Qt.binding(() => root.shown)
                }

                Icon {
                    id: osdIcon
                    anchors {
                        left: parent.left
                        leftMargin: Theme.px(18)
                        verticalCenter: parent.verticalCenter
                    }
                    text: root.icon
                    struck: root.kind === "display" && Brightness.stepped === Brightness.display && AutoBrightness.available && !Settings.automaticBrightness
                    font.pixelSize: Theme.iconSizeLarge
                }

                Rectangle {
                    id: track
                    anchors {
                        left: osdIcon.right
                        right: valueLabel.left
                        leftMargin: Theme.px(12)
                        rightMargin: Theme.px(12)
                        verticalCenter: parent.verticalCenter
                    }
                    visible: root.showBar
                    height: Theme.px(6)
                    radius: height / 2
                    color: Theme.surface

                    Rectangle {
                        height: parent.height
                        width: parent.width * Math.max(0, Math.min(1, root.value))
                        radius: parent.radius
                        color: Theme.accent

                        Behavior on width {
                            NumberAnimation {
                                duration: Theme.animFast
                            }
                        }
                    }
                }

                Label {
                    id: valueLabel
                    anchors {
                        right: root.showBar ? parent.right : undefined
                        rightMargin: Theme.px(18)
                        left: root.showBar ? undefined : osdIcon.right
                        leftMargin: Theme.px(12)
                        verticalCenter: parent.verticalCenter
                    }
                    text: root.title
                    font.weight: Font.Medium
                }
            }
        }
    }

    IpcHandler {
        target: "osd"

        function describe(): string {
            return JSON.stringify({
                shown: root.shown,
                kind: root.kind,
                title: root.title,
                value: root.value
            });
        }
        // Not "show", which the qs command line takes for its own subcommand.
        function request(kind: string): void {
            Indicator.show(kind);
        }
    }
}
