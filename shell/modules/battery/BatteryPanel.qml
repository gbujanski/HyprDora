import QtQuick
import Quickshell.Services.UPower
import qs.config
import qs.components
import qs.services

// Battery state, power profiles and the charge limit under the battery icon, and under the power profile icon.
// Without a battery, as on a desktop, it holds the profiles alone; the limit only where the battery has one.
BarPanel {
    name: "battery"

    content: Component {
        Column {
            id: content

            spacing: Theme.px(12)

            Component.onCompleted: Power.readChargeLimit()

            Row {
                width: parent.width
                visible: Power.hasBattery
                spacing: Theme.px(12)

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Icons.battery(Power.level, !UPower.onBattery)
                    font.pixelSize: Theme.iconSizeHero
                    color: UPower.onBattery && Power.level <= Settings.batteryCritical ? Theme.error : UPower.onBattery && Power.level <= Settings.batteryLow ? Theme.warning : Theme.foreground
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Theme.px(46)
                    spacing: Theme.px(2)

                    Title {
                        text: `${Math.round(Power.level * 100)}%`
                    }

                    Label {
                        width: parent.width
                        text: Power.summary
                        wrapMode: Text.WordWrap
                    }

                    Label {
                        width: parent.width
                        visible: text !== ""
                        text: Power.details
                        color: Theme.muted
                        font.pixelSize: Theme.fontSizeSmall
                        wrapMode: Text.WordWrap
                    }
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

            SwitchRow {
                width: parent.width
                visible: Power.chargeLimitSupported
                title: I18n.t("battery.chargeLimit", {
                    percent: Power.chargeLimitEnd
                })
                checked: Power.chargeLimitEnabled
                onToggled: Power.setChargeLimit(!Power.chargeLimitEnabled)
            }
        }
    }
}
