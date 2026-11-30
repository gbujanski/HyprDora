import QtQuick
import qs.config
import qs.components
import qs.services

// Times after which the screen dims, locks and the computer suspends; on a laptop the same on battery and
// on mains power, or each its own, as a switch chooses. Then the keyboard's light: off with the dimmed
// screen, or on its own after a time. On a laptop, what closing the lid does: on battery, on mains power and
// with an external monitor connected. Hovering a row opens its choices beside it.
Column {
    id: root

    // The settings menu, which shows the choices.
    property Item menu: null

    readonly property var steps: [0, 60, 120, 180, 240, 300, 600, 900, 1800, 3600]
    readonly property var keyboardSteps: [5, 10, 30, 60, 300, 0]
    // Which sets of times show: one for both, or one for each, under titles that say which; a computer
    // without a battery has only mains power, with no title.
    readonly property var sections: !Power.hasBattery ? [
        {
            ac: true,
            title: ""
        }
    ] : Settings.idleSeparate ? [
        {
            ac: false,
            title: I18n.t("idle.onBattery")
        },
        {
            ac: true,
            title: I18n.t("idle.onMains")
        }
    ] : [
        {
            ac: false,
            title: I18n.t("idle.onBoth")
        }
    ]

    /**
     * Returns the label for a time.
     * @param {int} seconds  time in seconds, 0 for off
     * @returns {string}
     */
    function label(seconds) {
        if (seconds === 0)
            return I18n.t("idle.never");
        return seconds % 60 === 0 ? I18n.t("idle.minutes", {
            count: seconds / 60
        }) : I18n.t("idle.seconds", {
            count: seconds
        });
    }

    /**
     * Returns the choices for a step, keeping a value set outside the list.
     * @param {array} list  the usual choices in seconds
     * @param {int} current  current value in seconds
     * @returns {array} [{ value, label }]
     */
    function options(list, current) {
        const values = list.includes(current) ? list : [...list, current].sort((a, b) => a - b);
        return values.map(seconds => ({
                    value: seconds,
                    label: label(seconds)
                }));
    }

    /**
     * Sets one step, on battery (and on both while they share their times) or on mains power alone.
     * @param {bool} ac  mains power's own time
     * @param {string} key  "dim", "lock" or "suspend"
     * @param {int} seconds  new time
     */
    function setStep(ac, key, seconds) {
        if (!ac) {
            Settings.setIn("idle", key, seconds);
            return;
        }
        Settings.setIn("idle", "ac", Object.assign({}, Settings.overrides.idle?.ac ?? {}, {
            [key]: seconds
        }));
    }

    // A setting with a switch.
    component SwitchRow: ItemRow {
        id: switchRow

        property bool checked: false

        signal toggle

        width: root.width
        onClicked: toggle()

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: switchRow.checked
            onToggled: switchRow.toggle()
        }
    }

    spacing: 2

    SwitchRow {
        visible: Power.hasBattery
        title: I18n.t("idle.same")
        checked: !Settings.idleSeparate
        onToggle: Settings.setIn("idle", "separate", Settings.idleSeparate ? false : undefined)
    }

    Repeater {
        model: root.sections

        Column {
            id: section

            required property var modelData

            width: root.width
            spacing: 2

            SectionTitle {
                visible: section.modelData.title !== ""
                topPadding: 8
                text: section.modelData.title
            }

            Repeater {
                model: [
                    {
                        key: "dim",
                        value: section.modelData.ac ? Settings.idleAcDim : Settings.idleDim
                    },
                    {
                        key: "lock",
                        value: section.modelData.ac ? Settings.idleAcLock : Settings.idleLock
                    },
                    {
                        key: "suspend",
                        value: section.modelData.ac ? Settings.idleAcSuspend : Settings.idleSuspend
                    }
                ]

                ChoiceRow {
                    required property var modelData

                    width: root.width
                    menu: root.menu
                    title: I18n.t(`idle.${modelData.key}`)
                    valueText: root.label(modelData.value)
                    options: root.options(root.steps, modelData.value)
                    current: modelData.value
                    onSelected: value => root.setStep(section.modelData.ac, modelData.key, value)
                }
            }
        }
    }

    Column {
        width: root.width
        visible: Brightness.keyboard.available
        spacing: 2

        SectionTitle {
            topPadding: 8
            text: I18n.t("idle.keyboard")
        }

        SwitchRow {
            title: I18n.t("idle.keyboardWithScreen")
            subtitle: I18n.t("idle.keyboardWithScreenNote")
            checked: Settings.idleKeyboardWithScreen
            onToggle: Settings.setIn("idle", "keyboardWithScreen", Settings.idleKeyboardWithScreen ? false : undefined)
        }

        ChoiceRow {
            width: root.width
            visible: !Settings.idleKeyboardWithScreen
            menu: root.menu
            title: I18n.t("idle.keyboardOff")
            valueText: root.label(Settings.idleKeyboardOff)
            options: root.options(root.keyboardSteps, Settings.idleKeyboardOff)
            current: Settings.idleKeyboardOff
            onSelected: value => Settings.setIn("idle", "keyboardOff", value)
        }
    }

    // What closing the lid does, from logind; a change asks for the administrator's password.
    Column {
        width: root.width
        visible: Power.hasBattery
        spacing: 2

        Component.onCompleted: Lid.refresh()

        SectionTitle {
            topPadding: 8
            text: I18n.t("lid.title")
        }

        Repeater {
            model: ["battery", "power", "docked"]

            ChoiceRow {
                required property string modelData
                readonly property string action: modelData === "battery" ? Lid.battery : modelData === "power" ? Lid.power || Lid.battery : Lid.docked

                width: root.width
                menu: root.menu
                title: I18n.t(`lid.${modelData}`)
                valueText: I18n.t(`lid.action.${action}`)
                options: Lid.actions.map(value => ({
                            value: value,
                            label: I18n.t(`lid.action.${value}`)
                        }))
                current: action
                onSelected: value => Lid.set(modelData, value)
            }
        }

        ErrorBanner {
            width: root.width
            text: Lid.error
        }
    }
}
