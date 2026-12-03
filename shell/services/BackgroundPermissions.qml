pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import qs.config

// Whether each installed Flatpak application may run in the background, as the portal keeps it: the
// permission store's background table, which the portal's notification and an application's own request
// fill. Allowed is "yes" and forbidden "no"; a forbidden application is closed by the portal when it stays
// without a window. One set to "ask" gets the notification each time it runs with no window, and a dialog
// each time it asks to run in the background, the answer kept for that time only. One not decided yet gets
// the notification too, and the portal keeps its answer. Read and set with flatpak's permission commands,
// as Flatpak's own tools do.
Singleton {
    id: root

    // [{ id, name, icon, permission: "yes" | "no" | "ask" | "" }], by name.
    property var apps: []
    property string error: ""
    // Open settings pages showing the list; the store is watched only while there is one.
    property int viewers: 0

    // Changes not written yet: a running Process takes no new command, so a quick second choice waits its turn.
    property var pending: []

    /** Reads the applications and their permissions again. */
    function refresh() {
        if (!reader.running)
            reader.running = true;
    }

    /**
     * Allows an application to run in the background, forbids it, or has it asked each time.
     * @param {string} id  its application id
     * @param {string} permission  "yes", "ask" or "no"
     */
    function set(id, permission) {
        if (!["yes", "ask", "no"].includes(permission))
            return;
        pending.push(["flatpak", "permission-set", "background", "background", id, permission]);
        writeNext();
    }

    /** Writes the next waiting change, unless one is being written. */
    function writeNext() {
        if (writer.running || pending.length === 0)
            return;
        writer.command = pending.shift();
        writer.running = true;
    }

    onViewersChanged: {
        if (viewers > 0)
            refresh();
    }

    // The installed applications, a record separator, then the permission store's background table.
    Process {
        id: reader

        command: ["sh", "-c", "flatpak list --app --columns=application,name; printf '\\036\\n'; flatpak permissions background 2>/dev/null"]

        stdout: StdioCollector {
            onStreamFinished: {
                const [installed, table] = text.split("\x1e\n");
                const permissions = {};
                for (const line of (table ?? "").split("\n")) {
                    const [tableName, object, app, permission] = line.split("\t");
                    if (tableName === "background" && object === "background" && app)
                        permissions[app] = (permission ?? "").trim();
                }
                root.apps = installed.split("\n").filter(Boolean).map(line => {
                    const [id, name] = line.split("\t");
                    const entry = DesktopEntries.byId(id);
                    return {
                        id: id,
                        name: entry?.name || name || id,
                        icon: entry?.icon || id,
                        permission: permissions[id] ?? ""
                    };
                }).sort((a, b) => a.name.localeCompare(b.name));
            }
        }
    }

    Process {
        id: writer
        onExited: exitCode => {
            root.error = exitCode === 0 ? "" : I18n.t("background.error");
            root.writeNext();
            root.refresh();
        }
    }

    // A permission changed, here, by the portal's notification or by an application's request.
    EventSubscription {
        stream: "permissions"
        enabled: root.viewers > 0
        onEvent: settle.restart()
    }

    Timer {
        id: settle
        interval: 200
        onTriggered: root.refresh()
    }

    IpcHandler {
        target: "background"

        function describe(): string {
            return JSON.stringify(root.apps);
        }
        function set(id: string, permission: string): void {
            root.set(id, permission);
        }
    }
}
