import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

// The lock screen, styled like the login screen: black, a ">:" prompt and a blinking block cursor; the password
// is not shown. A wrong password flashes the prompt red, Caps Lock turns it amber, and /help lists commands.
// The prompt is on the screen that had focus when locking; other screens stay black.
Scope {
    id: root

    // The login screen's size and font, so the two look the same.
    readonly property int terminalFontSize: Theme.px(16)
    readonly property string terminalFontFamily: "JetBrainsMono Nerd Font"

    property var promptScreen: null

    Connections {
        target: Lock
        function onActiveChanged() {
            if (Lock.active)
                root.promptScreen = Panels.focusedScreen();
        }
    }

    // Always present: hiding it in a loader could drop the lock if the loader went away.
    WlSessionLock {
        id: sessionLock

        locked: Lock.active

        WlSessionLockSurface {
            id: surface

            color: "black"

            Item {
                id: content

                property bool failed: false
                property bool helpShown: false
                readonly property bool hasPrompt: surface.screen === root.promptScreen || root.promptScreen === null
                readonly property color promptColor: failed ? Theme.error : Keyboard.capsLock ? Theme.warning : Theme.accent

                readonly property var commands: ["/help", "/suspend", "/reboot", "/poweroff"]

                /**
                 * Runs a command typed at the prompt.
                 * @param {string} command  one of commands
                 */
                function run(command) {
                    switch (command.slice(1)) {
                    case "help":
                        helpShown = !helpShown;
                        break;
                    case "suspend":
                        Quickshell.execDetached(["systemctl", "suspend"]);
                        break;
                    case "reboot":
                        Quickshell.execDetached(["systemctl", "reboot"]);
                        break;
                    case "poweroff":
                        Quickshell.execDetached(["systemctl", "poweroff"]);
                        break;
                    }
                }

                anchors.fill: parent

                Connections {
                    target: Lock
                    function onFailuresChanged() {
                        content.failed = true;
                        failTimer.restart();
                    }
                }

                Timer {
                    id: failTimer
                    interval: 500
                    onTriggered: content.failed = false
                }

                TextMetrics {
                    id: character
                    font: input.font
                    text: "0"
                }

                // On the login screen's grid: a line starts 12 characters left of the center.
                Row {
                    id: promptRow
                    x: Math.floor(parent.width / 2 - character.advanceWidth * 12)
                    anchors.verticalCenter: parent.verticalCenter
                    visible: content.hasPrompt

                    Text {
                        text: ">: "
                        color: content.promptColor
                        font: input.font
                    }

                    Text {
                        text: "password "
                        color: Qt.darker(content.promptColor, 1.67)
                        font: input.font
                    }

                    TextInput {
                        id: input

                        width: Theme.px(300)
                        color: content.promptColor
                        font.family: root.terminalFontFamily
                        font.pixelSize: root.terminalFontSize
                        font.bold: true
                        // Nothing typed is shown, commands included, so no part of a password can ever appear.
                        echoMode: TextInput.NoEcho
                        focus: content.hasPrompt
                        readOnly: Lock.checking

                        cursorDelegate: Text {
                            id: cursorBlock
                            text: "█"
                            color: content.promptColor
                            font: input.font

                            Timer {
                                interval: 500
                                running: true
                                repeat: true
                                onTriggered: cursorBlock.visible = !cursorBlock.visible
                            }
                        }

                        Keys.onPressed: Keyboard.readCapsLock()
                        Keys.onReleased: Keyboard.readCapsLock()

                        onAccepted: {
                            // Only an exact command runs; any other text, even one starting with a slash, is a password.
                            if (content.commands.includes(text))
                                content.run(text);
                            else
                                Lock.tryUnlock(text);
                            text = "";
                        }

                        Component.onCompleted: {
                            forceActiveFocus();
                            Keyboard.readCapsLock();
                        }
                    }
                }

                // Why PAM refused, such as an account locked for a while after too many wrong passwords.
                Text {
                    anchors {
                        top: promptRow.bottom
                        topMargin: Theme.px(16)
                        horizontalCenter: parent.horizontalCenter
                    }
                    visible: content.hasPrompt && Lock.message !== ""
                    text: Lock.message
                    color: Theme.error
                    font: input.font
                    horizontalAlignment: Text.AlignHCenter
                }

                Column {
                    anchors {
                        bottom: parent.bottom
                        bottomMargin: Theme.px(20)
                        horizontalCenter: parent.horizontalCenter
                    }
                    visible: content.hasPrompt && content.helpShown
                    spacing: Theme.px(6)

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: content.promptColor
                        font: input.font
                        text: "SYSTEM CMDS:   /help   |   /poweroff   |   /reboot   |   /suspend"
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: content.promptColor
                        font: input.font
                        text: "RECOVERY:   Ctrl+Alt+F3 console   |   hyprdora -h   |   hyprdora rollback"
                    }
                }
            }
        }
    }
}
