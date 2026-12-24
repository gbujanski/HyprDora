import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.components
import qs.services

// Full screen while updates download before an offline update, held as a session lock, so the desktop, its
// shortcuts and applications are out of reach; only volume, brightness and the power button work. It shows
// how many updates and megabytes have downloaded, and what firmware waits for a later update. Power
// off now is the only way out while it downloads, and there is none while firmware installs. A failed download
// has changed nothing yet, as firmware installs last, so it can also try again or return to the desktop, and go
// on without firmware when only that failed. The progress is on the screen that had focus; other screens stay
// black.
Scope {
    id: root

    property var mainScreen: null
    readonly property var progress: Updates.progress ?? ({})
    readonly property string phase: progress.state ?? "preparing"
    readonly property bool failed: phase === "failed" || phase === "firmwareFailed"
    // Not while firmware installs: turned off before the disk's TPM is bound to it, the computer would ask for the
    // recovery key.
    readonly property bool canPowerOff: phase === "preparing" || phase === "downloading"

    Connections {
        target: Updates
        function onUpdatingChanged() {
            if (Updates.updating)
                root.mainScreen = Panels.focusedScreen();
        }
    }

    // Always present, like the lock screen: a loader going away could drop the lock.
    WlSessionLock {
        locked: Updates.updating

        WlSessionLockSurface {
            id: surface

            color: "black"

            Column {
                id: column

                anchors.centerIn: parent
                width: Math.min(Theme.px(420), parent.width - Theme.px(64))
                spacing: Theme.px(14)
                visible: surface.screen === root.mainScreen || root.mainScreen === null

                // Turns while anything is under way, so a long wait for the next package does not look frozen.
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Theme.px(12)

                    Spinner {
                        id: busy

                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.px(18)
                        height: Theme.px(18)
                        color: Theme.accent
                        running: !root.failed
                    }

                    Label {
                        width: Math.min(implicitWidth, column.width - (busy.visible ? busy.width + parent.spacing : 0))
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.fontSizeTitle + Theme.px(6)
                        font.weight: Font.DemiBold
                        text: {
                            switch (root.phase) {
                            case "downloading":
                                return I18n.t("updates.screen.downloading");
                            case "firmware":
                                return I18n.t("updates.screen.firmware");
                            case "restarting":
                                return I18n.t(root.progress.mode === "poweroff" ? "updates.screen.poweringOff" : "updates.screen.restarting");
                            case "firmwareFailed":
                                return I18n.t("updates.screen.firmwareFailed");
                            case "failed":
                                return I18n.t("updates.screen.failed");
                            default:
                                return I18n.t("updates.screen.preparing");
                            }
                        }
                    }
                }

                Meter {
                    width: parent.width
                    implicitHeight: Theme.px(6)
                    visible: !root.failed
                    fillColor: Theme.accent
                    value: {
                        const p = root.progress;
                        if (root.phase === "restarting")
                            return 1;
                        if ((p.totalBytes ?? 0) > 0)
                            return p.bytes / p.totalBytes;
                        return (p.total ?? 0) > 0 ? p.done / p.total : 0;
                    }
                }

                // 10/58 · 120 / 450 MB
                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: root.phase === "downloading" && (root.progress.total ?? 0) > 0
                    color: Theme.muted
                    text: {
                        const p = root.progress;
                        const parts = [`${Math.min(p.done ?? 0, p.total ?? 0)}/${p.total ?? 0}`];
                        if ((p.totalBytes ?? 0) > 0)
                            parts.push(`${Updates.formatSize(Math.min(p.bytes, p.totalBytes))} / ${Updates.formatSize(p.totalBytes)}`);
                        return parts.join(" · ");
                    }
                }

                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: root.phase === "firmware"
                    wrapMode: Text.Wrap
                    color: Theme.muted
                    text: I18n.t("updates.screen.keepOn")
                }

                // Firmware left for a later update: on battery, or after the disk's TPM, which the user was
                // not warned of or chose not to install.
                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: !root.failed && (root.progress.firmwareWaiting ?? 0) > 0
                    wrapMode: Text.Wrap
                    color: Theme.muted
                    text: I18n.t("updates.screen.firmwareWaiting")
                }

                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: !root.failed && (root.progress.firmwareHeld ?? 0) > 0
                    wrapMode: Text.Wrap
                    color: Theme.muted
                    text: I18n.t("updates.screen.firmwareHeld")
                }

                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: root.failed && text !== ""
                    wrapMode: Text.Wrap
                    color: Theme.muted
                    text: root.progress.message ?? ""
                }

                Item {
                    width: 1
                    height: Theme.px(10)
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Theme.px(8)
                    visible: root.failed

                    TextButton {
                        primary: true
                        text: I18n.t("updates.screen.retry")
                        onClicked: Updates.retryOffline()
                    }

                    TextButton {
                        visible: root.phase === "firmwareFailed"
                        text: I18n.t("updates.screen.skipFirmware")
                        onClicked: Updates.skipFirmware()
                    }

                    TextButton {
                        text: I18n.t("updates.screen.poweroff")
                        onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
                    }

                    TextButton {
                        text: I18n.t("updates.screen.back")
                        onClicked: Updates.cancelOffline()
                    }
                }

                // While downloading, powering off is the only way out; the next attempt resumes the download.
                TextButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: root.canPowerOff
                    text: I18n.t("updates.screen.poweroffNow")
                    onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
                }
            }
        }
    }
}
