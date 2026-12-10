pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.base

// Whether an application uses the microphone or the camera, or captures the screen, and which one,
// for the bar indicators.
Singleton {
    id: root

    // Streams that record the sound of an output rather than a microphone do not count.
    readonly property var microphoneStreams: Audio.recordingStreams.filter(n => n.properties?.["stream.capture.sink"] !== "true" && !(n.properties?.["target.object"] ?? "").endsWith(".monitor"))
    readonly property var microphoneApps: appNames(microphoneStreams)
    readonly property bool microphoneInUse: microphoneStreams.length > 0

    // Applications' video streams, each linked from the source it takes: a camera, or a screen shared
    // through the portal. Quickshell does not count an application's video stream as a stream, so it is
    // known by its class. Only links whose picture flows count, and only once the source's properties
    // have arrived, so a camera is not taken for a screen meanwhile.
    // Workaround: quickshell-video-streams
    readonly property var videoSourceLinks: Pipewire.linkGroups.values.filter(g => g.source?.type === PwNodeType.VideoSource)
    readonly property var videoStreamLinks: videoSourceLinks.filter(g => g.state === PwLinkState.Active && g.source.ready && g.target?.properties?.["media.class"] === "Stream/Input/Video")

    // Applications that take a camera through PipeWire.
    readonly property var cameraStreams: videoStreamLinks.filter(g => isCamera(g.source)).map(g => g.target)
    // Applications that hold a camera device themselves, such as browsers.
    property var cameraHolders: []
    readonly property var cameraApps: {
        const names = appNames(cameraStreams);
        const known = names.map(n => n.toLowerCase());
        // A process name is the program's, in lower case, so an application found both ways shows once.
        return names.concat(cameraHolders.filter(n => !known.includes(n.toLowerCase())));
    }
    readonly property bool cameraInUse: cameraApps.length > 0

    readonly property var screenApps: appNames(videoStreamLinks.filter(g => !isCamera(g.source)).map(g => g.target))
    // The shell's own recording has its own indicator, and brief captures such as screenshots are ignored.
    // Hyprland says only whether a capture is of a monitor or of a window, not who makes it, so the window
    // previews of the shell's overview are counted out: a window capture shows only when there are more of
    // them than the overview's own.
    readonly property bool screenCaptured: (monitorCaptures > 0 || windowCaptures > ownHeld) && captureSettled.done && !Capture.recording

    property int monitorCaptures: 0
    property int windowCaptures: 0
    // Window captures the overview runs now, set by it; a drop is taken a moment later, as Hyprland reports
    // the captures ending just after the overview's previews go.
    property int ownWindowCaptures: 0
    property int ownHeld: 0

    onOwnWindowCapturesChanged: {
        if (ownWindowCaptures >= ownHeld) {
            ownHeld = ownWindowCaptures;
            ownDrop.stop();
        } else {
            ownDrop.restart();
        }
    }

    Timer {
        id: ownDrop
        interval: 1000
        onTriggered: root.ownHeld = root.ownWindowCaptures
    }

    /**
     * Whether a PipeWire video source is a camera: a device, or one that says it is a camera, rather than
     * the portal's screen.
     * @param {PwNode} node  a video source
     * @returns {bool} whether it is a camera
     */
    function isCamera(node) {
        const props = node.properties ?? {};
        return props["media.role"] === "Camera" || ["v4l2", "libcamera"].includes(props["device.api"]) || ["api.v4l2.source", "api.libcamera.source"].includes(props["factory.name"]);
    }

    /**
     * Returns the distinct application names of PipeWire nodes.
     * @param {list} nodes  stream nodes
     * @returns {list} names
     */
    function appNames(nodes) {
        const names = nodes.map(n => n.properties?.["application.name"] || n.properties?.["application.process.binary"] || n.name);
        return [...new Set(names.filter(Boolean))];
    }

    // Node properties, such as the application name or a camera's role, and the state of a link arrive
    // only for tracked objects.
    PwObjectTracker {
        objects: Pipewire.nodes.values.filter(n => n.isStream || n.type === PwNodeType.VideoSource).concat(root.videoSourceLinks, root.videoSourceLinks.map(g => g.target))
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            // Such as "1,window" when a capture starts and "0,monitor" when one ends.
            if (event.name !== "screencast")
                return;
            const [state, owner] = event.data.split(",");
            const step = state === "1" ? 1 : -1;
            if (owner === "window")
                root.windowCaptures = Math.max(0, root.windowCaptures + step);
            else
                root.monitorCaptures = Math.max(0, root.monitorCaptures + step);
            if (step > 0) {
                captureSettled.done = false;
                captureSettled.restart();
            }
        }
    }

    Timer {
        id: captureSettled
        property bool done: false
        interval: 1000
        onTriggered: done = true
    }

    // Applications that take the camera directly, as browsers do, are known only by holding its device:
    // Linux says who has a camera open, not whether pictures flow. PipeWire's own processes are the
    // exception, as PipeWire says itself whether pictures flow through it (cameraStreams), while it keeps
    // a camera open for as long as it offers it. Who holds a device is checked at start and whenever a
    // camera is opened, closed or plugged in.
    EventSubscription {
        stream: "camera"
        onEvent: cameraDelay.restart()
    }

    // An application often opens and closes the device several times while starting the camera.
    Timer {
        id: cameraDelay
        interval: 300
        running: true
        onTriggered: {
            if (!cameraCheck.running)
                cameraCheck.running = true;
        }
    }

    Process {
        id: cameraCheck
        // Prints the name of every process that holds a camera device, except PipeWire's, known by its
        // services' cgroups, which a sandboxed application cannot join, rather than by a name any process
        // can take.
        command: ["sh", "-c", "for pid in $(fuser /dev/video* 2>/dev/null); do case $(cat /proc/$pid/cgroup 2>/dev/null) in */session.slice/pipewire.service | */session.slice/wireplumber.service) continue ;; esac; cat /proc/$pid/comm 2>/dev/null; done"]
        stdout: StdioCollector {
            onStreamFinished: root.cameraHolders = [...new Set(text.split("\n").filter(Boolean))]
        }
    }

    IpcHandler {
        target: "privacy"

        function describe(): string {
            return JSON.stringify({
                microphone: root.microphoneApps,
                camera: root.cameraApps,
                screen: root.screenCaptured,
                screenApps: root.screenApps,
                monitorCaptures: root.monitorCaptures,
                windowCaptures: root.windowCaptures,
                overviewCaptures: root.ownHeld
            });
        }
    }
}
