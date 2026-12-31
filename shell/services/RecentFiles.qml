pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// Whether applications keep a list of the files opened lately, which the launcher and file choosers show. The
// switch is GNOME's setting, which GTK applications follow, Flatpak ones through the portal; turned off, the list
// kept so far is removed too, as an application would empty it only once it has a file to add. While it is on
// from the start, GNOME's setting is left as it is, so one turned off elsewhere stays off.
Singleton {
    id: root

    readonly property string path: `${Quickshell.env("XDG_DATA_HOME") || `${Quickshell.env("HOME")}/.local/share`}/recently-used.xbel`
    readonly property bool off: Settings.fileReady && !Settings.recentFiles

    onOffChanged: apply()

    // One change at a time, so that an earlier one cannot end last. A dev shell leaves the session's list alone.
    function apply() {
        if (writer.running || Quickshell.env("HYPRDORA_SHELL"))
            return;
        writer.off = off;
        writer.command = ["sh", "-c", 'gsettings set org.gnome.desktop.privacy remember-recent-files "$1"; [ "$1" = true ] || rm -f -- "$2"', "hyprdora-recent", String(!off), path];
        writer.running = true;
    }

    Process {
        id: writer

        property bool off: false

        onExited: {
            if (off !== root.off)
                root.apply();
        }
    }
}
