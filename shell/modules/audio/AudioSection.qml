import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services

// Volume of the output or the microphone. The arrow unfolds the devices to switch to and the volume of
// each application below it.
Expandable {
    id: root

    property bool isMicrophone: false
    readonly property var devices: isMicrophone ? Audio.sources : Audio.sinks
    readonly property var streams: isMicrophone ? Audio.recordingStreams : Audio.playbackStreams
    readonly property var choices: isMicrophone ? Audio.inputChoices : Audio.outputChoices
    readonly property string chosen: isMicrophone ? Audio.chosenInput : Audio.chosenOutput
    readonly property string current: isMicrophone ? Audio.currentInput : Audio.currentOutput

    // The failure of a change is told until the list is folded.
    onExpandedChanged: {
        if (!expanded)
            Audio.changeFailed = false;
    }

    // Full data for the listed nodes is needed only while the list is open.
    PwObjectTracker {
        objects: root.expanded ? [...root.devices, ...root.streams] : []
    }

    header: VolumeRow {
        width: root.width
        node: root.isMicrophone ? Audio.source : Audio.sink
        // While a change of profile is under way, the device chosen rather than one standing in for it.
        pendingTitle: root.chosen !== root.current ? Audio.choiceName(root.chosen) : ""
        emptyTitle: root.isMicrophone ? I18n.t("audio.noMicrophone") : I18n.t("audio.noOutput")
        isMicrophone: root.isMicrophone
        showChevron: true
        chevronIcon: root.expanded ? Icons.chevronUp : Icons.chevronDown
        onChevronClicked: root.expanded = !root.expanded
    }

    Column {
        width: root.contentWidth
        spacing: Theme.px(2)

        // A built-in card's ports in the same place whichever profile plays.
        Repeater {
            model: ScriptModel {
                // Rows stay as they are while the lists are read again, on every change of volume too.
                objectProp: "key"
                values: root.choices
            }

            ListRow {
                required property var modelData
                width: parent.width
                text: root.choices.find(c => c.key === modelData.key)?.name ?? modelData.name
                selected: modelData.key === root.chosen
                onClicked: root.isMicrophone ? Audio.selectInput(modelData.key) : Audio.selectOutput(modelData.key)
            }
        }

        ErrorBanner {
            width: parent.width
            text: !root.isMicrophone && Audio.changeFailed ? I18n.t("audio.changeFailed") : ""
        }

        SectionTitle {
            topPadding: Theme.px(8)
            leftPadding: Theme.px(4)
            text: I18n.t("section.applications")
        }

        EmptyState {
            visible: root.streams.length === 0
            width: parent.width
            text: I18n.t("audio.noStreams")
        }

        Repeater {
            model: ScriptModel {
                values: root.streams
            }

            VolumeRow {
                required property var modelData
                width: parent.width
                node: modelData
                isMicrophone: root.isMicrophone
            }
        }
    }
}
