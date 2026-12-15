import QtQuick
import qs.config
import qs.components
import qs.services

// The list of updates under the update icon: HyprDora's own packages with what is new in them, then
// firmware, Fedora's own packages, security updates, other repositories and Flatpaks. The first ten show; "show all"
// unfolds the rest, which scrolls when long.
// The install buttons stay in view below the list, with a warning when the next start will ask for the disk's
// recovery key.
BarPanel {
    id: root

    readonly property int preview: 10

    name: "updates"

    content: Component {
        Item {
            id: content

            property bool showAll: false

            // Rows of the list: a heading per group, then its packages; cut to the preview unless unfolded.
            readonly property var rows: {
                const all = [];
                for (const group of Updates.groups) {
                    all.push({
                        heading: I18n.t(`updates.group.${group.key}`),
                        count: group.items.length
                    });
                    for (const item of group.items)
                        all.push(item);
                    // What is new in HyprDora, under its packages.
                    if (group.key === "hyprdora")
                        for (const change of Updates.hyprdoraChanges)
                            all.push({
                                notes: change.version,
                                text: change.notes.map(n => `• ${n}`).join("\n")
                            });
                }
                if (showAll)
                    return all;
                const cut = [];
                let packages = 0;
                for (const row of all) {
                    if (!row.heading && row.notes === undefined && ++packages > root.preview)
                        break;
                    cut.push(row);
                }
                // A heading with nothing under it is left out.
                return cut[cut.length - 1]?.heading ? cut.slice(0, -1) : cut;
            }

            implicitHeight: header.height + list.contentHeight + more.height + buttons.height + 3 * Theme.px(10)

            Title {
                id: header
                anchors {
                    top: parent.top
                    left: parent.left
                    right: size.left
                    rightMargin: Theme.px(8)
                }
                elide: Text.ElideRight
                text: I18n.t("updates.title", {
                    count: Updates.count
                })
            }

            // How much the updates download, to choose between now and later, or that the background download
            // has fetched them all.
            Row {
                id: size
                anchors {
                    right: parent.right
                    verticalCenter: header.verticalCenter
                }
                spacing: Theme.px(4)
                visible: Updates.downloadSize > 0 || Updates.downloaded

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Updates.downloaded ? Icons.check : Icons.download
                    color: Updates.downloaded ? Theme.accent : Theme.muted
                    font.pixelSize: Theme.iconSizeSmall
                }

                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Updates.downloaded ? I18n.t("updates.downloaded") : Updates.formatSize(Updates.downloadSize)
                    color: Theme.muted
                }
            }

            ScrollArea {
                id: list

                anchors {
                    top: header.bottom
                    bottom: more.top
                    left: parent.left
                    right: parent.right
                    topMargin: Theme.px(10)
                    bottomMargin: Theme.px(6)
                }
                contentHeight: rowsColumn.implicitHeight

                Column {
                    id: rowsColumn

                    width: list.usableWidth

                    Repeater {
                        model: content.rows

                        Item {
                            required property var modelData
                            required property int index
                            readonly property bool heading: !!modelData.heading
                            readonly property bool notes: modelData.notes !== undefined

                            width: rowsColumn.width
                            // Compact rows, so a long list stays short; headings get a little air above.
                            height: notes ? notesLabel.implicitHeight + Theme.px(8) : heading ? (index === 0 ? Theme.px(20) : Theme.px(28)) : Theme.px(20)

                            // "0.3.0" over its changelog lines.
                            Label {
                                id: notesLabel
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    bottom: parent.bottom
                                    bottomMargin: Theme.px(2)
                                }
                                visible: parent.notes
                                text: parent.notes ? `${parent.modelData.notes}\n${parent.modelData.text}` : ""
                                color: Theme.muted
                                font.pixelSize: Theme.fontSizeSmall
                                wrapMode: Text.WordWrap
                            }

                            Label {
                                anchors {
                                    left: parent.left
                                    bottom: parent.bottom
                                    bottomMargin: Theme.px(2)
                                }
                                visible: parent.heading
                                text: `${parent.modelData.heading ?? ""} · ${parent.modelData.count ?? ""}`
                                color: Theme.muted
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.DemiBold
                            }

                            Label {
                                anchors {
                                    left: parent.left
                                    right: version.left
                                    rightMargin: Theme.px(8)
                                    verticalCenter: parent.verticalCenter
                                }
                                visible: !parent.heading && !parent.notes
                                text: parent.modelData.name ?? ""
                                elide: Text.ElideRight
                            }

                            Label {
                                id: version
                                anchors {
                                    right: parent.right
                                    verticalCenter: parent.verticalCenter
                                }
                                width: Math.min(implicitWidth, parent.width * 0.45)
                                visible: !parent.heading && !parent.notes
                                text: parent.modelData.version ?? ""
                                color: Theme.muted
                                font.pixelSize: Theme.fontSizeSmall
                                elide: Text.ElideLeft
                            }
                        }
                    }
                }
            }

            TextButton {
                id: more
                anchors {
                    bottom: buttons.top
                    left: parent.left
                    bottomMargin: Theme.px(10)
                }
                visible: Updates.count > root.preview && !content.showAll
                height: visible ? implicitHeight : 0
                text: I18n.t("updates.showAll", {
                    count: Updates.count
                })
                onClicked: content.showAll = true
            }

            // Always in view, however long the list.
            Column {
                id: buttons

                anchors {
                    bottom: parent.bottom
                    left: parent.left
                    right: parent.right
                }
                spacing: Theme.px(6)

                Label {
                    width: parent.width
                    bottomPadding: Theme.px(4)
                    visible: Updates.recoveryKeyNeeded !== ""
                    wrapMode: Text.Wrap
                    color: Theme.warning
                    text: Updates.recoveryKeyNeeded === "" ? "" : I18n.t(`updates.recoveryKey.${Updates.recoveryKeyNeeded}`)
                }

                TextButton {
                    visible: Updates.recoveryKeyNeeded !== ""
                    text: I18n.t("updates.recoveryKey.open")
                    onClicked: Panels.openSettings("user")
                }

                // Firmware installs only at restart, so with nothing else it has nothing to do.
                TextButton {
                    width: parent.width
                    primary: true
                    text: I18n.t("updates.installNow")
                    active: !Updates.installing && Updates.packages + Updates.flatpaks > 0
                    onClicked: {
                        Panels.close("updates");
                        Updates.install();
                    }
                }

                TextButton {
                    width: parent.width
                    text: I18n.t("updates.atRestart")
                    active: Updates.restartNeeded && Updates.preparing === ""
                    onClicked: {
                        Panels.close("updates");
                        Updates.installOffline("reboot");
                    }
                }

                TextButton {
                    width: parent.width
                    text: I18n.t("updates.atPoweroff")
                    active: Updates.restartNeeded && Updates.preparing === ""
                    onClicked: {
                        Panels.close("updates");
                        Updates.installOffline("poweroff");
                    }
                }
            }
        }
    }
}
