import QtQuick
import qs.config
import qs.components
import qs.services

// One Wi-Fi network: a click connects to it, the cross disconnects the connected one. A saved one unfolds
// more under the dots: switches for metered and trusted, its QR code for a phone to join, its IP settings
// and forgetting it.
Expandable {
    id: root

    // Whether the more options are unfolded, and which of their boxes: "share", "ip" or nothing.
    property bool more: false
    property string box: ""

    required property var network
    readonly property bool busy: Network.busySsid === network.name
    readonly property bool hasError: Network.errorSsid === network.name
    readonly property bool metered: Network.isMetered(network)
    readonly property bool trusted: Network.isTrusted(network)
    readonly property string uuid: Network.savedWifi[network.name]?.uuid ?? ""

    readonly property string zone: Network.savedWifi[network.name]?.zone ?? ""

    expanded: more
    // Folding closes the boxes too, so a shared password goes with them, and calms an armed Forget.
    onMoreChanged: {
        if (!more) {
            box = "";
            forgetRow.armed = false;
        }
    }
    // A forgotten network has no more options.
    onUuidChanged: {
        if (uuid === "") {
            more = false;
            box = "";
        }
    }

    /**
     * Unfolds a box, or folds it when it is already open.
     * @param {string} name  "share" or "ip"
     */
    function toggle(name) {
        box = box === name ? "" : name;
    }

    header: ItemRow {
        width: root.width
        icon: Icons.wifi(root.network.signalStrength)
        title: root.network.name
        highlighted: root.network.connected
        interactive: !root.network.connected
        subtitleColor: root.hasError ? Theme.error : Theme.muted
        subtitle: {
            if (root.busy)
                return I18n.t("status.connecting");
            const marks = [root.trusted ? I18n.t("wifi.trustedShort") : "", root.metered ? I18n.t("wifi.meteredShort") : ""];
            const suffix = marks.filter(Boolean).map(mark => ` · ${mark}`).join("");
            if (root.network.connected)
                return I18n.t("wifi.connectedWith", {
                    security: Network.securityLabel(root.network)
                }) + suffix;
            if (root.network.known)
                return I18n.t("wifi.savedWith", {
                    security: Network.securityLabel(root.network)
                }) + suffix;
            return Network.securityLabel(root.network);
        }
        onClicked: Network.activate(root.network)

        trailing: [
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.network.known
                icon: Icons.more
                iconColor: root.more ? Theme.accent : Theme.muted
                tooltip: I18n.t("wifi.moreOptions")
                onClicked: root.more = !root.more
            },
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.network.connected
                icon: Icons.close
                iconColor: Theme.muted
                tooltip: I18n.t("wifi.disconnect")
                onClicked: Network.disconnectActive()
            },
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                visible: Network.needsPassword(root.network) && !root.network.known
                rightPadding: Theme.px(6)
                text: Icons.lock
                color: Theme.dim
                font.pixelSize: Theme.iconSizeSmall
            }
        ]
    }

    // Metered: nothing downloads in the background on this network.
    ItemRow {
        width: root.contentWidth
        visible: root.uuid !== ""
        icon: Icons.metered
        iconColor: Theme.muted
        title: I18n.t("wifi.metered")
        onClicked: Network.setMetered(root.network, !root.metered)

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: root.metered
            onToggled: Network.setMetered(root.network, !root.metered)
        }
    }

    // Trusted: the firewall lets a paired phone in through KDE Connect. A zone set by hand stays as it is.
    ItemRow {
        width: root.contentWidth
        visible: root.uuid !== ""
        icon: Icons.trusted
        iconColor: Theme.muted
        title: I18n.t("wifi.trusted")
        subtitle: Network.canTrust(root.network) ? "" : I18n.t("wifi.trustedOtherZone", {
            zone: root.zone
        })
        interactive: Network.canTrust(root.network)
        onClicked: Network.setTrusted(root.network, !root.trusted)

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: root.trusted
            active: Network.canTrust(root.network)
            onToggled: Network.setTrusted(root.network, !root.trusted)
        }
    }

    ListRow {
        width: root.contentWidth
        visible: root.uuid !== "" && Network.isSupported(root.network)
        icon: Icons.qrCode
        iconColor: Theme.muted
        text: I18n.t("wifi.shareNetwork")
        trailingIcon: root.box === "share" ? Icons.chevronUp : Icons.chevronDown
        onClicked: root.toggle("share")
    }

    // Made only while unfolded, so closed rows read nothing and a shared password goes with its box.
    Loader {
        active: root.box === "share"
        visible: active
        width: root.contentWidth

        sourceComponent: WifiShare {
            network: root.network
            uuid: root.uuid
        }
    }

    ListRow {
        width: root.contentWidth
        visible: root.uuid !== ""
        icon: Icons.settings
        iconColor: Theme.muted
        text: I18n.t("wifi.ipSettings")
        trailingIcon: root.box === "ip" ? Icons.chevronUp : Icons.chevronDown
        onClicked: root.toggle("ip")
    }

    Loader {
        active: root.box === "ip"
        visible: active
        width: root.contentWidth

        sourceComponent: IpSettings {
            uuid: root.uuid
            active: root.network.connected
        }
    }

    // The first click asks for a second, as a forgotten network's password is gone.
    ItemRow {
        id: forgetRow

        property bool armed: false

        width: root.contentWidth
        visible: root.network.known
        icon: Icons.trash
        iconColor: armed ? Theme.error : Theme.muted
        title: armed ? I18n.t("common.clickAgain") : I18n.t("wifi.forget")
        onClicked: {
            if (armed) {
                armed = false;
                Network.forget(root.network);
            } else {
                armed = true;
                disarm.restart();
            }
        }

        Timer {
            id: disarm
            interval: 3000
            onTriggered: forgetRow.armed = false
        }
    }
}
