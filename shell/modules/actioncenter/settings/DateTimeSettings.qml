import QtQuick
import qs.config
import qs.components
import qs.services

// Date and time: the automatic time zone, which says what goes where, and while the location is off, that it
// waits for it; the time zone, with Change unfolding a search of all zones while the location does not set it; the time from the network, and
// while it is off, the date and time to set by hand; then the clock's format and the first day of the week.
// Those two show the language's own until another is chosen; choosing the language's own again leaves the
// setting out, so it follows a change of language.
Column {
    id: root

    property bool choosingZone: false
    property date day: new Date()
    property int minutes: 0
    readonly property var matchingZones: {
        const query = zoneSearch.text.trim().toLowerCase().replace(/ /g, "_");
        return DateTime.zones.filter(zone => query === "" || zone.toLowerCase().includes(query)).slice(0, 200);
    }

    spacing: Theme.px(2)

    Component.onCompleted: {
        DateTime.refresh();
        const now = new Date();
        day = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        minutes = now.getHours() * 60 + now.getMinutes();
    }

    SwitchRow {
        width: root.width
        icon: Icons.location
        iconColor: Theme.muted
        title: I18n.t("dateTime.automatic")
        subtitle: Location.automaticTimezone ? I18n.t("dateTime.automaticOn") : ""
        paused: !Location.enabled
        checked: Settings.automaticTimezone
        onToggled: {
            root.choosingZone = false;
            Location.setAutomaticTimezone(!Settings.automaticTimezone);
        }
    }

    // What turning it on sends, and where, before it is turned on.
    Label {
        width: root.width
        visible: !Settings.automaticTimezone
        leftPadding: Theme.px(8)
        rightPadding: Theme.px(8)
        bottomPadding: Theme.px(4)
        text: I18n.t("dateTime.automaticNote")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    LocationOffNote {
        width: root.width
    }

    ItemRow {
        width: root.width
        icon: Icons.place
        iconColor: Theme.muted
        title: I18n.t("dateTime.timezone")
        subtitle: DateTime.timezone ? `${DateTime.zoneName(DateTime.timezone)} · ${DateTime.utcOffset()}` : ""
        interactive: false

        trailing: TextButton {
            anchors.verticalCenter: parent.verticalCenter
            visible: !root.choosingZone && !Location.automaticTimezone
            text: I18n.t("dateTime.change")
            onClicked: {
                root.choosingZone = true;
                DateTime.loadZones();
                zoneSearch.clear();
                zoneSearch.focusInput();
            }
        }
    }

    Column {
        width: root.width
        visible: root.choosingZone
        spacing: Theme.px(4)

        TextField {
            id: zoneSearch
            width: parent.width
            placeholder: I18n.t("dateTime.findZone")
            onCancelled: root.choosingZone = false
            onAccepted: {
                if (root.matchingZones.length > 0) {
                    DateTime.setTimezone(root.matchingZones[0]);
                    root.choosingZone = false;
                }
            }
        }

        ScrollArea {
            id: zoneList
            width: parent.width
            height: Math.min(zoneColumn.implicitHeight, Theme.px(240))
            contentHeight: zoneColumn.implicitHeight

            Column {
                id: zoneColumn
                width: zoneList.usableWidth

                Repeater {
                    model: root.choosingZone ? root.matchingZones : []

                    ListRow {
                        required property string modelData

                        width: zoneColumn.width
                        text: DateTime.zoneName(modelData)
                        selected: modelData === DateTime.timezone
                        onClicked: {
                            DateTime.setTimezone(modelData);
                            root.choosingZone = false;
                        }
                    }
                }
            }
        }

        ActionRow {
            TextButton {
                text: I18n.t("common.cancel")
                onClicked: root.choosingZone = false
            }
        }
    }

    ItemRow {
        width: root.width
        visible: DateTime.canNtp
        icon: Icons.clock
        iconColor: Theme.muted
        title: I18n.t("dateTime.ntp")
        subtitle: DateTime.ntp && !DateTime.ntpSynchronized ? I18n.t("dateTime.notSynchronized") : ""
        onClicked: DateTime.setNtp(!DateTime.ntp)

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: DateTime.ntp
            onToggled: DateTime.setNtp(!DateTime.ntp)
        }
    }

    // Set by hand while the time does not come from the network.
    Row {
        anchors.right: parent.right
        visible: !DateTime.ntp
        spacing: Theme.px(8)
        topPadding: Theme.px(2)
        bottomPadding: Theme.px(4)

        DateField {
            anchors.verticalCenter: parent.verticalCenter
            date: root.day
            onEdited: value => root.day = value
        }

        TimeField {
            anchors.verticalCenter: parent.verticalCenter
            minutes: root.minutes
            onEdited: value => root.minutes = value
        }

        TextButton {
            anchors.verticalCenter: parent.verticalCenter
            primary: true
            text: I18n.t("dateTime.set")
            onClicked: DateTime.setTime(root.day, root.minutes)
        }
    }

    ErrorBanner {
        width: root.width
        text: DateTime.error
    }

    SectionTitle {
        topPadding: Theme.px(8)
        text: I18n.t("dateTime.format")
    }

    Dropdown {
        width: root.width
        title: I18n.t("dateTime.clock")
        valueText: I18n.t(`dateTime.clock.${I18n.hours12 ? "12" : "24"}`)
        options: ["24", "12"].map(value => ({
                    value: value,
                    label: I18n.t(`dateTime.clock.${value}`)
                }))
        currentValue: I18n.hours12 ? "12" : "24"
        onSelected: value => Settings.set("timeFormat", (value === "12") === I18n.languageHours12 ? undefined : value)
    }

    Dropdown {
        width: root.width
        title: I18n.t("dateTime.weekStart")
        valueText: I18n.t(`dateTime.weekStart.${I18n.firstDayOfWeek === 0 ? "sunday" : "monday"}`)
        options: ["monday", "sunday"].map(value => ({
                    value: value,
                    label: I18n.t(`dateTime.weekStart.${value}`)
                }))
        currentValue: I18n.firstDayOfWeek === 0 ? "sunday" : "monday"
        onSelected: value => Settings.set("weekStart", (value === "sunday") === (I18n.languageFirstDayOfWeek === 0) ? undefined : value)
    }
}
