import QtQuick
import Quickshell.Networking as QsNet
import qs.config
import qs.components
import qs.services

// The Wi-Fi hotspot: the switch turns it on, after saying which network it leaves. While on, it unfolds the
// code a phone joins with and the password, and a form for a new name or password. One turned on outside the
// shell without protection gets a warning in place of the code, and a button that secures it.
Expandable {
    id: root

    property bool editing: false

    // WPA takes 8 to 63 printable ASCII characters; empty keeps the password. A name holds 32 bytes.
    readonly property bool passwordValid: passwordField.text === "" || /^[\x20-\x7e]{8,63}$/.test(passwordField.text)
    readonly property bool nameValid: nameField.text.trim() !== "" && encodeURIComponent(nameField.text.trim()).replace(/%[0-9A-F]{2}/g, "x").length <= 32
    readonly property bool canSave: nameValid && passwordValid && !Hotspot.busy

    expanded: Hotspot.active
    onExpandedChanged: editing = false
    onEditingChanged: {
        passwordField.clear();
        if (editing) {
            nameField.text = Hotspot.ssid;
            Qt.callLater(nameField.focusInput);
        }
    }

    function toggle() {
        if (Hotspot.active)
            Hotspot.turnOff();
        else
            Hotspot.turnOn();
    }

    function save() {
        if (!canSave)
            return;
        const name = nameField.text.trim();
        const password = passwordField.text;
        passwordField.clear();
        editing = false;
        // Nothing changed: the hotspot keeps going rather than dropping the devices on it.
        if (name !== Hotspot.ssid || password !== "")
            Hotspot.change(name === Hotspot.ssid ? "" : name, password);
    }

    header: ItemRow {
        width: root.width
        icon: Icons.hotspot
        title: I18n.t("hotspot.title")
        highlighted: Hotspot.active
        interactive: !Hotspot.busy
        subtitle: {
            if (Hotspot.busy)
                return Hotspot.stopping ? I18n.t("hotspot.stopping") : I18n.t("hotspot.starting");
            if (Hotspot.active)
                return Hotspot.ssid;
            return Network.connected ? I18n.t("hotspot.leaves", {
                ssid: Network.ssid
            }) : "";
        }
        onClicked: root.toggle()

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: Hotspot.active
            active: !Hotspot.busy
            onToggled: root.toggle()
        }
    }

    Column {
        width: root.contentWidth
        visible: Network.hotspotUnsecured && !Hotspot.busy && !root.editing
        spacing: Theme.px(8)
        topPadding: Theme.px(6)
        bottomPadding: Theme.px(6)

        Label {
            width: parent.width
            text: I18n.t("hotspot.unsecured")
            color: Theme.warning
            wrapMode: Text.Wrap
        }

        ActionRow {

            // Turning it on again secures its profile first.
            TextButton {
                text: I18n.t("hotspot.secure")
                primary: true
                onClicked: Hotspot.turnOn()
            }
        }
    }

    // Made only while shown, so the password goes with it, and made again after a change or for another profile,
    // whose name would otherwise stand over the first one's code.
    Repeater {
        model: Network.hotspotSecured && !Hotspot.busy && !root.editing ? [Hotspot.uuid] : []

        WifiShare {
            required property string modelData

            width: root.contentWidth
            network: ({
                    name: Hotspot.ssid,
                    security: QsNet.WifiSecurityType.Wpa2Psk
                })
            uuid: modelData
        }
    }

    ListRow {
        width: root.contentWidth
        icon: Icons.settings
        iconColor: Theme.muted
        text: I18n.t("hotspot.change")
        trailingIcon: root.editing ? Icons.chevronUp : Icons.chevronDown
        onClicked: root.editing = !root.editing
    }

    Column {
        width: root.contentWidth
        visible: root.editing
        spacing: Theme.px(8)
        topPadding: Theme.px(4)
        bottomPadding: Theme.px(4)

        TextField {
            id: nameField
            width: parent.width
            placeholder: I18n.t("wifi.networkName")
            onAccepted: root.save()
            onCancelled: root.editing = false
        }

        TextField {
            id: passwordField
            width: parent.width
            secret: true
            placeholder: I18n.t("hotspot.newPassword")
            onAccepted: root.save()
            onCancelled: root.editing = false
        }

        ActionRow {

            TextButton {
                text: I18n.t("common.cancel")
                onClicked: root.editing = false
            }

            TextButton {
                text: I18n.t("hotspot.save")
                primary: true
                active: root.canSave
                onClicked: root.save()
            }
        }
    }
}
