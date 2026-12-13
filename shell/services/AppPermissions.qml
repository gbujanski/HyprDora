pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import qs.config

// What each installed Flatpak application may do, in two kinds.
//
// The portal's permission store holds what an application asked for through the portal; a change there
// applies at once. Running in the background: "yes", "no", or "ask", which xdg-desktop-portal keeps,
// notifying each time the application runs with no window. The camera: WirePlumber lets an application see
// the camera only while it is "yes", so "ask" would block it for good; asking again is the entry removed,
// and the portal asks on the next try and keeps the answer. The location: an accuracy and when it was last
// used, "EXACT" or "NONE" here; it has no "ask" either, so asking again is the entry removed too.
//
// The application's own manifest grants the rest for good: folders, the sound server and all devices.
// These can only be taken away, or given back, by the user's overrides, as flatpak override writes them;
// they apply from the application's next start. The sound server is the only way to the microphone that
// can be closed: PipeWire lets every Flatpak with it record, whatever the portal holds.
//
// Read and set with flatpak's own commands.
Singleton {
    id: root

    // [{ id, name, icon, background, camera, location, locationTime }], by name. A permission is the store's
    // value, "" when the application has none.
    property var apps: []
    // The application whose grants are shown, and what they are: { id, files: [{ path, entry, readOnly, on }],
    // sound: { on }, devices: { on } }; sound or devices it neither has nor had taken away is null.
    property string selected: ""
    property var details: null
    property string error: ""
    // Open settings pages showing the list; the store is watched only while there is one.
    property int viewers: 0

    // The applications' permissions changed while they were being read.
    property bool appsStale: false
    // The details changed, or another application was selected, while they were being read.
    property bool detailsStale: false
    // The application whose details are being read.
    property string reading: ""

    // Changes not written yet: a running Process takes no new command, so a quick second choice waits its turn.
    property var pending: []

    /** Reads the applications and their permissions again. */
    function refresh() {
        readApps();
        readDetails();
    }

    /** Reads the applications and the portal's permissions, again afterwards if they are being read. */
    function readApps() {
        appsStale = reader.running;
        if (!reader.running)
            reader.running = true;
    }

    /** Reads what the selected application's manifest grants, unless it is being read. */
    function readDetails() {
        if (detailReader.running)
            detailsStale = true;
        if (!selected || detailReader.running)
            return;
        detailsStale = false;
        reading = selected;
        // Set here rather than bound: a binding to selected could still hold the one before it.
        detailReader.command = ["sh", "-c", "flatpak info --show-metadata \"$1\"; printf '\\036\\n'; flatpak override --user --show \"$1\" 2>/dev/null; printf '\\036\\n'; flatpak info --show-permissions \"$1\"", "sh", selected];
        detailReader.running = true;
    }

    /**
     * Sets a permission the portal keeps.
     * @param {string} id  the application's id
     * @param {string} permission  "background", "camera" or "location"
     * @param {string} value  "yes", "no", "" to have it asked again, or "ask" for the background
     */
    function setPortal(id, permission, value) {
        const app = apps.find(a => a.id === id);
        // Asking again is the entry removed, and with none there is nothing to remove.
        if (!app || (value === "" && app[permission] === ""))
            return;
        if (permission === "background" && ["yes", "ask", "no"].includes(value))
            write(["flatpak", "permission-set", "background", "background", id, value]);
        else if (permission === "camera" && ["yes", "no"].includes(value))
            write(["flatpak", "permission-set", "devices", "camera", id, value]);
        else if (permission === "camera" && value === "")
            write(["flatpak", "permission-remove", "devices", "camera", id]);
        else if (permission === "location" && ["yes", "no"].includes(value))
            write(["flatpak", "permission-set", "location", "location", id, value === "yes" ? "EXACT" : "NONE", app.locationTime || "0"]);
        else if (permission === "location" && value === "")
            write(["flatpak", "permission-remove", "location", "location", id]);
    }

    /**
     * Takes away, or gives back, something the selected application's manifest grants.
     * @param {string} kind  "file", "sound" or "devices"
     * @param {string} path  the folder, for a file
     * @param {bool} on  given back rather than taken away
     */
    function setGrant(kind, path, on) {
        const d = details;
        if (!d)
            return;
        let option;
        if (kind === "file") {
            const file = d.files.find(f => f.path === path);
            if (!file)
                return;
            option = on ? `--filesystem=${file.entry}` : `--nofilesystem=${file.path}`;
        } else if (kind === "sound" && d.sound) {
            option = `--${on ? "" : "no"}socket=pulseaudio`;
        } else if (kind === "devices" && d.devices) {
            option = `--${on ? "" : "no"}device=all`;
        } else {
            return;
        }
        write(["flatpak", "override", "--user", option, d.id]);
        // Shown at once, so a second click before the details are read again undoes the first.
        const next = Object.assign({}, d);
        if (kind === "file")
            next.files = d.files.map(f => f.path === path ? Object.assign({}, f, {
                    on: on
                }) : f);
        else
            next[kind] = {
                on: on
            };
        details = next;
    }

    /** Queues a command that changes a permission. */
    function write(command) {
        pending.push(command);
        writeNext();
    }

    /** Writes the next waiting change, unless one is being written. */
    function writeNext() {
        if (writer.running || pending.length === 0)
            return;
        writer.command = pending.shift();
        writer.running = true;
    }

    /**
     * A key file's [Context] group: what the manifest or the overrides grant. Read by GLib's key file rules,
     * as flatpak reads it, so that an application's manifest cannot show here a grant flatpak never gives:
     * a line's leading blanks are skipped, a group may start after them, and a list splits only at a ";"
     * that is not escaped.
     * @param {string} text  the key file
     * @returns {object} { filesystems: [], sockets: [], devices: [] }
     */
    function context(text) {
        const result = {
            filesystems: [],
            sockets: [],
            devices: []
        };
        const escapes = {
            s: " ",
            n: "\n",
            t: "\t",
            r: "\r",
            "\\": "\\",
            ";": ";"
        };
        let inContext = false;
        for (const raw of (text ?? "").split("\n")) {
            const line = raw.replace(/^\s+/, "");
            if (line.startsWith("[")) {
                inContext = line.replace(/\s+$/, "") === "[Context]";
                continue;
            }
            const at = line.indexOf("=");
            const key = line.slice(0, Math.max(at, 0)).replace(/\s+$/, "");
            if (!inContext || line.startsWith("#") || at <= 0 || !(key in result))
                continue;
            const items = [];
            let item = "";
            const value = line.slice(at + 1).replace(/^\s+/, "");
            for (let i = 0; i < value.length; i++) {
                if (value[i] === "\\" && i + 1 < value.length)
                    item += escapes[value[++i]] ?? `\\${value[i]}`;
                else if (value[i] === ";") {
                    items.push(item);
                    item = "";
                } else
                    item += value[i];
            }
            items.push(item);
            result[key] = items.filter(Boolean);
        }
        return result;
    }

    /**
     * A folder as an override names it: no "!", no ":ro", ":rw" or ":create".
     * @param {string} entry  as the manifest or the overrides list it
     */
    function folderOf(entry) {
        return entry.replace(/^!/, "").replace(/:(ro|rw|create)$/, "");
    }

    /**
     * What the application may reach now, and what the user's overrides took away from its manifest. Only
     * the latter can be given back, and only as the manifest had it, so this page never grants more than
     * the application was installed with.
     * @param {string} id  the application
     * @param {object} manifest  its own [Context]
     * @param {object} overrides  the user's overrides' [Context]
     * @param {object} effective  both together, as flatpak runs it
     */
    function grants(id, manifest, overrides, effective) {
        const files = [];
        for (const entry of effective.filesystems.filter(e => !e.startsWith("!")))
            if (!files.some(f => f.path === folderOf(entry)))
                files.push({
                    path: folderOf(entry),
                    entry: entry,
                    readOnly: entry.endsWith(":ro"),
                    on: true
                });
        for (const entry of overrides.filesystems.filter(e => e.startsWith("!"))) {
            const path = folderOf(entry);
            const own = manifest.filesystems.find(e => !e.startsWith("!") && folderOf(e) === path);
            if (own && !files.some(f => f.path === path))
                files.push({
                    path: path,
                    entry: own,
                    readOnly: own.endsWith(":ro"),
                    on: false
                });
        }
        const grant = (key, name) => effective[key].includes(name) ? {
                on: true
            } : overrides[key].includes(`!${name}`) && manifest[key].includes(name) ? {
                on: false
            } : null;
        return {
            id: id,
            files: files,
            sound: grant("sockets", "pulseaudio"),
            devices: grant("devices", "all")
        };
    }

    onViewersChanged: {
        if (viewers > 0)
            refresh();
    }
    onSelectedChanged: {
        details = null;
        readDetails();
    }

    // The installed applications, then the store's background, devices and location tables, each after a
    // record separator.
    Process {
        id: reader

        command: ["sh", "-c", "flatpak list --app --columns=application,name; for table in background devices location; do printf '\\036\\n'; flatpak permissions $table 2>/dev/null; done"]

        onExited: {
            if (root.appsStale)
                root.readApps();
        }

        stdout: StdioCollector {
            onStreamFinished: {
                // Read before a change: another read follows.
                if (root.appsStale)
                    return;
                const [installed, ...tables] = text.split("\x1e\n");
                // table/object -> app -> [values]
                const store = {};
                for (const table of tables)
                    for (const line of table.split("\n")) {
                        const [tableName, object, app, values] = line.split("\t");
                        if (app) {
                            const key = `${tableName}/${object}`;
                            store[key] = store[key] ?? {};
                            store[key][app] = (values ?? "").trim().split(",");
                        }
                    }
                const location = {
                    EXACT: "yes",
                    NONE: "no"
                };
                root.apps = installed.split("\n").filter(Boolean).map(line => {
                    const [id, name] = line.split("\t");
                    const entry = DesktopEntries.byId(id);
                    const place = store["location/location"]?.[id];
                    return {
                        id: id,
                        name: entry?.name || name || id,
                        icon: entry?.icon || id,
                        background: store["background/background"]?.[id]?.[0] ?? "",
                        camera: store["devices/camera"]?.[id]?.[0] ?? "",
                        // Another accuracy, as another tool may set, is allowed all the same.
                        location: place ? (location[place[0]] ?? "yes") : "",
                        locationTime: place?.[1] ?? ""
                    };
                }).sort((a, b) => a.name.localeCompare(b.name));
                if (root.selected && !root.apps.some(a => a.id === root.selected))
                    root.selected = "";
            }
        }
    }

    // The selected application's manifest, the user's overrides and the two together, each after a record
    // separator.
    Process {
        id: detailReader

        onExited: {
            if (root.detailsStale)
                root.readDetails();
        }

        stdout: StdioCollector {
            onStreamFinished: {
                // Read before a change that is already shown: another read follows.
                if (root.detailsStale || writer.running)
                    return;
                const id = root.reading;
                const [manifest, overrides, effective] = text.split("\x1e\n");
                if (id === root.selected && effective !== undefined)
                    root.details = root.grants(id, root.context(manifest), root.context(overrides), root.context(effective));
            }
        }
    }

    Process {
        id: writer
        onExited: exitCode => {
            root.error = exitCode === 0 ? "" : I18n.t("appPermissions.error");
            root.writeNext();
            // After the last change only: until then the details show changes not written yet.
            if (!writer.running)
                root.refresh();
        }
    }

    // A permission changed, here, by the portal or by an application's request.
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
        target: "appPermissions"

        function describe(): string {
            return JSON.stringify(root.apps);
        }
        function select(id: string): void {
            root.selected = id;
        }
        function describeSelected(): string {
            return JSON.stringify(root.details);
        }
        function setPortal(id: string, permission: string, value: string): void {
            root.setPortal(id, permission, value);
        }
        function setGrant(kind: string, path: string, on: bool): void {
            root.setGrant(kind, path, on);
        }
    }
}
