import QtQuick
import qs.config
import qs.components
import qs.services

// One Wi-Fi network: a click connects to it. A saved one can be marked metered and forgotten, the connected
// one disconnected; under it unfold either its QR code, for a phone to join, or its IP settings.
Expandable {
    id: root

    // What is unfolded: "share", "ip" or nothing.
    property string box: ""

    required property var network
    readonly property bool busy: Network.busySsid === network.name
    readonly property bool hasError: Network.errorSsid === network.name
    readonly property bool metered: Network.isMetered(network)
    readonly property string uuid: Network.savedMetered[network.name]?.uuid ?? ""

    expanded: box !== ""
    // A forgotten network has neither box, nor the buttons that would fold one.
    onUuidChanged: {
        if (uuid === "")
            box = "";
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
            const suffix = root.metered ? ` · ${I18n.t("wifi.meteredShort")}` : "";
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
            // Metered: nothing downloads in the background on this network.
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.network.known && Network.savedMetered[root.network.name] !== undefined
                icon: Icons.metered
                iconColor: root.metered ? Theme.accent : Theme.dim
                tooltip: I18n.t(root.metered ? "wifi.meteredOn" : "wifi.meteredOff")
                onClicked: Network.setMetered(root.network, !root.metered)
            },
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.uuid !== "" && Network.isSupported(root.network)
                icon: Icons.qrCode
                iconColor: root.box === "share" ? Theme.accent : Theme.muted
                tooltip: I18n.t("wifi.shareNetwork")
                onClicked: root.toggle("share")
            },
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.uuid !== ""
                icon: Icons.settings
                iconColor: root.box === "ip" ? Theme.accent : Theme.muted
                tooltip: I18n.t("wifi.ipSettings")
                onClicked: root.toggle("ip")
            },
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.network.connected
                icon: Icons.close
                iconColor: Theme.muted
                tooltip: I18n.t("wifi.disconnect")
                onClicked: Network.disconnectActive()
            },
            DeleteButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.network.known
                label: I18n.t("wifi.forget")
                onConfirmed: Network.forget(root.network)
            },
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                visible: Network.needsPassword(root.network) && !root.network.known
                rightPadding: 6
                text: Icons.lock
                color: Theme.dim
                font.pixelSize: Theme.iconSizeSmall
            }
        ]
    }

    // Made only while unfolded, so closed rows read nothing and a shared password goes with its box.
    Loader {
        active: root.box === "share"
        width: root.contentWidth

        sourceComponent: WifiShare {
            network: root.network
            uuid: root.uuid
        }
    }

    Loader {
        active: root.box === "ip"
        width: root.contentWidth

        sourceComponent: IpSettings {
            uuid: root.uuid
            active: root.network.connected
        }
    }
}
