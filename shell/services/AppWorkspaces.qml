pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config

// Applications that open on a workspace of their own, chosen in the settings: Files on 4, say, and with an
// application started at login, everything in its place after logging in. As KDE's "apply initially" and
// GNOME's Auto Move Windows do, it places a window when it opens, and one moved by hand stays where it was
// moved.
//
// Each application gets a named Hyprland window rule on its initial class, which is the Wayland application
// id or the StartupWMClass of its desktop entry (a Flatpak's is its application id). Only an application's
// first window is placed: while it has a window, its rule is off, so further windows and dialogs open where
// one works. In the first minute of the session the windows open on their workspaces without taking the view
// along, as the applications started at login arrive; after that, the view follows a window to its workspace,
// as the application was just asked for. The rules are written to workspaces.lua in the user's Hyprland
// folder, which Hyprland reads at start and on a reload, and applied at once through hyprctl eval; the
// handles stay in a Lua table, HyprDoraWorkspaceRules, so they can be turned off and on.
Singleton {
    id: root

    // Desktop entries load in the background, so names are looked up again as they arrive.
    readonly property int entryCount: DesktopEntries.applications.values.length

    // [{ id, workspace, windowClass, name, icon }], by name, for the applications still installed.
    readonly property var assignments: {
        void entryCount;
        return Object.entries(Settings.appWorkspaces).map(([id, workspace]) => {
            const entry = DesktopEntries.byId(id);
            return entry ? {
                id: id,
                workspace: workspace,
                windowClass: entry.startupClass || id,
                name: entry.name,
                icon: entry.icon
            } : null;
        }).filter(Boolean).sort((a, b) => a.name.localeCompare(b.name));
    }

    // Classes of the open windows, as their Wayland application ids.
    readonly property var openClasses: new Set(ToplevelManager.toplevels.values.map(t => t.appId))
    // Whether each rule is on: the application has no window.
    readonly property var enabled: {
        const on = {};
        for (const a of assignments)
            on[a.id] = !openClasses.has(a.windowClass);
        return on;
    }

    // The session's start, from Hyprland's instance signature, which holds it in seconds.
    readonly property real sessionStart: Number((Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? "").split("_")[1] ?? 0) * 1000
    readonly property int loginSeconds: 60
    property bool loggingIn: Date.now() - sessionStart < loginSeconds * 1000

    /**
     * A string as a Lua literal.
     * @param {string} text  any text
     * @returns {string}
     */
    function lua(text) {
        return `"${text.replace(/\\/g, "\\\\").replace(/"/g, "\\\"")}"`;
    }

    /**
     * The Lua that sets the rules, turning off any set before.
     * @param {bool} silent  whether windows leave the view where it is
     * @returns {string}
     */
    function rules(silent) {
        const lines = ["for _, rule in pairs(HyprDoraWorkspaceRules or {}) do rule:set_enabled(false) end", "HyprDoraWorkspaceRules = {}"];
        for (const a of assignments) {
            const pattern = `^(${a.windowClass.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")})$`;
            lines.push(`HyprDoraWorkspaceRules[${lua(a.id)}] = hl.window_rule({ name = ${lua(`hyprdora-workspace-${a.id}`)}, match = { initial_class = ${lua(pattern)} }, workspace = ${lua(`${a.workspace}${silent ? " silent" : ""}`)} })`);
        }
        return lines.join("\n") + "\n";
    }

    /**
     * The Lua that turns each rule on or off.
     * @returns {string}
     */
    function switches() {
        return assignments.map(a => `HyprDoraWorkspaceRules[${lua(a.id)}]:set_enabled(${enabled[a.id] ? "true" : "false"})`).join("\n");
    }

    readonly property string fileText: `-- Written by the shell from the settings, under Application workspaces: each application's first window\n-- opens on its workspace. Rules of your own belong in settings.lua rather than here.\n${rules(true)}`

    /** Sets the rules in the running Hyprland, as they are now. */
    function apply() {
        Quickshell.execDetached(["hyprctl", "eval", `${rules(loggingIn)}${switches()}`]);
    }

    /**
     * Places an application on a workspace, or frees it.
     * @param {string} id  desktop entry id
     * @param {int} workspace  1 to 10, or 0 to free it
     */
    function assign(id, workspace) {
        const next = Object.assign({}, Settings.appWorkspaces);
        if (workspace > 0)
            next[id] = workspace;
        else
            delete next[id];
        Settings.set("appWorkspaces", Object.keys(next).length > 0 ? next : undefined);
    }

    /** Writes workspaces.lua when it differs from the settings. */
    function writeFile() {
        if (!rulesFile.loadedOnce)
            return;
        const current = rulesFile.text();
        // With nothing ever chosen there is no file to write.
        if (current !== fileText && !(current === "" && assignments.length === 0))
            rulesFile.setText(fileText);
    }

    onAssignmentsChanged: {
        writeFile();
        apply();
    }
    onEnabledChanged: Quickshell.execDetached(["hyprctl", "eval", switches()])
    Component.onCompleted: apply()

    // The first minute of the session ends: windows take the view along from now on.
    Timer {
        running: root.loggingIn
        interval: Math.max(0, root.sessionStart + root.loginSeconds * 1000 - Date.now())
        onTriggered: {
            root.loggingIn = false;
            root.apply();
        }
    }

    // A reload reads workspaces.lua again, with every rule on and silent.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded")
                root.apply();
        }
    }

    // In a nested session it is the nested Hyprland's, in its own config folder.
    FileView {
        id: rulesFile

        property bool loadedOnce: false

        path: `${Settings.configDir}/hypr/workspaces.lua`
        printErrors: false
        onLoaded: {
            loadedOnce = true;
            root.writeFile();
        }
        onLoadFailed: {
            loadedOnce = true;
            root.writeFile();
        }
    }

    IpcHandler {
        target: "appworkspaces"

        function describe(): string {
            return JSON.stringify({
                loggingIn: root.loggingIn,
                assignments: root.assignments.map(a => [a.id, a.workspace, a.windowClass, root.enabled[a.id]])
            });
        }
        function assign(id: string, workspace: int): void {
            root.assign(id, workspace);
        }
    }
}
