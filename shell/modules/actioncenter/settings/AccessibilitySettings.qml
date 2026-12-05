import QtQuick
import qs.config
import qs.components
import qs.services

// Accessibility: the size of text and of the pointer, then the magnifier, on or off, and how much it
// magnifies; its keybindings are in the shortcut list. A new text size restarts the shell.
Column {
    id: root

    // The settings menu, which shows the choices.
    property Item menu: null

    spacing: Theme.px(2)

    SectionTitle {
        text: I18n.t("accessibility.sizes")
    }

    ChoiceRow {
        width: root.width
        menu: root.menu
        title: I18n.t("accessibility.text")
        note: I18n.t("accessibility.textNote")
        valueText: I18n.t(`accessibility.text.${String(Settings.textScale).replace(".", "_")}`)
        options: [1, 1.25, 1.5].map(scale => ({
                    value: scale,
                    label: I18n.t(`accessibility.text.${String(scale).replace(".", "_")}`)
                }))
        current: Settings.textScale
        onSelected: value => Settings.set("textScale", value === 1 ? undefined : value)
    }

    ChoiceRow {
        width: root.width
        menu: root.menu
        title: I18n.t("accessibility.pointer")
        valueText: I18n.t(`accessibility.pointer.${Settings.cursorSize}`)
        options: [24, 32, 48, 64].map(size => ({
                    value: size,
                    label: I18n.t(`accessibility.pointer.${size}`)
                }))
        current: Settings.cursorSize
        onSelected: value => Settings.set("cursorSize", value === 24 ? undefined : value)
    }

    SectionTitle {
        topPadding: Theme.px(8)
        text: I18n.t("accessibility.magnifier")
    }

    ItemRow {
        width: root.width
        icon: Icons.accessibility
        iconColor: Settings.magnifier ? Theme.accent : Theme.muted
        title: I18n.t("accessibility.magnifierOn")
        onClicked: Accessibility.toggleMagnifier()

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: Settings.magnifier
            onToggled: Accessibility.toggleMagnifier()
        }
    }

    ChoiceRow {
        width: root.width
        menu: root.menu
        title: I18n.t("accessibility.zoom")
        valueText: `${Settings.magnifierFactor.toLocaleString(I18n.locale, "f", Settings.magnifierFactor % 1 ? 1 : 0)}×`
        options: Accessibility.factors.map(factor => ({
                    value: factor,
                    label: `${factor.toLocaleString(I18n.locale, "f", factor % 1 ? 1 : 0)}×`
                }))
        current: Settings.magnifierFactor
        onSelected: value => Settings.set("magnifierFactor", value === 2 ? undefined : value)
    }
}
