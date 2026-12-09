import QtQuick
import Quickshell.Services.UPower
import qs.config
import qs.components
import qs.services
import qs.modules.audio

// Quick settings: toggles, sliders and shortcuts. Notifications and the media player have their own panels
// next to the clock, and display settings live in the settings menu.
Column {
    spacing: Theme.px(6)

    Grid {
        id: tiles

        width: parent.width
        columns: 2
        spacing: Theme.px(6)

        readonly property real tileWidth: (width - spacing) / 2

        Tile {
            width: tiles.tileWidth
            icon: Network.statusIcon
            title: "Wi-Fi"
            subtitle: Network.summary
            active: Network.available && Network.wifiEnabled
            enabledTile: Network.available
            onToggled: Network.setWifiEnabled(!Network.wifiEnabled)
            onOpened: Panels.actionCenterPage = "wifi"
        }

        Tile {
            width: tiles.tileWidth
            icon: Bluetooth.statusIcon
            title: "Bluetooth"
            subtitle: Bluetooth.summary
            active: Bluetooth.enabled
            enabledTile: Bluetooth.hasAdapter && !Bluetooth.blocked
            onToggled: Bluetooth.setEnabled(!Bluetooth.enabled)
            onOpened: Panels.actionCenterPage = "bluetooth"
        }

        Tile {
            width: tiles.tileWidth
            icon: Icons.coffee
            title: I18n.t("coffee.title")
            subtitle: Idle.paused ? I18n.t("coffee.on") : I18n.t("coffee.off")
            active: Idle.paused
            showChevron: false
            onToggled: Idle.paused = !Idle.paused
        }

        // Always shown, because its page is where the first VPN is added.
        Tile {
            width: tiles.tileWidth
            icon: Vpn.statusIcon
            title: "VPN"
            subtitle: Vpn.summary
            active: Vpn.connected
            onToggled: Vpn.connections.length === 0 ? Panels.actionCenterPage = "vpn" : Vpn.toggle()
            onOpened: Panels.actionCenterPage = "vpn"
        }

        Tile {
            width: tiles.tileWidth
            icon: Notifications.dnd ? Icons.bellOff : Icons.bell
            title: I18n.t("notifications.dnd")
            subtitle: Notifications.dnd ? I18n.t("notifications.dndOn") : I18n.t("notifications.dndOff")
            active: Notifications.dnd
            showChevron: false
            onToggled: Notifications.dnd = !Notifications.dnd
        }

        // The same choice as under Appearance in the settings.
        Tile {
            width: tiles.tileWidth
            icon: Icons.themeDark
            title: I18n.t("appearance.darkTile")
            subtitle: Theme.light ? I18n.t("appearance.darkOff") : I18n.t("appearance.darkOn")
            active: !Theme.light
            showChevron: false
            onToggled: Settings.set("theme", Theme.light ? undefined : "light")
        }
    }

    SegmentedControl {
        width: parent.width
        currentValue: Power.profile
        options: [
            {
                value: PowerProfile.PowerSaver,
                label: I18n.t("power.saver"),
                icon: Icons.powerSaver
            },
            {
                value: PowerProfile.Balanced,
                label: I18n.t("power.balanced"),
                icon: Icons.balanced
            },
            {
                value: PowerProfile.Performance,
                label: I18n.t("power.performance"),
                icon: Icons.performance,
                enabled: Power.hasPerformance
            }
        ]
        onSelected: value => Power.setProfile(value)
    }

    Item {
        width: parent.width
        height: Theme.px(2)
    }

    SoundControls {
        width: parent.width
        exclusive: true
    }

    SliderRow {
        width: parent.width
        visible: Brightness.display.available
        icon: AutoBrightness.available ? Icons.brightnessAuto : Icons.brightness
        iconStruck: AutoBrightness.available && !Settings.automaticBrightness
        iconClickable: AutoBrightness.available
        iconTooltip: Settings.automaticBrightness ? I18n.t("backlight.automaticOff") : I18n.t("backlight.automaticOn")
        onIconClicked: AutoBrightness.toggle()
        // With a monitor's slider below, "Screen" alone would not say which.
        title: Brightness.externals.some(d => d.available) ? I18n.t("displays.laptopScreen") : I18n.t("backlight.screen")
        value: Brightness.display.level
        onMoved: value => {
            Brightness.display.setLevel(value);
            AutoBrightness.learn();
        }
    }

    Repeater {
        model: Brightness.externals

        SliderRow {
            required property var modelData

            width: parent.width
            visible: modelData.available
            icon: Icons.brightness
            title: Displays.displayName(Displays.monitors.find(m => m.name === modelData.connector) ?? {
                name: modelData.connector
            })
            value: modelData.level
            onMoved: value => modelData.setLevel(value)
        }
    }

    SliderRow {
        width: parent.width
        visible: Brightness.keyboard.available
        iconClickable: true
        icon: Brightness.keyboard.level > 0 ? Icons.keyboard : Icons.keyboardOff
        iconColor: Brightness.keyboard.level > 0 ? Theme.foreground : Theme.muted
        iconTooltip: Brightness.keyboard.level > 0 ? I18n.t("backlight.keyboardOff") : I18n.t("backlight.keyboardOn")
        title: I18n.t("backlight.keyboard")
        value: Brightness.keyboard.level
        levels: Brightness.keyboard.levels
        onIconClicked: Brightness.keyboard.toggle()
        onMoved: value => Brightness.keyboard.setLevel(value)
    }

    Item {
        width: parent.width
        height: Theme.px(4)
    }

    SystemCard {
        width: parent.width
    }

    Item {
        width: parent.width
        height: Theme.px(30)

        Row {
            id: leftButtons
            anchors {
                left: parent.left
                verticalCenter: parent.verticalCenter
            }
            spacing: Theme.px(2)

            IconButton {
                icon: Icons.camera
                iconColor: Theme.muted
                tooltip: I18n.t("capture.title")
                onClicked: Capture.open()
            }

            IconButton {
                id: settingsButton
                icon: Icons.settings
                iconColor: Panels.settingsMenuOpen ? Theme.accent : Theme.muted
                tooltip: I18n.t("settings.title")
                Component.onCompleted: Panels.settingsButton = settingsButton
                onClicked: Panels.settingsMenuOpen = !Panels.settingsMenuOpen
            }
        }

        // The user's name, beside locking and powering off, as GNOME's quick settings have it; a click opens
        // the user's settings as a page of their own, as Wi-Fi's, so the way there crosses no other category.
        Rectangle {
            id: userButton
            anchors {
                right: rightButtons.left
                rightMargin: Theme.px(2)
                verticalCenter: parent.verticalCenter
            }
            width: Math.min(userIcon.implicitWidth + Theme.px(6) + userName.implicitWidth + Theme.px(16), Math.max(0, rightButtons.x - leftButtons.width - Theme.px(8)))
            height: Theme.px(30)
            radius: Theme.radius
            visible: width > Theme.px(40)
            color: userArea.containsMouse ? Theme.surfaceHover : "transparent"

            Row {
                anchors {
                    left: parent.left
                    leftMargin: Theme.px(8)
                    verticalCenter: parent.verticalCenter
                }
                spacing: Theme.px(6)

                Icon {
                    id: userIcon
                    anchors.verticalCenter: parent.verticalCenter
                    text: Icons.account
                    color: Theme.muted
                }

                Label {
                    id: userName
                    anchors.verticalCenter: parent.verticalCenter
                    width: userButton.width - Theme.px(16) - userIcon.implicitWidth - Theme.px(6)
                    text: UserAccount.name
                    color: Theme.muted
                    elide: Text.ElideRight
                }
            }

            MouseArea {
                id: userArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Panels.actionCenterPage = "user"
            }
        }

        Row {
            id: rightButtons
            anchors {
                right: parent.right
                verticalCenter: parent.verticalCenter
            }
            spacing: Theme.px(2)

            IconButton {
                icon: Icons.lock
                iconColor: Theme.muted
                tooltip: I18n.t("session.lock")
                onClicked: Session.runById("lock")
            }

            IconButton {
                icon: Icons.power
                iconColor: Theme.muted
                tooltip: I18n.t("power.pageTooltip")
                onClicked: Panels.actionCenterPage = "power"
            }
        }
    }
}
