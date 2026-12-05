import QtQuick
import qs.config
import qs.components
import qs.services

// Sound: the output's balance between left and right, and volume above 100%, as GNOME's over-amplification.
// The balance is the current output's own, as PipeWire keeps it for each device. Below, the system sounds, each
// on or off; a setting at its default is left out of settings.json.
Column {
    id: root

    spacing: Theme.px(2)

    SliderRow {
        width: root.width
        visible: Audio.sink !== null
        active: Audio.ready
        icon: Icons.volume(1, false)
        iconColor: Theme.muted
        title: I18n.t("sound.balance")
        reserveTrailing: false
        value: (Audio.balanceOf(Audio.sink) + 1) / 2
        valueText: {
            const balance = Math.round(Audio.balanceOf(Audio.sink) * 100);
            return balance === 0 ? I18n.t("sound.centre") : I18n.t(balance < 0 ? "sound.left" : "sound.right", {
                percent: Math.abs(balance)
            });
        }
        // Close to the middle it settles on even, so the centre is easy to find again.
        onMoved: value => {
            const balance = value * 2 - 1;
            Audio.setBalance(Audio.sink, Math.abs(balance) < 0.05 ? 0 : balance);
        }
    }

    Label {
        width: root.width
        leftPadding: Theme.px(4)
        bottomPadding: Theme.px(6)
        visible: Audio.sink !== null
        text: Audio.sink ? Audio.displayName(Audio.sink) : ""
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        elide: Text.ElideRight
    }

    ItemRow {
        width: root.width
        title: I18n.t("sound.overAmplification")
        subtitle: I18n.t("sound.overAmplificationNote")
        onClicked: Settings.set("overAmplification", Settings.overAmplification ? undefined : true)

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: Settings.overAmplification
            onToggled: Settings.set("overAmplification", Settings.overAmplification ? undefined : true)
        }
    }

    SectionTitle {
        topPadding: Theme.px(8)
        text: I18n.t("sound.systemSounds")
    }

    Repeater {
        model: Settings.soundEvents

        ItemRow {
            id: soundRow

            required property string modelData

            function toggle() {
                const on = !Settings.sounds[modelData];
                Settings.setIn("sounds", modelData, on === !Settings.soundsOffByDefault.includes(modelData) ? undefined : on);
            }

            width: root.width
            title: I18n.t(`sound.event.${modelData}`)
            onClicked: toggle()

            trailing: Switch {
                anchors.verticalCenter: parent.verticalCenter
                checked: Settings.sounds[soundRow.modelData]
                onToggled: soundRow.toggle()
            }
        }
    }
}
