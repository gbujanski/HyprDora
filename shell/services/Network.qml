pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking as QsNet
import qs.base
import qs.config

ConnectionService {
    id: root

    readonly property var wifiDevice: QsNet.Networking.devices.values.find(d => d.type === QsNet.DeviceType.Wifi) ?? null
    readonly property bool hasDevice: wifiDevice !== null
    readonly property var activeNetwork: wifiDevice?.networks.values.find(n => n.connected) ?? null

    readonly property bool wifiEnabled: QsNet.Networking.wifiEnabled
    readonly property bool hardwareEnabled: QsNet.Networking.wifiHardwareEnabled
    // A card that can be switched on: there and not blocked by a hardware switch.
    readonly property bool available: hasDevice && hardwareEnabled
    readonly property bool connected: activeNetwork !== null
    readonly property string ssid: activeNetwork?.name ?? ""
    readonly property real signal: activeNetwork?.signalStrength ?? 0
    // The Wi-Fi card is the hotspot rather than on a network.
    readonly property bool hotspotActive: wifiDevice?.mode === QsNet.WifiDeviceMode.AccessPoint
    // The key management the running hotspot has, "none" without any, empty until it is read. One turned on
    // outside the shell can be open or have WEP, which is as good as open; nm-connect.py takes the same two
    // as secured.
    property string hotspotSecurity: ""
    readonly property bool hotspotSecured: hotspotActive && ["wpa-psk", "sae"].includes(hotspotSecurity)
    readonly property bool hotspotUnsecured: hotspotActive && hotspotSecurity !== "" && !hotspotSecured

    // The state in one line, an icon and a tooltip, for the bar and the action center's tile.
    stateBusy: busySsid !== ""
    missingText: hasDevice ? "" : I18n.t("wifi.noAdapter")
    stateBlocked: !hardwareEnabled
    blockedText: I18n.t("wifi.tile.blocked")
    stateOn: wifiEnabled
    offText: I18n.t("wifi.tile.off")
    connectedName: hotspotActive ? I18n.t("hotspot.title") : connected ? ssid : ""
    idleText: I18n.t("wifi.notConnected")
    statusIcon: hotspotActive ? Icons.hotspot : connected ? Icons.wifi(signal) : Icons.wifiOff
    statusTooltip: hotspotActive ? I18n.t(hotspotUnsecured ? "hotspot.tooltipUnsecured" : "hotspot.tooltip", {
        ssid: hotspot.ssid ?? ""
    }) : busySsid !== "" ? I18n.t("wifi.connectingTo", {
        ssid: busySsid
    }) : connected ? `${ssid} (${Math.round(signal * 100)}%)` : wifiEnabled ? I18n.t("wifi.notConnected") : I18n.t("wifi.off")

    // Current network, then saved ones, then strongest signal (rounded, so the list does not
    // jump on small fluctuations).
    readonly property var networks: {
        const list = wifiDevice?.networks.values.filter(n => n.name !== "") ?? [];
        const rank = n => (n.connected ? 2 : n.known ? 1 : 0);
        const level = n => Math.round(n.signalStrength * 4);
        return list.sort((a, b) => rank(b) - rank(a) || level(b) - level(a) || a.name.localeCompare(b.name));
    }

    // Scanning uses power, so it runs only while the Wi-Fi page is open.
    property bool scanRequested: false
    readonly property bool scanning: wifiDevice?.scannerEnabled ?? false
    // Connected to a network at all, over Wi-Fi or a cable.
    readonly property bool online: connected || Wired.connected

    // Metered ("taryfowe") connections: the system downloads nothing in the background on them. NetworkManager
    // guesses it for an Android hotspot; any saved network can be marked by hand, since a router with a SIM
    // card does not say so. metered is the current connection's state.
    property bool metered: false
    // Each saved Wi-Fi network's own settings by SSID: { uuid, metered: "yes" | "no" | "unknown", zone }, the
    // zone being the firewall zone NetworkManager puts it in ("" for the default one).
    property var savedWifi: ({})
    // The saved hotspot profile, { uuid, ssid }, empty until one is made; it is not among savedWifi.
    property var hotspot: ({})

    /**
     * Whether a network counts as metered: its own setting, or NetworkManager's guess while connected.
     * @param {object} network  Wi-Fi network
     * @returns {bool}
     */
    function isMetered(network) {
        const value = savedWifi[network.name]?.metered ?? "unknown";
        if (value !== "unknown")
            return value === "yes";
        return network.connected && metered;
    }

    /**
     * Marks a saved network as metered or not, for good.
     * @param {object} network  saved Wi-Fi network
     * @param {bool} on  metered
     */
    function setMetered(network, on) {
        modifySaved(network, "connection.metered", on ? "yes" : "no", {
            metered: on ? "yes" : "no"
        });
    }

    /**
     * Whether a saved network is trusted: in the firewall's home zone, the only one where KDE Connect's
     * ports are open.
     * @param {object} network  Wi-Fi network
     * @returns {bool}
     */
    function isTrusted(network) {
        return savedWifi[network.name]?.zone === "home";
    }

    /**
     * Whether a saved network can be marked trusted: it is in the default zone or the home zone, not in one
     * set by hand, which marking would overwrite.
     * @param {object} network  saved Wi-Fi network
     * @returns {bool}
     */
    function canTrust(network) {
        const zone = savedWifi[network.name]?.zone ?? "";
        return zone === "" || zone === "home";
    }

    /**
     * Marks a saved network as trusted or not; NetworkManager moves a connected one to its zone at once.
     * @param {object} network  saved Wi-Fi network
     * @param {bool} on  trusted
     */
    function setTrusted(network, on) {
        if (!canTrust(network))
            return;
        modifySaved(network, "connection.zone", on ? "home" : "", {
            zone: on ? "home" : ""
        });
    }

    /**
     * Changes one setting of a saved network's connection, and shows it before nmcli has written it.
     * @param {object} network  saved Wi-Fi network
     * @param {string} setting  nmcli's name for it
     * @param {string} value  its new value
     * @param {object} shown  the same change in savedWifi's terms
     */
    function modifySaved(network, setting, value, shown) {
        const saved = savedWifi[network.name];
        if (!saved)
            return;
        savedWifi = Object.assign({}, savedWifi, {
            [network.name]: Object.assign({}, saved, shown)
        });
        pendingWrites = [...pendingWrites, ["nmcli", "connection", "modify", saved.uuid, setting, value]];
        writeNext();
    }

    // Changes waiting for nmcli, one at a time, so a quick second click is not lost.
    property var pendingWrites: []

    /** Writes the next waiting change, unless one is being written. */
    function writeNext() {
        if (savedWriter.running || pendingWrites.length === 0)
            return;
        savedWriter.command = pendingWrites[0];
        pendingWrites = pendingWrites.slice(1);
        savedWriter.running = true;
    }

    // A read that started before a change was written may show the old value: it is read again after.
    property bool savedStale: false

    /** Reads the saved networks again, after the read already under way if there is one. */
    function readSaved() {
        if (savedCheck.running)
            savedStale = true;
        else
            savedCheck.running = true;
    }

    /** Reads the hotspot again after the shell turned it on, and forgets the security it had before. */
    function refreshHotspot() {
        hotspotSecurity = "";
        readSaved();
    }

    onScanRequestedChanged: applyScanner()
    onWifiDeviceChanged: applyScanner()

    /** Starts or stops scanning according to scanRequested. */
    function applyScanner() {
        if (wifiDevice)
            wifiDevice.scannerEnabled = scanRequested;
    }

    // Form and connection state. promptSsid is the network whose password form is shown.
    property string promptSsid: ""
    property bool hiddenPrompt: false
    property string busySsid: ""
    property string errorSsid: ""
    property string errorMessage: ""

    /**
     * Turns Wi-Fi on or off.
     * @param {bool} enabled  new state
     */
    function setWifiEnabled(enabled) {
        QsNet.Networking.wifiEnabled = enabled;
    }

    /**
     * Tells whether a network requires a password.
     * @param {WifiNetwork} network  network to check
     * @returns {bool}
     */
    function needsPassword(network) {
        return network.security !== QsNet.WifiSecurityType.Open && network.security !== QsNet.WifiSecurityType.Owe;
    }

    /**
     * Tells whether the form can handle a network's security. Only shared-key modes are supported; EAP and WEP need nmcli or nmtui.
     * @param {WifiNetwork} network  network to check
     * @returns {bool}
     */
    function isSupported(network) {
        switch (network.security) {
        case QsNet.WifiSecurityType.Open:
        case QsNet.WifiSecurityType.Owe:
        case QsNet.WifiSecurityType.Sae:
        case QsNet.WifiSecurityType.Wpa2Psk:
        case QsNet.WifiSecurityType.WpaPsk:
            return true;
        default:
            return false;
        }
    }

    /**
     * Returns a readable security type.
     * @param {WifiNetwork} network  network to describe
     * @returns {string}
     */
    function securityLabel(network) {
        switch (network.security) {
        case QsNet.WifiSecurityType.Open:
            return I18n.t("wifi.security.open");
        case QsNet.WifiSecurityType.Owe:
            return I18n.t("wifi.security.owe");
        case QsNet.WifiSecurityType.Sae:
            return "WPA3";
        case QsNet.WifiSecurityType.Wpa2Psk:
            return "WPA2";
        case QsNet.WifiSecurityType.WpaPsk:
            return "WPA";
        case QsNet.WifiSecurityType.Wpa2Eap:
        case QsNet.WifiSecurityType.WpaEap:
        case QsNet.WifiSecurityType.Wpa3SuiteB192:
            return I18n.t("wifi.security.enterprise");
        case QsNet.WifiSecurityType.StaticWep:
        case QsNet.WifiSecurityType.DynamicWep:
            return "WEP";
        default:
            return I18n.t("wifi.security.unknown");
        }
    }

    /** Clears the connection error. */
    function clearError() {
        errorSsid = "";
        errorMessage = "";
    }

    /** Closes the password form. */
    function closePrompt() {
        promptSsid = "";
        hiddenPrompt = false;
    }

    /**
     * Ends a connection attempt with an error.
     * @param {string} ssid  affected network
     * @param {string} message  user message
     */
    function fail(ssid, message) {
        busySsid = "";
        errorSsid = ssid;
        errorMessage = message;
    }

    /**
     * Handles a click on a network in the list.
     * @param {WifiNetwork} network  clicked network
     */
    function activate(network) {
        clearError();
        closePrompt();
        if (network.connected)
            return;
        if (network.known) {
            connectKnown(network);
        } else if (!isSupported(network)) {
            fail(network.name, I18n.t("wifi.error.unsupported"));
        } else if (needsPassword(network)) {
            promptSsid = network.name;
        } else {
            connectNew(network.name, "", false);
        }
    }

    /**
     * Connects to a saved network and watches the result.
     * @param {WifiNetwork} network  saved network
     */
    function connectKnown(network) {
        busySsid = network.name;
        knownWatcher.sawConnecting = false;
        knownWatcher.network = network;
        knownTimeout.restart();
        network.connect();
    }

    /**
     * Connects to a new network through the helper.
     * @param {string} ssid  network name
     * @param {string} password  password, may be empty
     * @param {bool} hidden  whether the network is hidden
     */
    function connectNew(ssid, password, hidden) {
        if (helper.running)
            return;
        clearError();
        closePrompt();
        busySsid = ssid;
        helper.pendingRequest = JSON.stringify({
            ssid: ssid,
            password: password,
            hidden: hidden
        });
        helper.resultReceived = false;
        helper.running = true;
    }

    /** Disconnects from the current network. */
    function disconnectActive() {
        clearError();
        activeNetwork?.disconnect();
    }

    /**
     * Removes a saved network.
     * @param {WifiNetwork} network  network to forget
     */
    function forget(network) {
        clearError();
        network.forget();
    }

    /**
     * Maps a helper result to a user message.
     * @param {object} result  parsed helper output
     * @returns {string}
     */
    function messageForHelper(result) {
        switch (result.reason) {
        case "wrong_password":
            return I18n.t("wifi.error.wrongPassword");
        case "not_found":
            return I18n.t("wifi.error.notFound");
        case "timeout":
            return I18n.t("wifi.error.timeout");
        case "rejected":
            return I18n.t("wifi.error.rejected");
        case "no_device":
            return I18n.t("wifi.error.noDevice");
        default:
            return I18n.t("wifi.error.failed");
        }
    }

    Process {
        id: helper

        property string pendingRequest: ""
        property bool resultReceived: false

        // It ends with the shell, as the shell's service leaves processes running across a restart.
        command: ["setpriv", "--pdeathsig", "TERM", "python3", "-I", Quickshell.shellPath("scripts/nm-connect.py")]
        stdinEnabled: true

        // The request contains the password: it goes only through stdin and is never stored.
        onStarted: {
            write(pendingRequest + "\n");
            pendingRequest = "";
        }

        stdout: SplitParser {
            onRead: line => {
                helper.resultReceived = true;
                const ssid = root.busySsid;
                try {
                    const result = JSON.parse(line);
                    if (result.ok)
                        root.busySsid = "";
                    else
                        root.fail(ssid, root.messageForHelper(result));
                    console.debug(log, "Wi-Fi helper result:", result.ok ? "ok" : result.reason, result.activeReason ?? "", result.deviceReason ?? "");
                } catch (e) {
                    root.fail(ssid, I18n.t("wifi.error.failed"));
                }
            }
        }

        onExited: {
            if (!resultReceived && root.busySsid !== "")
                root.fail(root.busySsid, I18n.t("wifi.error.failed"));
        }
    }

    QtObject {
        id: knownWatcher
        property var network: null
        property bool sawConnecting: false
    }

    Connections {
        target: knownWatcher.network
        ignoreUnknownSignals: true

        function onStateChanged() {
            const network = knownWatcher.network;
            if (network.state === QsNet.NetworkState.Connecting) {
                knownWatcher.sawConnecting = true;
            } else if (network.state === QsNet.NetworkState.Connected) {
                root.finishKnown();
            } else if (network.state === QsNet.NetworkState.Disconnected && knownWatcher.sawConnecting) {
                const badSecret = network.nmReason === QsNet.NMConnectionStateReason.NoSecrets || network.nmReason === QsNet.NMConnectionStateReason.LoginFailed;
                const ssid = network.name;
                root.finishKnown();
                root.fail(ssid, badSecret ? I18n.t("wifi.error.savedPassword") : I18n.t("wifi.error.failed"));
            }
        }
    }

    Timer {
        id: knownTimeout
        interval: 45000
        onTriggered: {
            const ssid = knownWatcher.network?.name ?? "";
            root.finishKnown();
            root.fail(ssid, I18n.t("wifi.error.timeout"));
        }
    }

    /** Stops watching a saved-network connection. */
    function finishKnown() {
        knownTimeout.stop();
        knownWatcher.network = null;
        busySsid = "";
    }

    IpcHandler {
        target: "network"

        function describe(): string {
            return JSON.stringify({
                device: root.hasDevice,
                enabled: root.wifiEnabled,
                hardware: root.hardwareEnabled,
                ssid: root.ssid,
                metered: root.metered,
                savedWifi: root.savedWifi,
                hotspot: {
                    active: root.hotspotActive,
                    unsecured: root.hotspotUnsecured,
                    ssid: root.hotspot.ssid ?? ""
                },
                scanning: root.wifiDevice?.scannerEnabled ?? false,
                busy: root.busySsid,
                prompt: root.promptSsid,
                error: root.errorMessage,
                networks: root.networks.map(n => ({
                            name: n.name,
                            signal: Math.round(n.signalStrength * 100),
                            known: n.known,
                            connected: n.connected,
                            security: root.securityLabel(n)
                        }))
            });
        }
        // No password here: IPC call arguments are visible in the process list.
        function prompt(ssid: string): void {
            root.clearError();
            root.promptSsid = ssid;
        }
        function connectOpen(ssid: string): void {
            root.connectNew(ssid, "", false);
        }
    }

    // Whether NetworkManager stopped while the shell ran, as a restart of it does. Quickshell's networking
    // reads NetworkManager only at the shell's start, and would go on showing no networks once it is back.
    property bool managerStopped: false

    EventSubscription {
        stream: "network"
        onEvent: line => {
            savedDelay.restart();
            if (line === "NetworkManager is stopped") {
                root.managerStopped = true;
            } else if (line === "NetworkManager is running" && root.managerStopped) {
                root.managerStopped = false;
                ShellRestart.request("NetworkManager restarted");
            }
        }
    }

    Timer {
        id: savedDelay
        interval: 500
        onTriggered: root.readSaved()
    }

    // NetworkManager's overall state (1 yes and 3 guessed yes are metered), then each saved Wi-Fi network as
    // "uuid<TAB>active<TAB>security<TAB>metered<TAB>zone<TAB>mode<TAB>ssid", in nmcli's escaping, where a
    // backslash comes before a colon or a backslash in the name. Active is 1 or 0; the mode is "ap" for a
    // hotspot, and of several the one on is the hotspot. The security is the key management of a hotspot that
    // is on, asked of its card, as the saved profile may have changed since; "none" when there is none or it
    // cannot be read, empty for all else. The name comes last, as it may hold a tab.
    Process {
        id: savedCheck
        running: true
        command: ["sh", "-c", `export LC_ALL=C
            busctl get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.NetworkManager Metered 2>/dev/null
            active=$(nmcli -t -f UUID connection show --active)
            nmcli -t -f UUID,TYPE connection show | while IFS=: read -r uuid type; do
                [ "$type" = 802-11-wireless ] || continue
                case "$active" in *"$uuid"*) on=1 ;; *) on=0 ;; esac
                security=
                if [ $on = 1 ] && [ "$(nmcli -g 802-11-wireless.mode connection show "$uuid")" = ap ] && [ "$(nmcli -g GENERAL.STATE connection show "$uuid")" = activated ]; then
                    card=$(nmcli -g GENERAL.DBUS-PATH device show "$(nmcli -g GENERAL.DEVICES connection show "$uuid")")
                    security=$(busctl call org.freedesktop.NetworkManager "$card" org.freedesktop.NetworkManager.Device GetAppliedConnection u 0 2>/dev/null | grep -o '"key-mgmt" s "[a-z0-9-]*"' | cut -d '"' -f 4)
                    security=\${security:-none}
                fi
                printf '%s\t%s\t%s\t%s\n' "$uuid" "$on" "$security" "$(nmcli -g connection.metered,connection.zone,802-11-wireless.mode,802-11-wireless.ssid connection show "$uuid" | paste -sd '\t')"
            done`]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                root.metered = /^u [13]$/.test((lines[0] ?? "").trim());
                const saved = {};
                let hotspot = {};
                let hotspotSecurity = "";
                for (const line of lines.slice(1)) {
                    const [uuid, on, security, metered, zone, mode, ...name] = line.split("\t");
                    const ssid = name.join("\t");
                    if (!uuid || !ssid)
                        continue;
                    if (mode === "ap") {
                        if (hotspot.uuid === undefined || on === "1") {
                            hotspotSecurity = security;
                            hotspot = {
                                uuid: uuid,
                                ssid: ssid.replace(/\\(.)/g, "$1")
                            };
                        }
                    } else {
                        saved[ssid.replace(/\\(.)/g, "$1")] = {
                            uuid: uuid,
                            metered: metered || "unknown",
                            zone: zone
                        };
                    }
                }
                // A read that raced a change still being written would undo it on screen; the write's end
                // reads again.
                root.hotspot = hotspot;
                root.hotspotSecurity = hotspotSecurity;
                if (!savedWriter.running && root.pendingWrites.length === 0)
                    root.savedWifi = saved;
            }
        }
        onExited: {
            if (root.savedStale) {
                root.savedStale = false;
                running = true;
            }
        }
    }

    Process {
        id: savedWriter
        onExited: {
            root.readSaved();
            root.writeNext();
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.network"
    }
}
