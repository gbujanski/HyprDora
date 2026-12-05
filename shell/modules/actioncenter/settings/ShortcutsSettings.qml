import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.components
import qs.services

// Keyboard shortcuts and touchpad gestures, in their groups, as the cheat sheet shows them. The user's own
// shortcuts, to an application or a command, come first, as the ones most often changed, with a bin each.
// A click on a default's keys records new ones, and a default changed or turned off has a button that puts it
// back. What binds.lua sets, and numbered series such as the workspaces, are shown but changed there.
Column {
    id: root

    // A command being added: its name and command typed, before its keys are recorded.
    property bool addingCommand: false

    spacing: Theme.px(2)
    Component.onCompleted: Shortcuts.refresh()
    // A closed panel forgets what was refused.
    Component.onDestruction: {
        Shortcuts.stopRecording();
        Shortcuts.error = "";
    }

    /**
     * Whether a target is the one being recorded.
     * @param {var} target  as in Shortcuts.recording
     * @returns {bool}
     */
    function isRecording(target) {
        const r = Shortcuts.recording;
        return r !== null && r.origin === target.origin && r.index === target.index && r.name === target.name;
    }

    // The combination's keys, or a click to record new ones.
    component KeyChip: Rectangle {
        id: chip

        property string text: ""
        property bool recording: false
        property bool editable: true
        property bool off: false

        signal clicked

        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: chipLabel.implicitWidth + Theme.px(16)
        implicitHeight: Theme.px(24)
        radius: Theme.radius
        color: !editable ? "transparent" : chipArea.containsMouse || recording ? Theme.surfaceHover : Theme.surface
        border.width: recording ? 1 : 0
        border.color: Theme.accent

        Label {
            id: chipLabel
            anchors.centerIn: parent
            text: chip.recording ? I18n.t("shortcuts.press") : chip.text
            color: chip.recording ? Theme.foreground : chip.off ? Theme.dim : Theme.muted
            font.pixelSize: Theme.fontSizeSmall
        }

        MouseArea {
            id: chipArea
            anchors.fill: parent
            enabled: chip.editable
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.clicked()
        }
    }

    // Takes the keys while a combination is recorded; losing the focus ends it.
    Item {
        id: catcher

        readonly property bool active: Shortcuts.recording !== null

        width: 0
        height: 0
        onActiveChanged: {
            if (active)
                forceActiveFocus();
        }
        onActiveFocusChanged: {
            if (!activeFocus)
                Shortcuts.stopRecording();
        }
        Keys.onPressed: event => {
            event.accepted = Shortcuts.press(event);
        }
    }

    // A click anywhere else in the panel while recording cancels it, and does nothing more.
    MouseArea {
        parent: root.Window.contentItem
        anchors.fill: parent
        z: 1000
        visible: Shortcuts.recording !== null
        onPressed: Shortcuts.stopRecording()
    }

    Label {
        width: root.width
        leftPadding: Theme.px(4)
        bottomPadding: Theme.px(4)
        text: I18n.t("shortcuts.note")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    ErrorBanner {
        width: root.width
        text: Shortcuts.error
    }

    Item {
        width: root.width
        height: Theme.px(6)
        visible: Shortcuts.error !== ""
    }

    SectionTitle {
        leftPadding: Theme.px(4)
        text: I18n.t("shortcuts.group.Custom")
    }

    Repeater {
        model: Settings.customShortcuts

        ItemRow {
            id: own

            required property var modelData
            required property int index

            width: root.width
            icon: modelData.app ? "" : Icons.shellCommand
            image: modelData.app ? (DesktopEntries.byId(modelData.app)?.icon || "application-x-executable") : ""
            title: modelData.name
            subtitle: modelData.command ?? ""
            interactive: false

            trailing: [
                KeyChip {
                    text: Shortcuts.label(Shortcuts.bound(own.modelData.keys))
                    recording: root.isRecording({
                        index: own.index
                    })
                    onClicked: Shortcuts.record({
                        index: own.index
                    })
                },
                DeleteButton {
                    anchors.verticalCenter: parent.verticalCenter
                    label: I18n.t("shortcuts.remove")
                    onConfirmed: Shortcuts.removeCustom(own.index)
                }
            ]
        }
    }

    // A new one waiting for its keys.
    ItemRow {
        width: root.width
        visible: Shortcuts.recording?.name !== undefined
        icon: Shortcuts.recording?.app ? "" : Icons.shellCommand
        image: Shortcuts.recording?.app ? (DesktopEntries.byId(Shortcuts.recording.app)?.icon || "application-x-executable") : ""
        title: Shortcuts.recording?.name ?? ""
        interactive: false

        trailing: KeyChip {
            recording: true
        }
    }

    Column {
        width: root.width
        visible: root.addingCommand
        spacing: Theme.px(4)

        TextField {
            id: commandName
            width: parent.width
            placeholder: I18n.t("shortcuts.commandName")
            onAccepted: command.focusInput()
            onCancelled: root.addingCommand = false
        }

        TextField {
            id: command
            width: parent.width
            placeholder: I18n.t("shortcuts.command")
            onAccepted: setKeys.clicked()
            onCancelled: root.addingCommand = false
        }

        Row {
            anchors.right: parent.right
            spacing: Theme.px(6)

            TextButton {
                text: I18n.t("common.cancel")
                onClicked: root.addingCommand = false
            }

            TextButton {
                id: setKeys
                primary: true
                active: command.text.trim() !== ""
                text: I18n.t("shortcuts.setKeys")
                onClicked: {
                    if (!active)
                        return;
                    root.addingCommand = false;
                    Shortcuts.record({
                        name: commandName.text.trim() || command.text.trim(),
                        command: command.text.trim()
                    });
                }
            }
        }
    }

    Row {
        anchors.right: parent.right
        topPadding: Theme.px(4)
        spacing: Theme.px(6)
        visible: !root.addingCommand && !apps.open

        TextButton {
            text: I18n.t("shortcuts.addCommand")
            onClicked: {
                commandName.clear();
                command.clear();
                root.addingCommand = true;
                commandName.focusInput();
            }
        }

        TextButton {
            text: I18n.t("shortcuts.addApp")
            onClicked: apps.unfold()
        }
    }

    AppPicker {
        id: apps
        width: root.width
        onPicked: id => Shortcuts.record({
                name: DesktopEntries.byId(id)?.name ?? id,
                app: id
            })
    }

    Repeater {
        model: Shortcuts.settingsGroups

        Column {
            id: group

            required property var modelData

            width: root.width
            spacing: 0

            SectionTitle {
                leftPadding: Theme.px(4)
                topPadding: Theme.px(8)
                text: group.modelData.title
            }

            Repeater {
                model: group.modelData.rows

                Item {
                    id: shortcut

                    required property var modelData
                    readonly property var changed: modelData.combos.filter(c => Settings.shortcutChanges[c.origin] !== undefined)

                    width: root.width
                    height: Theme.px(30)

                    Label {
                        anchors {
                            left: parent.left
                            right: combos.left
                            leftMargin: Theme.px(4)
                            rightMargin: Theme.px(8)
                            verticalCenter: parent.verticalCenter
                        }
                        text: shortcut.modelData.description
                        elide: Text.ElideRight
                    }

                    Row {
                        id: combos
                        anchors {
                            right: parent.right
                            rightMargin: Theme.px(4)
                            verticalCenter: parent.verticalCenter
                        }
                        height: parent.height
                        spacing: Theme.px(4)

                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: shortcut.changed.length > 0
                            icon: Icons.restore
                            tooltip: I18n.t("shortcuts.reset")
                            onClicked: shortcut.changed.forEach(c => Shortcuts.reset(c.origin))
                        }

                        Repeater {
                            model: shortcut.modelData.combos

                            KeyChip {
                                required property var modelData
                                readonly property var target: ({
                                        origin: modelData.origin,
                                        description: shortcut.modelData.name,
                                        group: group.modelData.name
                                    })

                                text: modelData.label
                                off: modelData.off
                                editable: modelData.origin !== ""
                                recording: root.isRecording(target)
                                onClicked: Shortcuts.record(target)
                            }
                        }
                    }
                }
            }
        }
    }

    SectionTitle {
        leftPadding: Theme.px(4)
        topPadding: Theme.px(8)
        text: I18n.t("shortcuts.gestures")
    }

    Repeater {
        model: Shortcuts.gestures

        Item {
            required property var modelData

            width: root.width
            height: Theme.px(28)

            Label {
                anchors {
                    left: parent.left
                    right: gestureKeys.left
                    leftMargin: Theme.px(4)
                    rightMargin: Theme.px(8)
                    verticalCenter: parent.verticalCenter
                }
                text: parent.modelData.description
                elide: Text.ElideRight
            }

            Label {
                id: gestureKeys
                anchors {
                    right: parent.right
                    rightMargin: Theme.px(4)
                    verticalCenter: parent.verticalCenter
                }
                text: parent.modelData.keys
                color: Theme.muted
                font.pixelSize: Theme.fontSizeSmall
            }
        }
    }
}
