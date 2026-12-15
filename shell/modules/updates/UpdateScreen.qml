import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.components
import qs.services

// Full screen while updates download before an offline update, held as a session lock, so the desktop, its
// shortcuts and applications are out of reach; only volume, brightness and the power button work. It shows
// how many updates and megabytes have downloaded, and what firmware updates mean for the next start. Power
// off now is the only way out while it downloads; after a failure, which changed nothing yet, as firmware
// installs last and its own failures do not stop the update, it can also try again or return to the desktop. The progress is on the screen that had focus; other screens stay black.
Scope {
    id: root

    property var mainScreen: null
    readonly property var progress: Updates.progress ?? ({})
    readonly property string phase: progress.state ?? "preparing"
    // The update's own count, after its refresh of the firmware metadata; the list's until it has counted.
    readonly property string recoveryKey: !BootUnlock.enabled ? "" : (progress.secureBoot ?? "pending") === "pending" ? Updates.recoveryKeyNeeded : progress.secureBoot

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
                        running: root.phase !== "failed"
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
                            case "restarting":
                                return I18n.t(root.progress.mode === "poweroff" ? "updates.screen.poweringOff" : "updates.screen.restarting");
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
                    visible: root.phase !== "failed"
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

                // What the firmware updates mean for this restart: the disk's recovery key, or firmware left for
                // a later update on battery.
                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: root.phase !== "failed" && root.recoveryKey !== ""
                    wrapMode: Text.Wrap
                    color: Theme.warning
                    text: root.recoveryKey === "" ? "" : I18n.t(`updates.recoveryKey.${root.recoveryKey}`)
                }

                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: root.phase !== "failed" && (root.progress.firmwareWaiting ?? 0) > 0
                    wrapMode: Text.Wrap
                    color: Theme.muted
                    text: I18n.t("updates.screen.firmwareWaiting")
                }

                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: root.phase === "failed" && text !== ""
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
                    visible: root.phase === "failed"

                    TextButton {
                        primary: true
                        text: I18n.t("updates.screen.retry")
                        onClicked: Updates.retryOffline()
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
                    visible: root.phase === "preparing" || root.phase === "downloading"
                    text: I18n.t("updates.screen.poweroffNow")
                    onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
                }
            }
        }
    }
}
