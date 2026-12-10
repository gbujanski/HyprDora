import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.config
import qs.services

// Asks whether to switch to a sound device connected during the session. WirePlumber makes a device the default
// by itself only once it has been chosen, so a new one stays silent until picked; after one choice WirePlumber
// remembers it and no question comes. The question closes after ten seconds and stays out of the history.
Scope {
    id: root

    readonly property var nodes: [...Audio.sinks, ...Audio.sources]
    // Devices by PipeWire id, and monitors' outputs by port, there at the last look; null before the first.
    property var known: null
    property var knownMonitors: []
    property var askedMonitors: []
    // The monitors' ports as last seen, to look again only when they change, not on every read of pactl.
    readonly property string monitorKeys: Audio.monitorOutputs.map(p => p.key).join(" ")
    // Monitors' outputs by node name on a card whose ports are not read, as one that has a single profile.
    property var knownMonitorNodes: []
    // Devices still to ask about, one question at a time: { device, kind, sink, source } with node names, or for a
    // monitor { kind, monitor } with its port's key in Audio.outputPorts.
    property var pending: []
    // Questions whose notify-send still runs, by serial number: pending's entries with the notification's id and
    // whether it was closed. A process is given only the number, as an object passed to it would be a copy.
    property var questions: ({})
    property int serial: 0
    // The question on screen, 0 for none.
    property int current: 0

    onMonitorKeysChanged: {
        if (Pipewire.ready)
            settle.restart();
    }
    onNodesChanged: {
        if (Pipewire.ready)
            settle.restart();
        check();
    }
    Component.onCompleted: {
        if (Pipewire.ready)
            settle.restart();
    }

    /**
     * The PipeWire device a node belongs to, for a real device only: ALSA or Bluetooth.
     * @param {PwNode} node  a sink or a source with its properties
     * @returns {string} its device id, "" for a virtual one
     */
    function deviceOf(node) {
        return node.properties["device.api"] ? String(node.properties["device.id"] ?? "") : "";
    }

    /**
     * Whether a node is a monitor's output, HDMI or DisplayPort, as a dock's own sound card may have.
     * @param {PwNode} node  a sink or a source with its properties
     * @returns {bool}
     */
    function isMonitor(node) {
        return /hdmi|displayport/i.test(`${node.properties["device.profile.name"] ?? ""} ${node.name}`);
    }

    /**
     * What kind of device a question is about, for its icon and its buttons.
     * @param {PwNode} sink  its output, or null
     * @param {PwNode} source  its microphone, or null
     * @returns {string} "monitor", "headset", "headphones", "microphone" or "speaker"
     */
    function kindOf(sink, source) {
        const node = sink ?? source;
        const properties = node.properties;
        const form = properties["device.form-factor"] ?? "";
        if (isMonitor(node))
            return "monitor";
        // A USB device says nothing of its form, and one with an output and a microphone is nearly always a headset.
        if (form === "headset" || form === "hands-free" || (properties["device.icon-name"] ?? "").includes("headset") || sink && source && properties["device.bus"] === "usb")
            return "headset";
        if (form === "headphone")
            return "headphones";
        return sink ? "speaker" : "microphone";
    }

    /**
     * A node by name, else, as a Bluetooth device changing profiles replaces its nodes, the device's node of that
     * direction.
     * @param {string} name  node name, or ""
     * @param {string} device  device id
     * @param {int} type  PwNodeType.AudioSink or PwNodeType.AudioSource
     * @returns {PwNode} or null
     */
    function nodeOf(name, device, type) {
        if (!name)
            return null;
        return nodes.find(n => n.name === name) ?? nodes.find(n => n.ready && n.type === type && deviceOf(n) === device) ?? null;
    }

    /** Looks at the devices once their nodes have settled, and asks about each new one not already the default. */
    function look() {
        // Properties come a moment after a node, and ports after pactl has been read; the look waits for them, so no
        // device is missed or taken for new.
        if (nodes.some(n => !n.ready) || !Audio.portsRead) {
            settle.restart();
            return;
        }
        const present = {};
        for (const node of nodes) {
            const device = deviceOf(node);
            if (device)
                (present[device] = present[device] ?? []).push(node);
        }
        // A monitor plugged into the built-in card makes its port available, on a profile of its own: it brings no
        // new device, so it is known by its port.
        const monitors = Audio.monitorOutputs.map(p => p.key);
        const fresh = known === null ? [] : Object.keys(present).filter(key => !known.includes(key));
        // A new card's monitor is asked about with the card.
        // Asked about once a session: a monitor going to sleep may drop and bring back its port.
        const freshMonitors = known === null ? [] : Audio.monitorOutputs.filter(p => !knownMonitors.includes(p.key) && !askedMonitors.includes(p.key) && !fresh.includes(p.device)).map(p => p.key);
        askedMonitors = [...askedMonitors, ...freshMonitors];
        // A card with a single profile adds a monitor's output as a node of the device it already has.
        const monitorNodes = nodes.filter(n => isMonitor(n) && deviceOf(n) && !Audio.outputPorts.some(p => p.device === deviceOf(n)));
        const freshMonitorNodes = known === null ? [] : monitorNodes.filter(n => known.includes(deviceOf(n)) && !knownMonitorNodes.includes(n.name));
        known = Object.keys(present);
        knownMonitors = monitors;
        knownMonitorNodes = monitorNodes.map(n => n.name);
        for (const key of fresh) {
            const sink = present[key].find(n => n.type === PwNodeType.AudioSink);
            const source = present[key].find(n => n.type === PwNodeType.AudioSource);
            pending = [...pending,
                {
                    device: key,
                    kind: kindOf(sink, source),
                    sink: sink?.name ?? "",
                    source: source?.name ?? ""
                }
            ];
        }
        pending = [...pending, ...freshMonitorNodes.map(n => ({
                        device: deviceOf(n),
                        kind: "monitor",
                        sink: n.name,
                        source: ""
                    }))];
        pending = [...pending, ...freshMonitors.map(key => ({
                        kind: "monitor",
                        monitor: key
                    }))];
        next();
    }

    /**
     * A monitor's output port, while it can be used.
     * @param {string} key  its key in Audio.outputPorts
     * @returns {object} or undefined
     */
    function monitorOf(key) {
        return Audio.monitorOutputs.find(p => p.key === key);
    }

    /**
     * Whether a question's device is gone or already the default output or input.
     * @param {object} question  a question
     * @returns {bool}
     */
    function settled(question) {
        if (question.monitor) {
            const port = monitorOf(question.monitor);
            return !port || Audio.currentOutput === port.key;
        }
        const sink = nodeOf(question.sink, question.device, PwNodeType.AudioSink);
        const source = nodeOf(question.source, question.device, PwNodeType.AudioSource);
        return !sink && !source || (sink ? sink === Audio.sink : source === Audio.source);
    }

    /** Asks the next pending question once none is on screen, skipping a device gone or already the default. */
    function next() {
        while (!current && pending.length > 0) {
            const question = pending[0];
            pending = pending.slice(1);
            if (!settled(question))
                ask(question, nodeOf(question.sink, question.device, PwNodeType.AudioSink), nodeOf(question.source, question.device, PwNodeType.AudioSource));
        }
    }

    function ask(question, sink, source) {
        const worn = question.kind === "headset" || question.kind === "headphones";
        const actions = sink && source ? [`output=${I18n.t(worn ? "audio.newDevice.headphones" : "audio.newDevice.sound")}`, `both=${I18n.t(worn ? "audio.newDevice.headphonesAndMic" : "audio.newDevice.soundAndMic")}`] : [`switch=${I18n.t("audio.newDevice.switch")}`];
        const glyph = {
            monitor: Icons.monitorSpeaker,
            headset: Icons.headset,
            headphones: Icons.headphones,
            microphone: Icons.microphoneOn,
            speaker: Icons.speaker
        }[question.kind];
        serial += 1;
        questions[serial] = Object.assign({}, question, {
            id: -1,
            closed: false
        });
        current = serial;
        // Shown during Do Not Disturb, as it answers what was just done, but without the notification sound.
        asker.createObject(root, {
            serial: serial,
            command: ["notify-send", "--print-id", "--transient", "--expire-time=10000", `--hint=boolean:${Notifications.ignoreDndHint}:true`, "--hint=boolean:suppress-sound:true", `--app-name=${I18n.t("settings.sound")}`, ...Notifications.glyphArgs(glyph, ""), ...actions.map(a => `--action=${a}`), "--", I18n.t("audio.newDevice.title"), question.monitor ? monitorOf(question.monitor).name : Audio.displayName(sink ?? source)]
        });
    }

    /** Closes the question once its device is gone or has been chosen in the panel. */
    function check() {
        if (questions[current] && settled(questions[current]))
            close(current);
    }

    /**
     * Closes a question's notification, at once or as soon as its id is known; notify-send then ends by itself.
     * @param {int} number  the question's serial number
     */
    function close(number) {
        const question = questions[number];
        if (!question)
            return;
        question.closed = true;
        if (question.id >= 0)
            Notifications.tracked.find(n => n.id === question.id)?.expire();
        if (current === number) {
            current = 0;
            next();
        }
    }

    /**
     * Takes the id of a question's notification, closing it at once if the question was closed meanwhile.
     * @param {int} number  the question's serial number
     * @param {int} id  the notification's id
     */
    function identify(number, id) {
        const question = questions[number];
        if (!question)
            return;
        question.id = id;
        if (question.closed)
            close(number);
    }

    /**
     * Forgets a question once its notify-send has ended.
     * @param {int} number  the question's serial number
     */
    function ended(number) {
        close(number);
        delete questions[number];
    }

    /**
     * Switches to a question's device as a button chose.
     * @param {int} number  the question's serial number
     * @param {string} action  output, both or switch
     */
    function answer(number, action) {
        const question = questions[number];
        if (!question || question.closed)
            return;
        if (question.monitor) {
            const port = monitorOf(question.monitor);
            if (port)
                Audio.selectOutput(port.key);
            return;
        }
        const sink = nodeOf(question.sink, question.device, PwNodeType.AudioSink);
        const source = nodeOf(question.source, question.device, PwNodeType.AudioSource);
        if (sink)
            Audio.selectSink(sink);
        if (source && (action === "both" || action === "switch" && !sink))
            Audio.selectSource(source);
    }

    // Properties, the device among them, are there only for tracked nodes.
    PwObjectTracker {
        objects: root.nodes
    }

    // WirePlumber picks the default in a change of its own after the device's nodes appear, and nothing says it has
    // decided; a moment's wait keeps the question from showing for a device it is about to make the default. A
    // Bluetooth device changing profiles replaces its nodes within that moment too.
    Timer {
        id: settle
        interval: 1000
        onTriggered: root.look()
    }

    Connections {
        target: Audio
        function onOutputPortsChanged() {
            root.check();
        }
        function onSinkChanged() {
            root.check();
        }
        function onSourceChanged() {
            root.check();
        }
    }

    Connections {
        target: Pipewire
        function onReadyChanged() {
            if (Pipewire.ready)
                settle.restart();
        }
    }

    // One notify-send for each question: it prints the notification's id, then waits and prints the button pressed,
    // if any, and ends when the notification closes.
    Component {
        id: asker

        Process {
            id: process

            property int serial

            running: true
            stdout: SplitParser {
                onRead: line => {
                    if (/^\d+$/.test(line))
                        root.identify(process.serial, parseInt(line));
                    else
                        root.answer(process.serial, line);
                }
            }
            onExited: {
                root.ended(process.serial);
                destroy();
            }
        }
    }
}
