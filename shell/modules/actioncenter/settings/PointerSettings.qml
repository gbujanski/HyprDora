import QtQuick
import qs.config
import qs.components
import qs.services

// Pointer speed for the mouse and the touchpad, the mouse's buttons, acceleration and scrolling, a middle
// click's paste, then the touchpad's own settings when there is one: its scrolling direction and speed,
// tapping, and whether it is off while typing.
Column {
    id: root

    // The settings menu, which shows the choices.
    property Item menu: null

    readonly property var scrollOptions: Settings.scrollSpeeds.map(speed => ({
                value: speed,
                label: I18n.t(`pointer.scroll.${String(speed).replace(".", "_")}`)
            }))

    spacing: 2

    // A setting with a switch, the whole row toggling it.
    component SwitchRow: ItemRow {
        id: switchRow

        property bool checked: false

        signal toggled

        width: root.width
        onClicked: switchRow.toggled()

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: switchRow.checked
            onToggled: switchRow.toggled()
        }
    }

    SectionTitle {
        text: I18n.t("pointer.speed")
    }

    // The slider runs from 0 to 1; the setting from -1 to 1, 0 being the default in the middle.
    SliderRow {
        width: parent.width
        icon: Icons.mouse
        title: I18n.t("pointer.speedTitle")
        value: (Input.pointerSpeed + 1) / 2
        valueText: Input.pointerSpeed === 0 ? I18n.t("pointer.default") : `${Input.pointerSpeed > 0 ? "+" : ""}${Math.round(Input.pointerSpeed * 100)}%`
        reserveTrailing: false
        onMoved: value => Input.setPointerSpeed(value * 2 - 1)
    }

    SectionTitle {
        topPadding: 6
        text: I18n.t("pointer.mouse")
    }

    SwitchRow {
        title: I18n.t("pointer.leftHanded")
        checked: Settings.leftHanded
        onToggled: Input.setOption("leftHanded", !Settings.leftHanded, false)
    }

    ChoiceRow {
        width: root.width
        menu: root.menu
        title: I18n.t("pointer.acceleration")
        note: I18n.t("pointer.accelerationNote")
        valueText: I18n.t(`pointer.acceleration.${Settings.pointerAcceleration}`)
        options: ["adaptive", "flat"].map(value => ({
                    value: value,
                    label: I18n.t(`pointer.acceleration.${value}`)
                }))
        current: Settings.pointerAcceleration
        onSelected: value => Input.setOption("pointerAcceleration", value, "adaptive")
    }

    ChoiceRow {
        width: root.width
        menu: root.menu
        title: I18n.t("pointer.mouseScroll")
        valueText: I18n.t(`pointer.scroll.${String(Settings.mouseScrollSpeed).replace(".", "_")}`)
        options: root.scrollOptions
        current: Settings.mouseScrollSpeed
        onSelected: value => Input.setOption("mouseScrollSpeed", value, 1)
    }

    SwitchRow {
        title: I18n.t("pointer.middleClickPaste")
        checked: Settings.middleClickPaste
        onToggled: Input.setOption("middleClickPaste", !Settings.middleClickPaste, true)
    }

    Column {
        width: parent.width
        spacing: 2
        visible: Input.touchpadPresent

        SectionTitle {
            topPadding: 6
            text: I18n.t("touchpad.title")
        }

        ChoiceRow {
            width: root.width
            menu: root.menu
            title: I18n.t("touchpad.direction")
            note: I18n.t("touchpad.directionNote")
            valueText: I18n.t(Input.naturalScroll ? "touchpad.natural" : "touchpad.traditional")
            options: ["natural", "traditional"].map(value => ({
                        value: value,
                        label: I18n.t(`touchpad.${value}`)
                    }))
            current: Input.naturalScroll ? "natural" : "traditional"
            onSelected: value => Input.setNaturalScroll(value === "natural")
        }

        ChoiceRow {
            width: root.width
            menu: root.menu
            title: I18n.t("touchpad.scrollSpeed")
            valueText: I18n.t(`pointer.scroll.${String(Settings.touchpadScrollSpeed).replace(".", "_")}`)
            options: root.scrollOptions
            current: Settings.touchpadScrollSpeed
            onSelected: value => Input.setOption("touchpadScrollSpeed", value, 1)
        }

        SwitchRow {
            title: I18n.t("touchpad.enabled")
            checked: Settings.touchpadEnabled
            onToggled: Input.setOption("touchpadEnabled", !Settings.touchpadEnabled, true)
        }

        SwitchRow {
            title: I18n.t("touchpad.offWithMouse")
            checked: Settings.touchpadOffWithMouse
            onToggled: Input.setOption("touchpadOffWithMouse", !Settings.touchpadOffWithMouse, false)
        }

        SwitchRow {
            title: I18n.t("touchpad.tapToClick")
            checked: Input.tapToClick
            onToggled: Input.setTapToClick(!Input.tapToClick)
        }

        SwitchRow {
            title: I18n.t("touchpad.offWhileTyping")
            checked: Settings.touchpadOffWhileTyping
            onToggled: Input.setOption("touchpadOffWhileTyping", !Settings.touchpadOffWhileTyping, true)
        }
    }
}
