import QtQuick
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services

// One PipeWire node's volume: the icon mutes it, and the arrow on the right, when shown, unfolds more. The
// slider spans the node's limit, up to 150% for an output with over-amplification.
SliderRow {
    id: root

    property PwNode node: null
    property string emptyTitle: I18n.t("audio.noDevice")
    property bool isMicrophone: false
    property bool showChevron: false
    property string chevronIcon: Icons.chevronRight

    // The device chosen, while the node is one standing in for it a moment: its name, and the slider held still.
    property string pendingTitle: ""
    readonly property bool pending: pendingTitle !== ""

    signal chevronClicked

    readonly property bool available: node?.audio !== undefined && node?.audio !== null
    readonly property bool muted: !pending && (node?.audio?.muted ?? false)
    readonly property real volume: Audio.levelOf(node)
    readonly property real limit: Audio.limitOf(node)

    // Not dimmed for the moment a change takes; what is moved then goes nowhere, as the node only stands in.
    active: available || pending
    // An application's row has no arrow and takes the whole width.
    reserveTrailing: showChevron
    iconClickable: true
    icon: isMicrophone ? Icons.microphone(muted) : Icons.volume(value * limit, muted)
    iconColor: muted ? Theme.muted : Theme.foreground
    iconTooltip: muted ? I18n.t("audio.unmute") : I18n.t("audio.mute")
    title: pending ? pendingTitle : available ? Audio.displayName(node) : emptyTitle
    titleColor: available || pending ? Theme.foreground : Theme.muted
    valueText: !available || pending ? "" : muted ? I18n.t("audio.muted") : `${Math.round(volume * 100)}%`
    onIconClicked: {
        if (!pending)
            Audio.toggleNodeMute(node);
    }
    onMoved: value => {
        if (!pending)
            Audio.setNodeVolume(node, value * limit);
    }

    Binding on value {
        when: !root.pending
        value: root.volume / root.limit
        restoreMode: Binding.RestoreNone
    }

    trailing: IconButton {
        visible: root.showChevron
        icon: root.chevronIcon
        iconColor: Theme.muted
        tooltip: I18n.t("audio.devicesAndApps")
        onClicked: root.chevronClicked()
    }
}
