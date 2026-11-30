pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// Applies the theme, the icon theme and the clock's format chosen in the settings to GTK and libadwaita applications, through the
// settings portal to Flatpaks and browsers, and to KDE applications such as KDE Connect as the colors in
// kdeglobals, made from the shell's own. The shell follows Theme.light by itself; the terminal stays
// dark. Quickshell reads its icon theme only at start, so a new one restarts the shell. The animations of the
// windows go to Hyprland through animations.lua in the user's Hyprland folder, and the applications' to GTK,
// whose setting web pages read as whether to reduce motion.
Singleton {
    id: root

    /** Writes the GTK settings that match the theme; a dev shell leaves the session's settings alone. */
    function apply() {
        if (Quickshell.env("HYPRDORA_SHELL"))
            return;
        const light = Theme.light;
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "color-scheme", light ? "prefer-light" : "prefer-dark"]);
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "gtk-theme", light ? "Adwaita" : "Adwaita-dark"]);
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "icon-theme", Settings.iconTheme]);
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "enable-animations", String(Settings.appAnimations)]);
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "clock-format", I18n.hours12 ? "12h" : "24h"]);
        writeKdeColors(light ? Theme.lightPalette : Theme.dark);
    }

    /**
     * Writes a palette into the color groups of kdeglobals, which KDE applications read at start, leaving
     * the rest of the file as it is. KDE has no color scheme here to follow dark and light by itself.
     * kwriteconfig6 comes with KDE Connect; without it nothing is written.
     * @param {object} p  a palette of Theme
     */
    function writeKdeColors(p) {
        const rgb = color => [1, 3, 5].map(i => parseInt(color.slice(i, i + 2), 16)).join(",");
        const groups = {
            Window: [p.background, p.surfaceLow],
            View: [p.surfaceLow, p.surface],
            Button: [p.surface, p.surfaceHover],
            Header: [p.background, p.surfaceLow],
            Tooltip: [p.surface, p.surfaceHover],
            Complementary: [p.background, p.surfaceLow],
            Selection: [p.accent, p.accent]
        };
        const args = [];
        for (const [name, [background, alternate]] of Object.entries(groups)) {
            const selection = name === "Selection";
            const text = selection ? p.accentText : p.foreground;
            const accent = selection ? p.accentText : p.accent;
            const keys = {
                BackgroundNormal: background,
                BackgroundAlternate: alternate,
                ForegroundNormal: text,
                ForegroundInactive: selection ? p.accentText : p.muted,
                ForegroundActive: accent,
                ForegroundLink: accent,
                ForegroundVisited: accent,
                ForegroundPositive: accent,
                ForegroundNeutral: selection ? p.accentText : p.warning,
                ForegroundNegative: selection ? p.accentText : p.error,
                DecorationFocus: p.accent,
                DecorationHover: p.accent
            };
            for (const [key, value] of Object.entries(keys))
                args.push(`Colors:${name}`, key, rgb(value));
        }
        args.push("General", "ColorScheme", Theme.light ? "HyprDoraLight" : "HyprDoraDark");
        Quickshell.execDetached(["sh", "-c", 'command -v kwriteconfig6 >/dev/null || exit 0; while [ $# -gt 0 ]; do kwriteconfig6 --file kdeglobals --group "$1" --key "$2" "$3"; shift 3; done', "sh", ...args]);
    }

    readonly property string windowsConfig: `-- Written by the shell from the settings, under Appearance.\nhl.config({ animations = { enabled = ${Settings.windowAnimations} } })\n`

    /** Writes animations.lua when it differs from the settings, and applies it now. */
    function writeWindows() {
        if (!windowsFile.loadedOnce || windowsFile.text() === windowsConfig)
            return;
        windowsFile.setText(windowsConfig);
        Quickshell.execDetached(["hyprctl", "eval", `hl.config({ animations = { enabled = ${Settings.windowAnimations} } })`]);
    }

    // In a nested session it is the nested Hyprland's, in its own config folder.
    FileView {
        id: windowsFile

        property bool loadedOnce: false

        path: `${Settings.configDir}/hypr/animations.lua`
        printErrors: false
        onLoaded: {
            loadedOnce = true;
            root.writeWindows();
        }
        onLoadFailed: {
            loadedOnce = true;
            root.writeWindows();
        }
    }

    Connections {
        target: Theme
        function onLightChanged() {
            root.apply();
        }
    }

    Connections {
        target: I18n
        function onHours12Changed() {
            root.apply();
        }
    }

    Connections {
        target: Settings
        function onAppAnimationsChanged() {
            root.apply();
        }
        function onWindowAnimationsChanged() {
            root.writeWindows();
        }
        function onIconThemeChanged() {
            root.apply();
            if (Settings.iconTheme !== Quickshell.env("QS_ICON_THEME") && !Quickshell.env("HYPRDORA_SHELL"))
                restartDelay.restart();
        }
    }

    // The settings file is written first.
    Timer {
        id: restartDelay
        interval: 500
        onTriggered: Quickshell.execDetached(["systemctl", "--user", "restart", "hyprdora-shell.service"])
    }

    // A theme changed in settings.json while the shell was off still reaches the applications.
    Component.onCompleted: apply()
}
