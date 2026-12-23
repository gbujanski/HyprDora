pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import qs.config

// Accessibility: the magnifier, the text size and the pointer's size.
//
// The magnifier is Hyprland's own zoom around the pointer; SUPER + ALT + 8 turns it on and off, SUPER + ALT +
// = and - change how much, as in GNOME. The pointer's size goes to Hyprland at once (hyprctl setcursor) and to
// GTK, and as XCURSOR_SIZE and HYPRCURSOR_SIZE to the applications started after. Both are written to
// accessibility.lua in the user's Hyprland folder for the next session, as animations.lua is; a change
// applies at once with only what changed, so nothing else is set again.
//
// The text size scales the whole shell at once, through Theme's scale; GTK applications get it as their
// text scaling.
Singleton {
    id: root

    readonly property var factors: [1.5, 2, 3, 4, 6]
    // How much Hyprland magnifies now: 1 for not at all.
    readonly property real zoom: Settings.magnifier ? Settings.magnifierFactor : 1
    readonly property string cursorTheme: Quickshell.env("HYPRCURSOR_THEME") || "Bibata-Modern-Ice"
    readonly property string config: `-- Written by the shell from the settings, under Accessibility.\nhl.config({ cursor = { zoom_factor = ${zoom} } })\nhl.env("XCURSOR_SIZE", ${Strings.luaString(Settings.cursorSize)})\nhl.env("HYPRCURSOR_SIZE", ${Strings.luaString(Settings.cursorSize)})\n`

    /** Turns the magnifier on or off. */
    function toggleMagnifier() {
        Settings.set("magnifier", Settings.magnifier ? undefined : true);
    }

    /**
     * Magnifies more or less, turning the magnifier on when it is off.
     * @param {int} steps  1 for more, -1 for less
     */
    function stepMagnifier(steps) {
        if (!Settings.magnifier) {
            // Less of a magnifier that is off changes nothing to see, so it keeps its factor.
            if (steps > 0)
                toggleMagnifier();
            return;
        }
        const at = factors.indexOf(Settings.magnifierFactor);
        const next = at + steps;
        if (next < 0) {
            Settings.set("magnifier", undefined);
            return;
        }
        Settings.set("magnifierFactor", factors[Math.min(next, factors.length - 1)]);
    }

    /** Gives Hyprland the zoom now, or once it has taken the one before: the last command to end would win. */
    function applyZoom() {
        if (!Settings.fileReady || zoomer.running)
            return;
        zoomer.sent = zoom;
        zoomer.command = ["hyprctl", "eval", `hl.config({ cursor = { zoom_factor = ${zoom} } })`];
        zoomer.running = true;
    }

    /** Writes accessibility.lua when it differs from the settings. */
    function write() {
        if (!Settings.fileReady || !configFile.loadedOnce || configFile.text() === config)
            return;
        configFile.setText(config);
    }

    /** Gives GTK the text scaling and the pointer's size; a development shell leaves the session's alone. */
    function applyGtk() {
        if (Quickshell.env("HYPRDORA_SHELL"))
            return;
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "text-scaling-factor", String(Settings.textScale)]);
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "cursor-size", String(Settings.cursorSize)]);
    }

    Connections {
        target: Settings
        function onCursorSizeChanged() {
            Quickshell.execDetached(["hyprctl", "setcursor", root.cursorTheme, String(Settings.cursorSize)]);
            root.applyGtk();
            Qt.callLater(root.write);
        }
        function onTextScaleChanged() {
            root.applyGtk();
        }
        // Until the settings are read the zoom is its default, which would turn a magnifier in use off.
        function onFileReadyChanged() {
            Qt.callLater(root.applyZoom);
            Qt.callLater(root.write);
        }
    }

    Component.onCompleted: applyGtk()

    onZoomChanged: {
        // Once both settings are read, as they change one after the other, and config has followed the new zoom.
        Qt.callLater(applyZoom);
        Qt.callLater(write);
    }

    Process {
        id: zoomer

        property real sent: 1

        onExited: {
            if (sent !== root.zoom)
                root.applyZoom();
        }
    }

    // In a nested session it is the nested Hyprland's, in its own config folder.
    FileView {
        id: configFile

        property bool loadedOnce: false

        path: `${Settings.configDir}/hypr/accessibility.lua`
        printErrors: false
        onLoaded: {
            loadedOnce = true;
            root.write();
        }
        onLoadFailed: {
            loadedOnce = true;
            root.write();
        }
    }

    IpcHandler {
        target: "accessibility"

        // For the keybindings in hypr/binds.lua.
        function toggleMagnifier(): void {
            root.toggleMagnifier();
        }
        function stepMagnifier(steps: int): void {
            root.stepMagnifier(steps);
        }
    }
}
