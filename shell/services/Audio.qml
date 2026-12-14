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
    // Output ports of the built-in sound cards that can be used now: { key, card, device, port, name, monitor,
    // profile, output }. A card plays through one profile at a time, and a built-in card's analog outputs and a monitor's
    // HDMI or DisplayPort are in different ones, so a port outside the active profile has the profile that brings
    // it, keeping the card's input, and output, the part of that profile that names the new output.
    property var outputPorts: []
    readonly property var monitorOutputs: outputPorts.filter(p => p.monitor)
    // The outputs to choose from, by name: a built-in card's ports, whichever profile is active, so that a change of
    // profile leaves the list as it was, then every other output. { key, name, port } or { key, name, node }.
    readonly property var outputChoices: choicesOf(outputPorts, sinks)
    // Input ports of the built-in sound cards, of the active profile, which a change of profile keeps: { key, card,
    // device, port, name }. Its input is made again with the outputs, so they too stay listed meanwhile.
    property var inputPorts: []
    readonly property var inputChoices: choicesOf(inputPorts, sources)
    // The output and the input as the user chose them: a change of profile takes a moment, in which the old output
    // goes, WirePlumber falls back to another and the new one comes, so what is shown follows the choice, not those.
    readonly property string currentOutput: keyOf(sink, outputPorts)
    readonly property string currentInput: keyOf(source, inputPorts)
    readonly property string chosenOutput: change ? change.output : currentOutput
    readonly property string chosenInput: change ? change.input : currentInput
    // A change of output under way: { output, input, previous, reverting, device, profileOutput, port, sink, queued }.
    // previous is the output to go back to should it fail, sink the new output's node once pactl lists it.
    property var change: null
    // The last change failed, and the output chosen before came back.
    property bool changeFailed: false
    // A change came while pactl was being read.
    property bool portsStale: false
    // Whether pactl has been read once, so that outputPorts lists what is there.
    property bool portsRead: false
    // The sound card of each output and input, by node name.
    property var sinkCards: ({})
    // The ports of each output and input, by node name: a card may have several at once.
    property var nodePorts: ({})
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
     * A monitor's output by its port, numbered from the second, as a card has one for each display connector.
     * @param {string} port  hdmi-output-N
     * @returns {string}
     */
    function monitorName(port) {
        const number = parseInt(port.split("-").pop()) + 1;
        return number > 1 ? `${I18n.t("audio.port.hdmi")} ${number}` : I18n.t("audio.port.hdmi");
    }

    /**
     * The devices to choose from, by name: a built-in card's ports, whichever profile is active, so that a change of
     * profile leaves the list as it was, then every other device.
     * @param {list} ports  outputPorts or inputPorts
     * @param {list} nodes  the outputs or the inputs
     * @returns {list} { key, name, port } or { key, name, node }
     */
    function choicesOf(ports, nodes) {
        // A node of a card listed by its ports is one of them; one just made, which pactl has not read yet, by its
        // card's device, which the sound panel tracks while it lists them.
        const listed = n => n.name in sinkCards ? ports.some(p => p.card === sinkCards[n.name] && p.port === activePorts[n.name]) : n.ready && ports.some(p => p.device === String(n.properties["device.id"] ?? ""));
        return [...ports.map(p => ({
                        key: p.key,
                        name: p.name,
                        port: p
                    })), ...nodes.filter(n => !listed(n)).map(n => ({
                        key: n.name,
                        name: displayName(n),
                        node: n
                    }))].sort((a, b) => a.name.localeCompare(b.name));
    }

    /**
     * A node's key among the choices: its card's port playing, else its own name.
     * @param {PwNode} node  an output or an input
     * @param {list} ports  outputPorts or inputPorts
     * @returns {string}
     */
    function keyOf(node, ports) {
        if (!node)
            return "";
        return ports.find(p => p.card === sinkCards[node.name] && p.port === activePorts[node.name])?.key ?? node.name;
    }

    /**
     * The name of a choice.
     * @param {string} key  a key in outputChoices or inputChoices
     * @returns {string}
     */
    function choiceName(key) {
        return [...outputChoices, ...inputChoices].find(c => c.key === key)?.name ?? "";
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
        if (port.startsWith("hdmi-output"))
            return outputPorts.find(p => p.card === sinkCards[node.name] && p.port === port)?.name ?? monitorName(port);
        if (port.startsWith("iec958"))
            return I18n.t("audio.port.hdmi");
        // An output just made by a profile change, before its port has been read again: the port as read before.
        const profile = node.ready ? node.properties["device.profile.name"] ?? "" : "";
        const before = outputPorts.find(p => p.output !== "" && p.output === profile && p.device === String(node.properties["device.id"] ?? ""));
        if (before)
            return before.name;
        if (profile.startsWith("hdmi"))
            return I18n.t("audio.port.hdmi");
        return node.description || node.nickname || node.name;
    }

    /** Reads the active port of every sound device. */
    function refreshPorts() {
        // A change during a read may come after pactl has listed that part, so the read runs again when it ends.
        if (portReader.running)
            portsStale = true;
        else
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
     * Makes a node the default output, ending a change under way.
     * @param {PwNode} node  output node
     */
    function selectSink(node) {
        endChange(false);
        makeDefault(node, "");
    }

    /**
     * Makes a choice the default output: a node, or a card's port, its profile switched first when it is on another.
     * @param {string} key  a key in outputChoices
     * @returns {bool} whether there is such a choice
     */
    function selectOutput(key) {
        const choice = outputChoices.find(c => c.key === key);
        if (!choice)
            return false;
        changeFailed = false;
        // A port chosen while a profile changes waits for it, as what the card offers changes with it.
        if (choice.node)
            selectSink(choice.node);
        else if (profileSetter.running)
            change = Object.assign({}, change, {
                output: key,
                input: change?.input ?? currentInput,
                previous: change?.previous ?? currentOutput,
                queued: key,
                reverting: false
            });
        else
            applyPort(choice.port, change?.previous ?? currentOutput, false);
        return true;
    }

    /**
     * Makes a card's output port the default output.
     * @param {object} entry  one of outputPorts
     * @param {string} previous  the output to go back to should a change of profile fail
     * @param {bool} reverting  whether this is the way back, which is not undone again
     */
    function applyPort(entry, previous, reverting) {
        if (entry.profile === "") {
            const node = nodeOfPort(sinks, entry);
            endChange(false);
            if (node)
                makeDefault(node, entry.port);
            return;
        }
        change = {
            output: entry.key,
            input: change?.input ?? currentInput,
            previous,
            reverting,
            device: entry.device,
            profileOutput: entry.output,
            port: entry.port,
            sink: "",
            queued: ""
        };
        changeGuard.restart();
        profileSetter.command = ["pactl", "set-card-profile", entry.card, entry.profile];
        profileSetter.running = true;
    }

    /**
     * The node of a card that plays through a port.
     * @param {list} nodes  the outputs or the inputs
     * @param {object} entry  one of outputPorts or inputPorts
     * @returns {PwNode}
     */
    function nodeOfPort(nodes, entry) {
        return nodes.find(n => sinkCards[n.name] === entry.card && (nodePorts[n.name] ?? []).includes(entry.port)) ?? null;
    }

    /**
     * Makes an output the default, playing through one of its ports: the speakers rather than headphones in the jack.
     * @param {PwNode} node  output node
     * @param {string} port  port name, or "" for the one it has
     */
    function makeDefault(node, port) {
        if (port !== "" && activePorts[node.name] !== port)
            Quickshell.execDetached(["pactl", "set-sink-port", node.name, port]);
        Pipewire.preferredDefaultAudioSink = node;
    }

    /** Follows a change of profile: its output made the default once it is there, the change ended once it plays. */
    function followChange() {
        if (!change || change.sink === "" || profileSetter.running)
            return;
        const node = sinks.find(n => n.name === change.sink);
        if (!node)
            return;
        if (sink !== node)
            makeDefault(node, change.port);
        else if (currentOutput === change.output)
            endChange(false);
    }

    /**
     * Ends a change of output.
     * @param {bool} failed  whether it failed, which brings back the output chosen before
     */
    function endChange(failed) {
        const back = failed && change && !change.reverting ? change.previous : "";
        change = null;
        changeGuard.stop();
        if (!failed)
            return;
        console.warn(log, "the output chosen did not come");
        changeFailed = true;
        const choice = back !== "" ? outputChoices.find(c => c.key === back) : null;
        if (choice?.node) {
            makeDefault(choice.node, "");
        } else if (choice) {
            // The profile may have changed or not, so the way back is taken once the ports are read again.
            change = {
                output: back,
                input: currentInput,
                previous: "",
                reverting: true,
                sink: "",
                queued: back
            };
            changeGuard.restart();
            if (!profileSetter.running)
                refreshPorts();
        }
    }

    /**
     * Makes a choice the default input: a node, or a card's port on its input.
     * @param {string} key  a key in inputChoices
     * @returns {bool} whether there is such a choice
     */
    function selectInput(key) {
        const choice = inputChoices.find(c => c.key === key);
        const node = choice?.node ?? (choice ? nodeOfPort(sources, choice.port) : null);
        if (!node)
            return false;
        if (choice.port && activePorts[node.name] !== choice.port.port)
            Quickshell.execDetached(["pactl", "set-source-port", node.name, choice.port.port]);
        selectSource(node);
        return true;
    }

    /**
     * Reads a card's output ports that can be used now.
     * @param {object} card  a card from pactl's JSON
     * @param {list} playing  the active ports of its outputs
     * @returns {list} entries of outputPorts
     */
    function portsOf(card, playing) {
        const active = card.active_profile ?? "";
        const input = active.split("+").find(part => part.startsWith("input:")) ?? "";
        const profiles = card.profiles ?? {};
        const ports = [];
        for (const [name, port] of Object.entries(card.ports ?? {})) {
            // A monitor's port is available once the monitor is connected; S/PDIF says nothing of what is connected.
            const monitor = name.startsWith("hdmi-output");
            const current = (port.profiles ?? []).includes(active);
            // A port playing now is listed whatever it reports, so the output in use never goes missing.
            if (!name.includes("output") || !playing.includes(name) && (port.availability === "not available" || monitor && port.availability !== "available"))
                continue;
            let profile = "";
            if (!current) {
                // Another profile is offered for a monitor and for the card's own outputs, the speakers and a jack,
                // not for S/PDIF, which says nothing of what is connected.
                if (!monitor && !portNames[name])
                    continue;
                // The profile with the card's present input kept, else the one with no input, else the likeliest.
                const usable = (port.profiles ?? []).filter(p => profiles[p]?.available).sort((a, b) => profiles[b].priority - profiles[a].priority);
                profile = usable.find(p => input && p.includes(input)) ?? usable.find(p => !p.includes("input:")) ?? usable[0] ?? "";
                if (profile === "")
                    continue;
            }
            ports.push({
                key: `${card.name} ${name}`,
                card: card.name,
                device: String(card.properties?.["object.id"] ?? ""),
                port: name,
                name: monitor ? port.properties?.["device.product.name"] || monitorName(name) : portNames[name] ? I18n.t(portNames[name]) : port.description,
                monitor,
                profile,
                output: (profile.split("+").find(part => part.startsWith("output:")) ?? "").slice("output:".length)
            });
        }
        return ports;
    }

    /**
     * Reads a card's input ports of the active profile that can be used now.
     * @param {object} card  a card from pactl's JSON
     * @param {list} playing  the active ports of its inputs
     * @returns {list} entries of inputPorts
     */
    function inputsOf(card, playing) {
        const active = card.active_profile ?? "";
        const ports = [];
        for (const [name, port] of Object.entries(card.ports ?? {})) {
            if (!name.includes("input") || !(port.profiles ?? []).includes(active) || !playing.includes(name) && port.availability === "not available")
                continue;
            // A plain microphone port is the jack's on most cards, but some, as on a MacBook, call the built-in one
            // so; that one has no jack.
            const jack = port.availability !== "availability unknown";
            ports.push({
                key: `${card.name} ${name}`,
                card: card.name,
                device: String(card.properties?.["object.id"] ?? ""),
                port: name,
                name: name === "analog-input-mic" ? I18n.t(jack ? "audio.port.wiredMic" : "audio.port.internalMic") : portNames[name] ? I18n.t(portNames[name]) : port.description
            });
        }
        return ports;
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

    // The light of the microphone mute key, where the keyboard has one: on while the default input is muted, whichever
    // device that is. The kernel lights it by the built-in card's capture switch alone, until it is turned off by
    // hand: writing 0 takes it from the kernel, so that comes first.
    BacklightDevice {
        id: muteLight
        deviceClass: "leds"
        nameContains: "micmute"
        onAvailableChanged: {
            setLevel(0);
            if (root.sourceMuted)
                setLevel(1);
        }
    }

    onSourceMutedChanged: muteLight.setLevel(sourceMuted ? 1 : 0)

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
        function selectOutput(key: string): bool {
            return root.selectOutput(key);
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
                streams: root.playbackStreams.map(nodeInfo),
                outputPorts: root.outputPorts,
                chosenOutput: root.chosenOutput,
                chosenInput: root.chosenInput,
                changeFailed: root.changeFailed
            });
        }
    }

    Process {
        id: portReader

        // The C locale keeps descriptions out of the way: pactl writes translated ones as invalid JSON.
        // A read asked for meanwhile runs once this one has ended, as only then can it start.
        onRunningChanged: {
            if (!running && root.portsStale) {
                root.portsStale = false;
                running = true;
            }
        }

        command: ["sh", "-c", "for list in sinks sources cards; do echo; echo \"$list\"; LC_ALL=C pactl -f json list \"$list\"; done"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                const ports = {};
                const pci = {};
                const cards = {};
                const outputs = [];
                const inputs = [];
                const nodePorts = {};
                // Each list follows a line with its name, so one pactl that prints nothing shifts none.
                let list = "";
                for (const line of text.split("\n")) {
                    if (line.trim() === "")
                        continue;
                    if (/^[a-z]+$/.test(line)) {
                        list = line;
                        continue;
                    }
                    try {
                        for (const device of JSON.parse(line)) {
                            // A built-in card, whose outputs are on several profiles; a USB or Bluetooth device's
                            // other profiles are other ways to play the same.
                            if (device.profiles) {
                                const playing = Object.keys(cards).filter(node => cards[node] === device.name).map(node => ports[node]);
                                if (device.properties?.["device.bus"] === "pci") {
                                    outputs.push(...root.portsOf(device, playing));
                                    inputs.push(...root.inputsOf(device, playing));
                                }
                                continue;
                            }
                            const properties = device.properties ?? {};
                            if (properties["device.name"])
                                cards[device.name] = properties["device.name"];
                            // An output's monitor, among the inputs, repeats the output's properties.
                            if (list === "sinks" && root.change && String(properties["device.id"]) === root.change.device && properties["device.profile.name"] === root.change.profileOutput)
                                root.change = Object.assign({}, root.change, {
                                    sink: device.name
                                });
                            if (device.active_port)
                                ports[device.name] = device.active_port;
                            nodePorts[device.name] = (device.ports ?? []).map(p => p.name);
                            if (device.properties?.["device.bus"] === "pci")
                                pci[device.name] = (device.ports ?? []).some(p => p.name === device.active_port && p.availability !== "availability unknown");
                        }
                    } catch (e) {
                        console.warn(log, "unreadable pactl output");
                    }
                }
                root.activePorts = ports;
                root.builtIn = pci;
                root.sinkCards = cards;
                root.nodePorts = nodePorts;
                root.outputPorts = outputs;
                root.inputPorts = inputs;
                root.portsRead = true;
                // A port chosen while the profile changed, now that the ports are read with the new one.
                const queued = root.change?.queued ?? "";
                const entry = outputs.find(p => p.key === queued);
                if (queued !== "" && !profileSetter.running) {
                    if (entry)
                        root.applyPort(entry, root.change.previous, root.change.reverting);
                    else
                        root.endChange(true);
                }
                root.followChange();
            }
        }
    }

    // Outputs appear with the new profile; the one chosen is made the default once Quickshell has it too.
    onSinksChanged: followChange()
    onSinkChanged: followChange()

    // A change of profile is followed by its events, but one whose output never comes sends none to end it.
    Timer {
        id: changeGuard
        interval: 5000
        onTriggered: root.endChange(true)
    }

    Process {
        id: profileSetter

        onExited: code => {
            if (root.change?.queued)
                root.refreshPorts();
            else if (code !== 0)
                root.endChange(true);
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
