pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The wallpaper, drawn on every monitor by HyprDora's portal backend, so it stays while the shell restarts. The
// settings keep its path, which the portal reads when the session starts and is told about when it changes,
// by hand in settings.json too; a picture is set from the settings, from the file manager or through IPC.
Singleton {
    id: root

    // HyprDora's own wallpapers, and the one shown when none is chosen.
    readonly property string folder: "/usr/share/hyprdora/assets"
    readonly property string defaultPath: `${folder}/hyprdora-wallpaper.jpg`
    readonly property string current: Settings.wallpaper || defaultPath

    /** Asks for a picture with a file dialog and sets it, then shows the appearance settings again. */
    function choose() {
        if (!picker.running)
            picker.running = true;
    }

    /**
     * Shows an image on all monitors and keeps it across restarts.
     * @param {string} path  absolute image path
     * @returns {bool} whether the path was accepted
     */
    function set(path) {
        if (!path.startsWith("/")) {
            console.warn(log, "not an absolute path:", path);
            return false;
        }
        // The same path may hold another picture by now, which no change of the settings would tell.
        if (path === current)
            show();
        else
            Settings.set("wallpaper", path === defaultPath ? undefined : path);
        return true;
    }

    /**
     * Has the portal draw the current picture. It ignores one it already shows, such as the one it read at the
     * start of the session, unless its file changed, and a call from another Hyprland's shell, such as a nested
     * one's on the same session bus.
     */
    function show() {
        Quickshell.execDetached(["busctl", "--user", "call", "org.freedesktop.impl.portal.desktop.hyprdora", "/org/freedesktop/portal/desktop", "org.hyprdora.Wallpaper", "Show", "ss", current, Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? ""]);
    }

    onCurrentChanged: show()

    // zenity rather than QtQuick.Dialogs, whose dialog does not open from a shell without a window.
    Process {
        id: picker
        command: ["zenity", "--file-selection", `--title=${I18n.t("appearance.chooseWallpaper")}`, `--file-filter=${I18n.t("appearance.images")} | *.jpg *.jpeg *.png *.webp`]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = text.trim();
                if (path !== "")
                    root.set(path);
                Panels.openSettings("appearance");
            }
        }
    }

    IpcHandler {
        target: "wallpaper"

        function set(path: string): bool {
            return root.set(path);
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.wallpaper"
    }
}
