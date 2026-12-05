import QtQuick
import Quickshell.Io
import Quickshell.Networking as QsNet
import qs.config
import qs.components

// A saved Wi-Fi network as a QR code that a phone's camera joins, with its name and password under it, as
// GNOME shares a network. The password is read from NetworkManager and handed to qrencode on standard input;
// it lives only in this item, which exists only while the box is open, and is never written anywhere.
Column {
    id: root

    required property var network
    required property string uuid

    // The QR code as an SVG data URL and its width in modules, the password as shown under it, and what went
    // wrong.
    property string code: ""
    property int modules: 0
    property string password: ""
    property string error: ""

    readonly property bool open: network.security === QsNet.WifiSecurityType.Open || network.security === QsNet.WifiSecurityType.Owe

    spacing: Theme.px(6)
    topPadding: Theme.px(6)
    bottomPadding: Theme.px(6)

    /**
     * Escapes a value of the Wi-Fi QR format, where \ ; , : and " are special.
     * @param {string} text  network name or password
     * @returns {string}
     */
    function escaped(text) {
        return text.replace(/([\\;,:"])/g, "\\$1");
    }

    /**
     * The text a phone reads from the code: WIFI:T:<type>;S:<name>;P:<password>;H:true;; as GNOME, Android and
     * iOS write it. The type is the saved profile's, as GNOME takes it: SAE for a WPA3-only profile, WPA for
     * any other with a password, so a WPA2/WPA3 router stays joinable by phones without WPA3.
     * @param {string} keyManagement  the profile's key-mgmt, such as wpa-psk or sae
     * @param {bool} hidden  whether the network hides its name
     * @returns {string}
     */
    function payload(keyManagement, hidden) {
        const type = open ? "nopass" : keyManagement === "sae" ? "SAE" : "WPA";
        let text = `WIFI:T:${type};S:${escaped(network.name)};`;
        if (!open)
            text += `P:${escaped(password)};`;
        if (hidden)
            text += "H:true;";
        return text + ";";
    }

    // One line each: whether the network is hidden, then its key management and password (unescaped; a
    // pre-shared key has no line break). nmcli asks NetworkManager for the secret, which it gives the user at
    // the computer.
    Process {
        id: reader

        property bool started: false

        running: true
        command: ["nmcli", "--show-secrets", "--escape", "no", "--get-values", root.open ? "802-11-wireless.hidden" : "802-11-wireless.hidden,802-11-wireless-security.key-mgmt,802-11-wireless-security.psk", "connection", "show", "uuid", root.uuid]
        stdout: StdioCollector {
            id: readerOutput
        }
        onStarted: started = true
        // A program that cannot start never exits.
        onRunningChanged: {
            if (!running && !started)
                root.error = I18n.t("wifi.share.noPassword");
        }
        onExited: code => {
            const lines = readerOutput.text.split("\n");
            root.password = root.open ? "" : lines[2] ?? "";
            if (code !== 0 || (!root.open && root.password === "")) {
                root.error = I18n.t("wifi.share.noPassword");
                return;
            }
            encoder.text = root.payload(lines[1] ?? "", lines[0] === "yes");
            encoder.running = true;
        }
    }

    Process {
        id: encoder

        property string text: ""
        property bool started: false

        command: ["qrencode", "--type", "SVG", "--output", "-"]
        stdinEnabled: true
        onStarted: {
            started = true;
            write(text);
            text = "";
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            id: encoderOutput
        }
        onRunningChanged: {
            if (!running && !started) {
                text = "";
                root.error = I18n.t("wifi.share.failed");
            }
        }
        onExited: code => {
            // qrencode's SVG measures itself in modules, quiet zone included: viewBox="0 0 N N".
            const modules = Number(/viewBox="0 0 (\d+) \d+"/.exec(encoderOutput.text)?.[1] ?? 0);
            if (code === 0 && modules > 0) {
                root.modules = modules;
                root.code = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(encoderOutput.text)}`;
            } else {
                root.error = I18n.t("wifi.share.failed");
            }
        }
    }

    ErrorBanner {
        width: parent.width
        text: root.error
    }

    // Dark on white whatever the theme, as cameras read a code best that way; qrencode's own white margin is
    // the quiet zone a camera needs. Each module a whole number of pixels, so none is drawn wider than another.
    Image {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.code !== ""
        readonly property int size: root.modules > 0 ? Math.floor(Theme.px(180) / root.modules) * root.modules : 0
        width: size
        height: size
        sourceSize: Qt.size(size, size)
        source: root.code
        smooth: false
        // The image holds the password: nothing keeps it once the box is gone.
        cache: false
    }

    Label {
        width: parent.width
        visible: root.code !== ""
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: Theme.muted
        font.pixelSize: Theme.fontSizeSmall
        text: I18n.t("wifi.share.hint")
    }

    Label {
        width: parent.width
        visible: root.code !== "" && !root.open
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WrapAnywhere
        // Shown as typed, never as markup.
        textFormat: Text.PlainText
        text: I18n.t("wifi.share.password", {
            password: root.password
        })
    }
}
