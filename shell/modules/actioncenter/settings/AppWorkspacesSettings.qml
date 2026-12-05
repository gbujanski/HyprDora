import QtQuick
import qs.config
import qs.components
import qs.services

// Applications with a workspace of their own: each with its workspace, a button that opens the numbers under
// it, and a bin; Add application below.
Column {
    id: root

    spacing: Theme.px(4)

    Label {
        width: root.width
        bottomPadding: Theme.px(4)
        text: I18n.t("appWorkspaces.note")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    Repeater {
        model: AppWorkspaces.assignments

        ItemRow {
            id: app

            required property var modelData

            width: root.width
            image: modelData.icon || "application-x-executable"
            title: modelData.name
            interactive: false

            trailing: [
                WorkspaceChoice {
                    anchors.verticalCenter: parent.verticalCenter
                    appId: app.modelData.id
                    workspace: app.modelData.workspace
                },
                DeleteButton {
                    anchors.verticalCenter: parent.verticalCenter
                    label: I18n.t("appWorkspaces.remove")
                    onConfirmed: AppWorkspaces.assign(app.modelData.id, 0)
                }
            ]
        }
    }

    EmptyState {
        visible: AppWorkspaces.assignments.length === 0
        width: root.width
        text: I18n.t("appWorkspaces.none")
    }

    // A new application starts on workspace 1; the choice beside it changes that.
    AppPicker {
        width: root.width
        label: I18n.t("appWorkspaces.add")
        excluded: AppWorkspaces.assignments.map(a => a.id)
        onPicked: id => AppWorkspaces.assign(id, 1)
    }

    // The workspace of an application: a button with it, which opens the numbers 1 to 10 under it, in a window
    // of its own closed by a click outside.
    component WorkspaceChoice: TextButton {
        id: choice

        property string appId: ""
        property int workspace: 1

        text: I18n.t("appWorkspaces.workspace", {
            number: choice.workspace
        })
        onClicked: picker.open = !picker.open

        Picker {
            id: picker
            anchorItem: choice

            content: Component {
                Grid {
                    columns: 5
                    spacing: Theme.px(4)

                    Repeater {
                        model: 10

                        Rectangle {
                            id: number

                            required property int index
                            readonly property bool current: index + 1 === choice.workspace

                            width: Theme.px(36)
                            height: Theme.px(32)
                            radius: Theme.radius
                            color: current ? Theme.accent : area.containsMouse ? Theme.surfaceHover : Theme.surface

                            Label {
                                anchors.centerIn: parent
                                text: String(number.index + 1)
                                color: number.current ? Theme.accentText : Theme.foreground
                                font.weight: number.current ? Font.Medium : Font.Normal
                            }

                            MouseArea {
                                id: area
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    picker.open = false;
                                    AppWorkspaces.assign(choice.appId, number.index + 1);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
