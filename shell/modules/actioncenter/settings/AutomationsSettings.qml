import QtQuick
import qs.config
import qs.components
import qs.services

// Automations: a switch for each, with its options shown while it is on. Times are typed or picked; days
// toggle with a click.
Column {
    id: root

    // The settings menu, which shows the choice of VPN connection.
    property Item menu: null

    readonly property var dayKeys: ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    spacing: Theme.px(4)

    Component.onCompleted: Automations.refreshNetworks()

    // Title row with a switch.
    component Toggle: Item {
        id: toggle

        property string title
        property string name
        readonly property bool on: Automations.rule(name).enabled

        width: root.width
        height: Theme.px(34)

        Label {
            anchors {
                left: parent.left
                right: toggleSwitch.left
                leftMargin: Theme.px(8)
                rightMargin: Theme.px(8)
                verticalCenter: parent.verticalCenter
            }
            text: toggle.title
            elide: Text.ElideRight
        }

        Switch {
            id: toggleSwitch
            anchors {
                right: parent.right
                rightMargin: Theme.px(6)
                verticalCenter: parent.verticalCenter
            }
            checked: toggle.on
            onToggled: Automations.update(toggle.name, {
                enabled: !toggle.on
            })
        }
    }

    // A schedule's start or end, with its label.
    component ScheduleTime: Row {
        id: field

        property string label
        property string name
        property string key

        spacing: Theme.px(6)

        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: field.label
            color: Theme.muted
            font.pixelSize: Theme.fontSizeSmall
        }

        TimeField {
            anchors.verticalCenter: parent.verticalCenter
            minutes: Automations.rule(field.name)[field.key]
            onEdited: value => Automations.update(field.name, {
                    [field.key]: value
                })
        }
    }

    // Hours and days of a schedule.
    component Schedule: Column {
        id: schedule

        property string name
        readonly property var days: Automations.rule(name).days ?? []

        width: root.width
        leftPadding: Theme.px(8)
        bottomPadding: Theme.px(6)
        spacing: Theme.px(4)

        Row {
            spacing: Theme.px(14)

            ScheduleTime {
                label: I18n.t("automations.from")
                name: schedule.name
                key: "from"
            }

            ScheduleTime {
                label: I18n.t("automations.to")
                name: schedule.name
                key: "to"
            }
        }

        Row {
            spacing: Theme.px(4)

            Repeater {
                model: 7

                Rectangle {
                    id: day

                    required property int index
                    readonly property int number: index + 1
                    readonly property bool chosen: schedule.days.includes(number)

                    width: Theme.px(36)
                    height: Theme.px(26)
                    radius: Theme.radius
                    color: chosen ? Theme.accent : dayArea.containsMouse ? Theme.surfaceHover : Theme.surface

                    Label {
                        anchors.centerIn: parent
                        text: I18n.t(`automations.day.${root.dayKeys[day.index]}`)
                        color: day.chosen ? Theme.accentText : Theme.foreground
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: day.chosen ? Font.Medium : Font.Normal
                    }

                    MouseArea {
                        id: dayArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Automations.update(schedule.name, {
                            days: day.chosen ? schedule.days.filter(d => d !== day.number) : [...schedule.days, day.number].sort()
                        })
                    }
                }
            }
        }
    }

    Repeater {
        model: [
            {
                name: "dnd",
                title: I18n.t("automations.dnd")
            },
            {
                name: "coffee",
                title: I18n.t("automations.coffee")
            },
            {
                name: "mute",
                title: I18n.t("automations.mute")
            }
        ]

        Column {
            required property var modelData

            width: root.width

            Toggle {
                name: parent.modelData.name
                title: parent.modelData.title
            }

            Schedule {
                visible: Automations.rule(parent.modelData.name).enabled
                name: parent.modelData.name
            }
        }
    }

    Toggle {
        name: "headphones"
        title: I18n.t("automations.headphones")
    }

    // Only with a VPN to connect.
    Column {
        id: vpnRule

        readonly property var r: Automations.rule("vpn")
        readonly property var target: Vpn.connections.find(c => c.uuid === r.connection) ?? Vpn.connections[0] ?? null

        width: root.width
        visible: Vpn.connections.length > 0

        Toggle {
            name: "vpn"
            title: I18n.t("automations.vpn")
        }

        Column {
            width: parent.width
            visible: vpnRule.r.enabled
            leftPadding: Theme.px(8)
            bottomPadding: Theme.px(6)
            spacing: Theme.px(2)

            // The VPN to connect; with more than one, hovering opens the choice.
            ChoiceRow {
                width: parent.width - Theme.px(8)
                compact: true
                menu: root.menu
                title: I18n.t("automations.vpnConnection")
                valueText: vpnRule.target?.name ?? ""
                options: Vpn.connections.length < 2 ? [] : Vpn.connections.map(c => ({
                            value: c.uuid,
                            label: c.name
                        }))
                current: vpnRule.target?.uuid ?? null
                onSelected: uuid => Automations.update("vpn", {
                        connection: uuid
                    })
            }

            Label {
                leftPadding: Theme.px(6)
                topPadding: Theme.px(4)
                bottomPadding: Theme.px(2)
                text: I18n.t("automations.vpnOffNetworks")
                color: Theme.muted
                font.pixelSize: Theme.fontSizeSmall
            }

            Repeater {
                model: Automations.savedNetworks

                ListRow {
                    required property var modelData
                    readonly property var chosen: vpnRule.r.offNetworks ?? []

                    width: vpnRule.width - Theme.px(8)
                    text: modelData.name
                    selected: chosen.includes(modelData.ssid)
                    onClicked: Automations.update("vpn", {
                        offNetworks: selected ? chosen.filter(s => s !== modelData.ssid) : [...chosen, modelData.ssid]
                    })
                }
            }
        }
    }
}
