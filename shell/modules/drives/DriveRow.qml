import QtQuick
import qs.config
import qs.components
import qs.services

// One removable drive: its name and size with the button that removes it safely, then each of its
// partitions, which a click opens in the file manager. A locked encrypted partition asks for its password
// first. While the drive is in use, the programs holding it are named with what they do there, with a button
// to try again, and one that closes them first when they only read from it.
Column {
    id: root

    required property var modelData
    readonly property var drive: modelData
    readonly property var status: Drives.status[drive.id] ?? null
    readonly property bool removing: status?.state === "removing"
    readonly property bool busy: status?.state === "busy"
    readonly property var holders: status?.holders ?? []
    /**
     * Says who holds the busy drive and what they do there, and what to do about a write or a folder.
     * @returns {string}
     */
    function busyText() {
        if (holders.length === 0)
            return I18n.t("drives.busy");
        const named = holders.map(h => h.reason === "uses" ? h.name : I18n.t(`drives.holder.${h.reason}`, {
                name: h.name
            }));
        const lines = [I18n.t("drives.busyUsers", {
                users: named.join(", ")
            })];
        if (holders.some(h => h.reason === "writes"))
            lines.push(I18n.t("drives.waitForWrite"));
        if (holders.some(h => h.reason === "folder"))
            lines.push(I18n.t("drives.leaveFolder"));
        return lines.join(" ");
    }

    // The locked partition whose password is being asked for, by device.
    property string asking: ""

    spacing: Theme.px(2)

    Item {
        width: root.width
        height: Theme.px(36)

        Icon {
            id: driveIcon
            anchors {
                left: parent.left
                leftMargin: Theme.px(8)
                verticalCenter: parent.verticalCenter
            }
            text: root.drive.icon
            font.pixelSize: Theme.iconSizeLarge
        }

        Label {
            anchors {
                left: driveIcon.right
                right: action.left
                leftMargin: Theme.px(10)
                rightMargin: Theme.px(6)
                verticalCenter: parent.verticalCenter
            }
            text: `${root.drive.title} · ${Updates.formatSize(root.drive.size)}`
            font.weight: Font.Medium
            elide: Text.ElideRight
        }

        Item {
            id: action
            anchors {
                right: parent.right
                rightMargin: Theme.px(4)
                verticalCenter: parent.verticalCenter
            }
            width: Theme.px(30)
            height: Theme.px(30)

            IconButton {
                anchors.fill: parent
                visible: !root.removing
                icon: Icons.eject
                iconColor: Theme.muted
                tooltip: I18n.t("drives.remove")
                active: Drives.current === null
                onClicked: Drives.remove(root.drive)
            }

            Spinner {
                anchors.centerIn: parent
                running: root.removing
                visible: root.removing
            }
        }
    }

    Label {
        width: root.width
        visible: root.status?.state === "busy" || root.status?.state === "failed"
        leftPadding: Theme.px(38)
        text: root.busy ? root.busyText() : I18n.t("drives.failed", {
            message: root.status?.message ?? ""
        })
        color: Theme.warning
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    Row {
        x: Theme.px(38)
        spacing: Theme.px(6)
        visible: root.busy || root.status?.state === "failed"

        TextButton {
            text: I18n.t("drives.retry")
            onClicked: Drives.remove(root.drive)
        }

        // The first click asks for a second, as closing a program cannot be undone.
        TextButton {
            id: closeButton

            property bool armed: false

            visible: root.busy && root.status.closable === true
            text: armed ? I18n.t("common.clickAgain") : I18n.t("drives.closeAndRemove")
            onClicked: {
                if (armed) {
                    armed = false;
                    Drives.remove(root.drive, true);
                } else {
                    armed = true;
                    disarm.restart();
                }
            }

            Timer {
                id: disarm
                interval: 3000
                onTriggered: closeButton.armed = false
            }
        }
    }

    Repeater {
        model: root.drive.volumes

        Column {
            id: volumeItem

            required property var modelData
            readonly property var volume: modelData
            readonly property bool locked: volume.encrypted && !volume.unlocked
            readonly property bool mounted: volume.mountPoints.length > 0
            readonly property var unlockStatus: Drives.unlockStatus[volume.device] ?? null

            width: root.width
            spacing: Theme.px(4)

            // Indented under the drive's name.
            ItemRow {
                width: parent.width
                indent: Theme.px(28)
                icon: volumeItem.locked ? Icons.lock : volumeItem.volume.encrypted ? Icons.lockOpen : Icons.folder
                iconColor: volumeItem.mounted ? Theme.foreground : Theme.muted
                title: volumeItem.volume.label || volumeItem.volume.device
                subtitle: [Updates.formatSize(volumeItem.volume.size), volumeItem.locked ? I18n.t("drives.locked") : volumeItem.mounted ? "" : I18n.t("drives.notMounted")].filter(s => s).join(" · ")
                interactive: !root.removing
                onClicked: {
                    if (volumeItem.locked) {
                        root.asking = root.asking === volumeItem.volume.device ? "" : volumeItem.volume.device;
                        return;
                    }
                    Drives.open(volumeItem.volume);
                    Panels.close("drives");
                }
            }

            // The password of a locked partition; Enter unlocks it, then it opens.
            Item {
                width: parent.width
                height: passwordField.implicitHeight
                visible: root.asking === volumeItem.volume.device && volumeItem.locked

                TextField {
                    id: passwordField
                    anchors {
                        left: parent.left
                        right: parent.right
                        leftMargin: Theme.px(38)
                    }
                    secret: true
                    placeholder: I18n.t("drives.password")
                    onVisibleChanged: if (visible)
                        focusInput()
                    onAccepted: {
                        if (text !== "")
                            Drives.unlock(volumeItem.volume, text);
                        clear();
                    }
                    onCancelled: root.asking = ""
                }
            }

            Label {
                width: parent.width
                visible: volumeItem.unlockStatus !== null
                leftPadding: Theme.px(38)
                text: volumeItem.unlockStatus?.state === "unlocking" ? I18n.t("drives.unlocking") : /passphrase/i.test(volumeItem.unlockStatus?.message ?? "") ? I18n.t("drives.wrongPassword") : I18n.t("drives.unlockFailed", {
                    message: volumeItem.unlockStatus?.message ?? ""
                })
                color: volumeItem.unlockStatus?.state === "failed" ? Theme.warning : Theme.muted
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.WordWrap
            }

            // Once unlocked, the password field goes and the partition opens.
            Connections {
                target: volumeItem
                function onLockedChanged() {
                    if (!volumeItem.locked && root.asking === volumeItem.volume.device)
                        root.asking = "";
                }
            }
        }
    }
}
