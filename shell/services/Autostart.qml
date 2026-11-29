pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import qs.config

// Applications started at login, as the XDG Autostart specification has them: desktop entries in the
// user's autostart folder, which win over one of the same name in a system folder such as /etc/xdg/autostart.
// systemd's xdg-autostart-generator starts them, pulled in by hyprdora-session.target, so this service reads
// the folders by the generator's rules and lists what starts in this session: an entry needs Exec and the
// Application type, its TryExec program installed, neither Hidden nor X-systemd-skip, and OnlyShowIn and
// NotShowIn to let in the current desktop; one with a GNOME startup phase counts as NotShowIn=GNOME, and
// X-GNOME-Autostart-enabled is not read, as the generator does not read it.
//
// A system entry is switched off by an entry of the same name in the user's folder with Hidden=true, as the
// specification says; switched on again, that entry goes when it only differs by Hidden. The user's own
// entries, whether added here or by an application's "start at login", are removed by deleting the file, so
// the application sees its option off. An application is added by copying its desktop entry into the user's
// folder. Changes apply from the next login, when the generator reads the folders again.
Singleton {
    id: root

    readonly property string userDir: `${Settings.configDir}/autostart`
    readonly property var desktops: (Quickshell.env("XDG_CURRENT_DESKTOP") ?? "").split(":").filter(Boolean)

    // What starts here, and system entries switched off: [{ file, name, comment, icon, system, enabled,
    // systemText, userText }], by name.
    property var entries: []
    property bool loaded: false
    property string error: ""
    // Open settings pages showing the list; the folders are watched only while there is one.
    property int viewers: 0

    // Desktop entries load in the background, so names are looked up again as they arrive.
    readonly property int entryCount: DesktopEntries.applications.values.length

    // Installed applications not yet in the list, by name.
    readonly property var addable: {
        void entryCount;
        const present = new Set(entries.map(e => e.file));
        return DesktopEntries.applications.values.filter(app => !app.noDisplay && !present.has(`${app.id}.desktop`)).sort((a, b) => a.name.localeCompare(b.name));
    }

    /**
     * Reads the [Desktop Entry] group of a desktop file.
     * @param {string} text  the file's contents
     * @returns {object} its keys, localized ones with their [locale]
     */
    function parse(text) {
        const keys = {};
        let inside = false;
        for (const raw of text.split("\n")) {
            const line = raw.trim();
            if (line.startsWith("["))
                inside = line === "[Desktop Entry]";
            else if (inside && line !== "" && !line.startsWith("#") && line.includes("="))
                keys[line.slice(0, line.indexOf("=")).trim()] = line.slice(line.indexOf("=") + 1).trim();
        }
        return keys;
    }

    /**
     * A key in the user's language, as Name[pl_PL], Name[pl] or Name.
     * @param {object} keys  parsed entry
     * @param {string} key  such as Name
     * @returns {string}
     */
    function localized(keys, key) {
        const locale = I18n.locale.name;
        return keys[`${key}[${locale}]`] ?? keys[`${key}[${locale.split("_")[0]}]`] ?? keys[key] ?? "";
    }

    /**
     * A list key such as OnlyShowIn, as an array.
     * @param {string} value  semicolon-separated
     * @returns {array}
     */
    function list(value) {
        return (value ?? "").split(";").filter(Boolean);
    }

    /**
     * Whether the generator makes a unit of an entry and its condition lets this desktop start it.
     * @param {object} keys  parsed entry
     * @param {bool} tryExecFound  whether its TryExec program, if any, is installed
     * @returns {bool}
     */
    function starts(keys, tryExecFound) {
        if ((keys.Type ?? "Application") !== "Application" || !keys.Exec || keys.Hidden === "true" || keys["X-systemd-skip"] === "true" || !tryExecFound)
            return false;
        return fitsDesktop(keys);
    }

    /**
     * Whether OnlyShowIn and NotShowIn let the current desktop start an entry.
     * @param {object} keys  parsed entry
     * @returns {bool}
     */
    function fitsDesktop(keys) {
        const only = list(keys.OnlyShowIn);
        const not = list(keys.NotShowIn);
        if (keys["X-GNOME-Autostart-Phase"])
            not.push("GNOME");
        if (only.length > 0 && !desktops.some(d => only.includes(d)))
            return false;
        return !desktops.some(d => not.includes(d));
    }

    /**
     * A desktop file's text with Hidden set or removed in its [Desktop Entry] group.
     * @param {string} text  the file's contents
     * @param {bool} hidden  whether to hide it
     * @returns {string}
     */
    function withHidden(text, hidden) {
        const lines = text.replace(/\n+$/, "").split("\n");
        const out = [];
        let inside = false;
        let placed = false;
        for (const line of lines) {
            const trimmed = line.trim();
            if (trimmed.startsWith("[")) {
                if (inside && hidden && !placed) {
                    out.push("Hidden=true");
                    placed = true;
                }
                inside = trimmed === "[Desktop Entry]";
            } else if (inside && /^Hidden\s*=/.test(trimmed)) {
                continue;
            }
            out.push(line);
        }
        if (inside && hidden && !placed)
            out.push("Hidden=true");
        return out.join("\n") + "\n";
    }

    /** Reads the folders again. */
    function refresh() {
        if (!reader.running)
            reader.running = true;
    }

    /**
     * Switches a system entry on or off for this user.
     * @param {object} entry  one of entries, with system set
     * @param {bool} on  whether it starts
     */
    function setEnabled(entry, on) {
        const path = `${userDir}/${entry.file}`;
        if (!on) {
            writeFile(path, withHidden(entry.userText || entry.systemText, true));
            return;
        }
        const shown = withHidden(entry.userText, false);
        if (shown.trim() === withHidden(entry.systemText, false).trim())
            run("remove", ["rm", "-f", "--", path]);
        else
            writeFile(path, shown);
    }

    /**
     * Removes one of the user's own entries.
     * @param {object} entry  one of entries, without system
     */
    function remove(entry) {
        run("remove", ["rm", "-f", "--", `${userDir}/${entry.file}`]);
    }

    /**
     * Adds an installed application, copying its desktop entry into the user's folder.
     * @param {string} id  its desktop id, such as org.gnome.Calculator
     */
    function add(id) {
        // The entry's file: applications/<id>.desktop in a data folder, or for an id such as kde-foo, the
        // file foo.desktop under applications/kde, as the specification maps folders to ids.
        run("add", ["sh", "-c", `
            id=$1 target=$2
            IFS=:
            for dir in \${XDG_DATA_HOME:-$HOME/.local/share}:\${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do
                [ -f "$dir/applications/$id.desktop" ] && src=$dir/applications/$id.desktop && break
                src=$(cd "$dir/applications" 2>/dev/null && find . -name '*.desktop' | sed 's|^\\./||' |
                    while read -r f; do [ "$(printf %s "\${f%.desktop}" | tr / -)" = "$id" ] && echo "$dir/applications/$f" && break; done)
                [ -n "$src" ] && break
            done
            [ -n "$src" ] || exit 1
            # Without the executable bits some exported entries carry, which systemd warns about.
            mkdir -p "\${target%/*}" && install -m 644 -- "$src" "$target"`, "hyprdora-autostart-add", id, `${userDir}/${id}.desktop`]);
    }

    /**
     * Writes a file in the user's folder, through a temporary file so a reader never sees half of it.
     * @param {string} path  the file
     * @param {string} text  its contents
     */
    function writeFile(path, text) {
        const process = runner.createObject(root, {
            action: "write",
            input: text,
            command: ["sh", "-c", 'mkdir -p "${1%/*}" && cat > "$1.tmp" && mv -f -- "$1.tmp" "$1"', "hyprdora-autostart-write", path]
        });
        process.stdinEnabled = true;
        process.running = true;
    }

    function run(action, command) {
        runner.createObject(root, {
            action: action,
            command: command
        }).running = true;
    }

    // For each entry in the user's folder, then each system folder, in order: a line "\x1e<kind>\t<path>
    // \t<1 when its TryExec, if any, is installed>", then the file. A name seen in an earlier folder wins.
    Process {
        id: reader

        command: ["sh", "-c", `
            user="\${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
            show() {
                kind=$1 dir=$2
                for f in "$dir"/*.desktop; do
                    [ -f "$f" ] || continue
                    try=$(sed -n '/^\\[Desktop Entry\\]/,/^\\[/s/^TryExec[[:space:]]*=[[:space:]]*//p' "$f" | head -n1)
                    found=1
                    if [ -n "$try" ]; then
                        case $try in
                        /*) [ -x "$try" ] || found=0 ;;
                        *) command -v -- "$try" >/dev/null 2>&1 || found=0 ;;
                        esac
                    fi
                    printf '\\036%s\\t%s\\t%s\\n' "$kind" "$f" "$found"
                    cat -- "$f"
                    echo
                done
            }
            show user "$user"
            IFS=:
            for dir in \${XDG_CONFIG_DIRS:-/etc/xdg}; do show system "$dir/autostart"; done`, "hyprdora-autostart"]

        stdout: StdioCollector {
            onStreamFinished: {
                const user = {};
                const system = {};
                for (const record of text.split("\x1e").slice(1)) {
                    const newline = record.indexOf("\n");
                    const [kind, path, found] = record.slice(0, newline).split("\t");
                    const file = path.slice(path.lastIndexOf("/") + 1);
                    const target = kind === "user" ? user : system;
                    if (target[file])
                        continue;
                    const body = record.slice(newline + 1);
                    target[file] = {
                        text: body,
                        keys: root.parse(body),
                        found: found === "1"
                    };
                }
                const entries = [];
                for (const file of new Set([...Object.keys(user), ...Object.keys(system)])) {
                    const own = user[file];
                    const base = system[file];
                    const effective = own ?? base;
                    // Listed when it starts here, or when the user's entry only switches off what would.
                    const switchedOff = own !== undefined && own.keys.Hidden === "true" && root.fitsDesktop(own.keys) && (!base || root.starts(base.keys, base.found));
                    if (!root.starts(effective.keys, effective.found) && !switchedOff)
                        continue;
                    const app = DesktopEntries.byId(file.replace(/\.desktop$/, ""));
                    entries.push({
                        file: file,
                        name: root.localized(effective.keys, "Name") || app?.name || file,
                        comment: root.localized(effective.keys, "Comment") || app?.comment || "",
                        icon: effective.keys.Icon || app?.icon || "",
                        system: base !== undefined,
                        enabled: root.starts(effective.keys, effective.found),
                        systemText: base?.text ?? "",
                        userText: own?.text ?? ""
                    });
                }
                root.entries = entries.sort((a, b) => a.name.localeCompare(b.name));
                root.loaded = true;
            }
        }
    }

    Component {
        id: runner

        Process {
            id: process

            property string action: ""
            property string input: ""

            onStarted: {
                if (input !== "") {
                    write(input);
                    input = "";
                    stdinEnabled = false;
                }
            }
            onExited: exitCode => {
                root.error = exitCode === 0 ? "" : I18n.t(`autostart.error.${process.action}`);
                root.refresh();
                process.destroy();
            }
        }
    }

    // A change in the folders, by an application or here, is read once it settles.
    EventSubscription {
        stream: "autostart"
        enabled: root.viewers > 0
        onEvent: settle.restart()
    }

    Timer {
        id: settle
        interval: 200
        onTriggered: root.refresh()
    }

    onViewersChanged: {
        if (viewers > 0)
            refresh();
    }

    IpcHandler {
        target: "autostart"

        function describe(): string {
            return JSON.stringify(root.entries.map(e => ({
                        file: e.file,
                        name: e.name,
                        system: e.system,
                        enabled: e.enabled
                    })));
        }
        function enable(file: string, on: bool): void {
            const entry = root.entries.find(e => e.file === file && e.system);
            if (entry)
                root.setEnabled(entry, on);
        }
        function remove(file: string): void {
            const entry = root.entries.find(e => e.file === file && !e.system);
            if (entry)
                root.remove(entry);
        }
        function add(id: string): void {
            root.add(id);
        }
    }
}
