import QtQuick
import qs.config
import qs.components
import qs.services

// The user's own account: the full name, which a click turns into a field, with the login under it; and the
// password, changed with the current one, as passwd asks for it, so the keyring keeps opening at login; and
// one password at start, which opens the disk with it.
Column {
    id: root

    readonly property bool matching: newPassword.text === repeatPassword.text
    readonly property bool ready: currentPassword.text !== "" && newPassword.text !== "" && matching && UserAccount.passwordState !== "changing"

    function changePassword() {
        if (!ready)
            return;
        UserAccount.changePassword(currentPassword.text, newPassword.text);
    }

    spacing: Theme.px(8)

    Component.onCompleted: UserAccount.refresh()
    Component.onDestruction: UserAccount.resetPassword()

    // Once changed, the passwords leave the fields.
    Connections {
        target: UserAccount
        function onPasswordStateChanged() {
            if (UserAccount.passwordState === "changed") {
                currentPassword.clear();
                newPassword.clear();
                repeatPassword.clear();
            }
        }
    }

    Column {
        width: root.width
        spacing: Theme.px(2)

        EditableTitle {
            width: root.width
            text: UserAccount.name
            value: UserAccount.realName
            busy: UserAccount.savingName
            onEdited: text => UserAccount.setRealName(text)

            Icon {
                anchors.fill: parent
                text: Icons.account
                color: Theme.muted
                font.pixelSize: Theme.px(40)
            }
        }

        Label {
            width: root.width
            // Under the name, past the icon and the title's own margin.
            leftPadding: Theme.px(40) + Theme.px(8) + Theme.px(8)
            text: UserAccount.login
            color: Theme.muted
            font.pixelSize: Theme.fontSizeSmall
            elide: Text.ElideRight
        }
    }

    ErrorBanner {
        width: root.width
        text: UserAccount.nameError
    }

    SectionTitle {
        topPadding: Theme.px(6)
        text: I18n.t("user.password")
    }

    Label {
        text: I18n.t("user.currentPassword")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
    }

    TextField {
        id: currentPassword
        width: root.width
        secret: true
        onAccepted: newPassword.focusInput()
    }

    Label {
        text: I18n.t("user.newPassword")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
    }

    TextField {
        id: newPassword
        width: root.width
        secret: true
        onAccepted: repeatPassword.focusInput()
    }

    Label {
        text: I18n.t("user.repeatPassword")
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
    }

    TextField {
        id: repeatPassword
        width: root.width
        secret: true
        onAccepted: root.changePassword()
    }

    ErrorBanner {
        width: root.width
        text: repeatPassword.text !== "" && !root.matching ? I18n.t("user.passwordsDiffer") : UserAccount.passwordError
    }

    Label {
        width: root.width
        visible: UserAccount.passwordState === "changed"
        text: I18n.t("user.passwordChanged")
        color: Theme.muted
        wrapMode: Text.WordWrap
    }

    Row {
        spacing: Theme.px(8)

        TextButton {
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("user.changePassword")
            primary: true
            active: root.ready
            onClicked: root.changePassword()
        }

        Spinner {
            anchors.verticalCenter: parent.verticalCenter
            running: UserAccount.passwordState === "changing"
        }
    }

    BootUnlockSettings {
        width: root.width
    }
}
