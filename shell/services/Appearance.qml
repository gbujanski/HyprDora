pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// Applies the theme and icon theme chosen in the settings to GTK and libadwaita applications, and through
// the settings portal to Flatpaks and browsers. The shell follows Theme.light by itself; the terminal stays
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
