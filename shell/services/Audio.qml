pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.base
import qs.config

// Volumes: an output's, and an application's playing, go up to 150% with over-amplification, a microphone's
// to 100%. A volume is the loudest channel's, so with the balance off the centre the quieter side shows less,
// and a change of volume scales every channel alike, keeping the balance.
Singleton {
    id: root

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property bool ready: sink?.ready ?? false
    readonly property real volume: levelOf(sink)
    readonly property real maxVolume: Settings.overAmplification ? 1.5 : 1
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property bool sourceMuted: source?.audio?.muted ?? false

    readonly property var sinks: audioNodes(n => n.type === PwNodeType.AudioSink)
    readonly property var sources: audioNodes(n => n.type === PwNodeType.AudioSource)
    // Playback streams also have isSink == true, so they are recognized by type. The shell's own sounds last a
    // moment and are no application to set a volume for.
    readonly property var playbackStreams: audioNodes(n => n.type === PwNodeType.AudioOutStream && n.name !== Sounds.streamName)
    readonly property var recordingStreams: audioNodes(n => n.type === PwNodeType.AudioInStream)

    // Active port of each device, by node name. PipeWire nodes do not carry it, so pactl provides it.
    property var activePorts: ({})
    // Built-in devices, the ones on the PCI bus, by node name: whether the active port has a jack, which reports
    // what is plugged in. A USB device names its ports as a built-in card does, a USB microphone's
    // "analog-input-mic" too, so only these are named by their port.
    property var builtIn: ({})
    // Translation keys for ports of built-in sound cards; other devices keep their own names.
    readonly property var portNames: ({
            "analog-output-speaker": "audio.port.speakers",
            "analog-output-headphones": "audio.port.headphones",
            "analog-output-lineout": "audio.port.lineOut",
            "analog-input-internal-mic": "audio.port.internalMic",
            "analog-input-headset-mic": "audio.port.wiredMic",
            "analog-input-linein": "audio.port.lineIn"
        })

    /**
     * Returns audio nodes accepted by a predicate, sorted by name.
     * @param {function} predicate  test applied to each node
     * @returns {list}
     */
    function audioNodes(predicate) {
        return Pipewire.nodes.values.filter(n => n.audio && predicate(n)).sort((a, b) => displayName(a).localeCompare(displayName(b)));
    }

    /**
     * Returns a readable name for a node.
     * @param {PwNode} node  node to name
     * @returns {string}
     */
    function displayName(node) {
        if (!node)
            return "";
        if (node.isStream)
            return node.properties?.["application.name"] || node.nickname || node.name;
        const port = node.name in builtIn ? activePorts[node.name] ?? "" : "";
        // A plain microphone port is the jack's on most cards, but some, as on a MacBook, call the built-in one
        // so; that one has no jack.
        if (port === "analog-input-mic")
            return I18n.t(builtIn[node.name] ? "audio.port.wiredMic" : "audio.port.internalMic");
        if (portNames[port])
            return I18n.t(portNames[port]);
        if (port.startsWith("hdmi-output") || port.startsWith("iec958"))
            return I18n.t("audio.port.hdmi");
        return node.description || node.nickname || node.name;
    }

    /** Reads the active port of every sound device. */
    function refreshPorts() {
        if (!portReader.running)
            portReader.running = true;
    }

    /**
     * The highest volume a node may take.
     * @param {PwNode} node  a node
     * @returns {real} maxVolume for an output or a playing application, 1 otherwise
     */
    function limitOf(node) {
        return node?.type === PwNodeType.AudioSink || node?.type === PwNodeType.AudioOutStream ? maxVolume : 1;
    }

    /**
     * A node's volume, its loudest channel's.
     * @param {PwNode} node  a node
     * @returns {real}
     */
    function levelOf(node) {
        const volumes = node?.audio?.volumes ?? [];
        return volumes.length > 0 ? Math.max(...volumes) : node?.audio?.volume ?? 0;
    }

    /**
     * Sets a node's volume for the user: a change to above zero turns muting off.
     * @param {PwNode} node  target node
     * @param {real} value  new volume
     */
    function setNodeVolume(node, value) {
        if (!node?.audio)
            return;
        // Half a percent: a step down to zero can leave a float remainder above it.
        if (scaleVolume(node, value) >= 0.005 && node.audio.muted)
            node.audio.muted = false;
    }

    /**
     * Sets a node's volume within its limit, every channel scaled alike so the balance stays; muting stays as it is.
     * @param {PwNode} node  target node
     * @param {real} value  new volume
     * @returns {real} the volume set
     */
    function scaleVolume(node, value) {
        const target = Math.max(0, Math.min(limitOf(node), value));
        const volumes = node.audio.volumes;
        const top = levelOf(node);
        if (volumes.length > 1 && top > 0 && volumes.some(v => v !== top))
            node.audio.volumes = volumes.map(v => v * target / top);
        else
            node.audio.volume = target;
        return target;
    }

    /**
     * An output's balance, from the left side's channels to the right side's.
     * @param {PwNode} node  an output
     * @returns {real} -1 all left, 0 even, 1 all right
     */
    function balanceOf(node) {
        const side = name => (node?.audio?.channels ?? []).map((c, i) => PwAudioChannel.toString(c).includes(name) ? node.audio.volumes[i] : -1).filter(v => v >= 0);
        const left = side("Left");
        const right = side("Right");
        if (left.length === 0 || right.length === 0)
            return 0;
        const l = Math.max(...left);
        const r = Math.max(...right);
        return l === r ? 0 : l > r ? r / l - 1 : 1 - l / r;
    }

    /**
     * Sets an output's balance, the louder side keeping the volume.
     * @param {PwNode} node  an output
     * @param {real} balance  -1 all left, 0 even, 1 all right
     */
    function setBalance(node, balance) {
        if (!node?.audio)
            return;
        const top = levelOf(node);
        node.audio.volumes = node.audio.channels.map(c => {
            const name = PwAudioChannel.toString(c);
            return name.includes("Left") ? top * Math.min(1, 1 - balance) : name.includes("Right") ? top * Math.min(1, 1 + balance) : top;
        });
    }

    /**
     * Toggles mute on a node.
     * @param {PwNode} node  target node
     */
    function toggleNodeMute(node) {
        if (node?.audio)
            node.audio.muted = !node.audio.muted;
    }

    /**
     * Sets the default output volume.
     * @param {real} value  new volume, up to maxVolume
     */
    function setVolume(value) {
        setNodeVolume(sink, value);
    }

    /**
     * Changes the default output volume by a delta.
     * @param {real} delta  amount to add
     */
    function changeVolume(delta) {
        setVolume(volume + delta);
    }

    /**
     * Makes a node the default output.
     * @param {PwNode} node  output node
     */
    function selectSink(node) {
        Pipewire.preferredDefaultAudioSink = node;
    }

    /**
     * Makes a node the default input.
     * @param {PwNode} node  input node
     */
    function selectSource(node) {
        Pipewire.preferredDefaultAudioSource = node;
    }

    // PipeWire exposes properties only for tracked nodes.
    PwObjectTracker {
        objects: [root.sink, root.source].filter(n => n)
    }

    // Over-amplification turned off brings what is above 100% down to it.
    Connections {
        target: Settings
        function onOverAmplificationChanged() {
            if (Settings.overAmplification)
                return;
            for (const node of [...root.sinks, ...root.playbackStreams])
                if (root.levelOf(node) > 1)
                    root.scaleVolume(node, 1);
        }
    }

    IpcHandler {
        target: "audio"

        // For the volume and mute keys, which show the indicator: stepVolume 0.05 / stepVolume -0.05.
        function stepVolume(delta: real): void {
            root.changeVolume(delta);
            Indicator.show("volume");
            Sounds.play("volume", "audio-volume-change");
        }
        function toggleMute(): void {
            root.toggleNodeMute(root.sink);
            Indicator.show("volume");
        }
        function toggleMicrophone(): void {
            root.toggleNodeMute(root.source);
            Indicator.show("microphone");
        }
        function selectSink(name: string): bool {
            const node = root.sinks.find(n => n.name === name);
            if (node)
                root.selectSink(node);
            return node !== undefined;
        }
        function selectSource(name: string): bool {
            const node = root.sources.find(n => n.name === name);
            if (node)
                root.selectSource(node);
            return node !== undefined;
        }
        function describe(): string {
            const nodeInfo = n => ({
                        name: n.name,
                        label: root.displayName(n),
                        volume: n.audio?.volume,
                        muted: n.audio?.muted
                    });
            return JSON.stringify({
                sink: root.sink?.name,
                source: root.source?.name,
                sinks: root.sinks.map(nodeInfo),
                sources: root.sources.map(nodeInfo),
                streams: root.playbackStreams.map(nodeInfo)
            });
        }
    }

    Process {
        id: portReader

        // The C locale keeps descriptions out of the way: pactl writes translated ones as invalid JSON.
        command: ["sh", "-c", "LC_ALL=C pactl -f json list sinks; echo; LC_ALL=C pactl -f json list sources"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                const ports = {};
                const pci = {};
                for (const line of text.split("\n")) {
                    if (line.trim() === "")
                        continue;
                    try {
                        for (const device of JSON.parse(line)) {
                            if (device.active_port)
                                ports[device.name] = device.active_port;
                            if (device.properties?.["device.bus"] === "pci")
                                pci[device.name] = (device.ports ?? []).some(p => p.name === device.active_port && p.availability !== "availability unknown");
                        }
                    } catch (e) {
                        console.warn(log, "unreadable pactl output");
                    }
                }
                root.activePorts = ports;
                root.builtIn = pci;
            }
        }
    }

    // Plugging headphones into the jack switches the port, so changes are followed as they happen.
    EventSubscription {
        stream: "audio"
        onEvent: line => {
            if (/ on (sink|source|card) /.test(line))
                portDelay.restart();
        }
    }

    Timer {
        id: portDelay
        interval: 300
        onTriggered: root.refreshPorts()
    }

    LoggingCategory {
        id: log
        name: "hyprdora.audio"
    }
}
