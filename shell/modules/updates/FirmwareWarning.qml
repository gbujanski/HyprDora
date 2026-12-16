import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.components
import qs.services

// Before an update at restart with firmware after which the disk may ask for its recovery key: names it and
// asks what to do, before anything is downloaded or written. A new recovery key can be made here, in place
// of the old one, as in the settings; the choice then comes back without it.
Scope {
    id: root

    LazyLoader {
        active: Updates.warning !== ""

        PanelWindow {
            id: window

            // Making a new key: its password field shows in place of the choice.
            property bool making: false
            // A new key was made and kept, so it is not offered again.
            property bool made: false

            function makeKey() {
                if (password.text === "" || BootUnlock.busy !== "")
                    return;
                BootUnlock.newRecoveryKey(password.text);
            }

            function back() {
                if (BootUnlock.busy !== "")
                    return;
                password.clear();
                BootUnlock.reset();
                making = false;
            }

            screen: Panels.focusedScreen()
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            color: Qt.rgba(0, 0, 0, 0.45)
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "hyprdora-firmware-warning"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            Component.onCompleted: {
                Panels.close("actioncenter");
                Panels.close("updates");
                BootUnlock.reset();
                Printers.readAdded();
                content.forceActiveFocus();
            }

            // A key made but not yet kept stays in BootUnlock, which the settings show then.
            Component.onDestruction: password.clear()

            Connections {
                target: BootUnlock
                function onDoneChanged() {
                    if (BootUnlock.done && window.making) {
                        password.clear();
                        window.making = false;
                    }
                }
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.min(Theme.px(480), parent.width - 2 * Theme.panelMargin)
                height: content.implicitHeight + 2 * Theme.panelPadding
                radius: Theme.panelRadius
                color: Theme.background
                border.width: 1
                border.color: Theme.surface

                Column {
                    id: content

                    anchors {
                        fill: parent
                        margins: Theme.panelPadding
                    }
                    spacing: Theme.px(10)

                    Keys.onEscapePressed: window.making ? window.back() : Updates.cancelWarning()

                    Title {
                        width: parent.width
                        text: I18n.t("updates.firmwareWarning.title")
                        wrapMode: Text.WordWrap
                    }

                    Label {
                        width: parent.width
                        text: I18n.t("updates.firmwareWarning.text")
                        wrapMode: Text.WordWrap
                    }

                    Column {
                        width: parent.width
                        spacing: Theme.px(2)

                        Repeater {
                            model: Updates.tpmFirmware

                            Label {
                                required property var modelData
                                width: parent.width
                                text: `${modelData.name} ${modelData.version}`
                                color: Theme.muted
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // A new recovery key, until the user says it is saved.
                    RecoveryKeyCard {
                        width: parent.width
                        visible: BootUnlock.recoveryKey !== ""
                        key: BootUnlock.recoveryKey
                        onSaved: {
                            BootUnlock.forgetRecoveryKey();
                            window.made = true;
                        }
                    }

                    Column {
                        width: parent.width
                        visible: window.making && BootUnlock.recoveryKey === ""
                        spacing: Theme.px(8)

                        Label {
                            text: I18n.t("bootUnlock.yourPassword")
                            color: Theme.muted
                            font.pixelSize: Theme.fontSizeSmall
                        }

                        TextField {
                            id: password
                            width: parent.width
                            secret: true
                            onAccepted: window.makeKey()
                            onCancelled: window.back()
                        }

                        ErrorBanner {
                            width: parent.width
                            text: BootUnlock.wrongField === "password" ? I18n.t("user.passwordWrong") : BootUnlock.wrongField === "pin" ? I18n.t("bootUnlock.refused") : BootUnlock.error
                        }

                        Row {
                            spacing: Theme.px(8)

                            TextButton {
                                anchors.verticalCenter: parent.verticalCenter
                                text: I18n.t("bootUnlock.submit.recoveryKey")
                                primary: true
                                active: password.text !== "" && BootUnlock.busy === ""
                                onClicked: window.makeKey()
                            }

                            TextButton {
                                anchors.verticalCenter: parent.verticalCenter
                                text: I18n.t("common.cancel")
                                active: BootUnlock.busy === ""
                                onClicked: window.back()
                            }

                            Spinner {
                                anchors.verticalCenter: parent.verticalCenter
                                running: BootUnlock.busy !== ""
                            }
                        }
                    }

                    Column {
                        width: parent.width
                        visible: !window.making && BootUnlock.recoveryKey === ""
                        spacing: Theme.px(6)

                        TextButton {
                            width: parent.width
                            primary: true
                            text: I18n.t("updates.firmwareWarning.all")
                            onClicked: Updates.chooseFirmware(true)
                        }

                        TextButton {
                            width: parent.width
                            text: I18n.t("updates.firmwareWarning.without")
                            onClicked: Updates.chooseFirmware(false)
                        }

                        TextButton {
                            width: parent.width
                            visible: !window.made
                            text: I18n.t("updates.firmwareWarning.newKey")
                            onClicked: {
                                BootUnlock.reset();
                                window.making = true;
                                Qt.callLater(() => password.focusInput());
                            }
                        }

                        Label {
                            width: parent.width
                            visible: !window.made
                            horizontalAlignment: Text.AlignHCenter
                            text: I18n.t("updates.firmwareWarning.replaces")
                            color: Theme.muted
                            font.pixelSize: Theme.fontSizeSmall
                        }

                        TextButton {
                            width: parent.width
                            text: I18n.t("common.cancel")
                            onClicked: Updates.cancelWarning()
                        }
                    }
                }
            }
        }
    }
}
