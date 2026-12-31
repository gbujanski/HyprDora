pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import qs.config

// Finds what the launcher shows: applications, files, a calculator result, a command, a web search, or
// clipboard history. Recent files come from recently-used.xbel, which GTK applications and file choosers keep,
// read again each time the launcher opens; files no longer there are left out. A typed name finds up to five
// files under the applications, the recently used first; after a slash it finds files alone, the best match
// first. Everything it starts runs through Hyprland, so it does not belong to the shell's process group.
Singleton {
    id: root

    // How often each application was started, by desktop entry id; kept across sessions.
    property var usage: ({})

    // Clipboard history from cliphist, newest first: [{ line, id, text }].
    property var clipboard: []
    // Recently used files that still exist, the newest first: [{ path, key, mime, time }], as FileSearch has them.
    property var recentFiles: []
    // How many files show under the applications, and how many when only files are searched.
    readonly property int fileLimit: 5
    readonly property int fileModeLimit: 200

    readonly property string stateDir: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/hyprdora`

    // Applications shown in menus. Desktop entries load in the background, so this fills in shortly after start.
    readonly property var applications: DesktopEntries.applications.values.filter(e => !e.noDisplay && !Settings.hiddenApplications.includes(e.id))

    /**
     * Scores how well a name contains a query; 0 means it does not.
     * @param {string} name  normalized name
     * @param {string} query  normalized query
     * @returns {int}
     */
    function nameScore(name, query) {
        if (!name.includes(query))
            return 0;
        if (name === query)
            return 100;
        if (name.startsWith(query))
            return 80;
        // A query at the start of a word.
        for (let at = name.indexOf(query); at > 0; at = name.indexOf(query, at + 1)) {
            if (" -_.\t\n".includes(name[at - 1]))
                return 70;
        }
        return 60;
    }

    /**
     * Scores how well an application matches a query; 0 means no match.
     * @param {DesktopEntry} entry  application
     * @param {string} query  normalized query
     * @returns {real}
     */
    function score(entry, query) {
        const name = Strings.normalized(entry.name);
        let best = nameScore(name, query);
        if (best === 0) {
            const other = [entry.genericName, ...(entry.keywords ?? [])].map(Strings.normalized);
            if (other.some(text => text.startsWith(query) || text.split(/\s+/).some(word => word.startsWith(query))))
                best = 45;
            else if (other.some(text => text.includes(query)))
                best = 35;
            else if (Strings.normalized(entry.comment).includes(query) || Strings.normalized(entry.id).includes(query))
                best = 20;
            else if (subsequence(query, name))
                // Letters in order with gaps, which also forgives a skipped or doubled letter.
                best = 10;
        }
        return best === 0 ? 0 : best + Math.min(25, 6 * Math.log2(1 + (usage[entry.id] ?? 0)));
    }

    /**
     * Whether all letters of a query appear in a text in the same order.
     * @param {string} query  normalized query
     * @param {string} text  normalized text
     * @returns {bool}
     */
    function subsequence(query, text) {
        let at = 0;
        for (const letter of query) {
            at = text.indexOf(letter, at);
            if (at < 0)
                return false;
            at++;
        }
        return query.length >= 3;
    }

    /**
     * Files whose name contains a query, the best match first and the newest among equals. Only the best are kept
     * while looking, as sorting a hundred thousand matches would hold up the shell at each key.
     * @param {string} query  normalized query
     * @param {int} limit  how many at most
     * @param {list} skipped  recent files to leave out
     * @returns {list}
     */
    function matching(query, limit, skipped) {
        const best = [];
        const seen = new Set(skipped.map(f => f.path));
        const consider = file => {
            const score = nameScore(file.key, query);
            if (score === 0 || seen.has(file.path))
                return;
            let at = best.length;
            while (at > 0 && (best[at - 1].score < score || best[at - 1].score === score && best[at - 1].file.time < file.time))
                at--;
            if (at >= limit)
                return;
            best.splice(at, 0, {
                file: file,
                score: score
            });
            if (best.length > limit)
                best.pop();
        };
        recentFiles.forEach(consider);
        for (const file of recentFiles)
            seen.add(file.path);
        FileSearch.files.forEach(consider);
        return best.map(r => r.file);
    }

    /**
     * Rows for files.
     * @param {list} files  files to show
     * @returns {list} rows of { kind: "file", file: { path, name, folder, mime } }
     */
    function fileRows(files) {
        return files.map(f => ({
                    kind: "file",
                    file: FileSearch.describe(f)
                }));
    }

    /**
     * Results for a query in the applications mode.
     * @param {string} text  query as typed
     * @returns {list} rows of { kind: "app" | "file" | "calc" | "command" | "web", … }
     */
    function search(text) {
        const query = text.trim();
        if (query.startsWith(">")) {
            const command = query.slice(1).trim();
            return command === "" ? [] : [
                {
                    kind: "command",
                    command: command
                }
            ];
        }

        if (query.startsWith("/")) {
            const name = Strings.normalized(query.slice(1).trim());
            return fileRows(name === "" ? recentFiles : matching(name, fileModeLimit, []));
        }

        const rows = [];
        const value = calculate(query);
        if (value !== null)
            rows.push({
                kind: "calc",
                value: value
            });

        const q = Strings.normalized(query);
        const apps = q === "" ? applications.map(e => ({
                    entry: e,
                    score: usage[e.id] ?? 0
                })).sort((a, b) => b.score - a.score || a.entry.name.localeCompare(b.entry.name)) : applications.map(e => ({
                    entry: e,
                    score: score(e, q)
                })).filter(r => r.score > 0).sort((a, b) => b.score - a.score || a.entry.name.localeCompare(b.entry.name));
        for (const r of apps)
            rows.push({
                kind: "app",
                entry: r.entry
            });

        if (q !== "") {
            const recent = recentFiles.filter(f => f.key.includes(q)).slice(0, fileLimit);
            rows.push(...fileRows([...recent, ...matching(q, fileLimit - recent.length, recent)]));
        }

        if (query !== "" && value === null)
            rows.push({
                kind: "web",
                query: query
            });
        return rows;
    }

    /**
     * Results for a query in the clipboard mode.
     * @param {string} text  query as typed
     * @returns {list} rows of { kind: "clip", … }
     */
    function searchClipboard(text) {
        const q = Strings.normalized(text.trim());
        return clipboard.filter(c => q === "" || Strings.normalized(c.text).includes(q)).map(c => ({
                    kind: "clip",
                    clip: c
                }));
    }

    /**
     * Evaluates arithmetic such as 2*(3+4) or 2,5^2; returns null for anything else.
     * Supports + - * / % ^, parentheses, and a comma or dot as the decimal mark.
     * @param {string} text  query
     * @returns {var} number or null
     */
    function calculate(text) {
        const source = text.replace(/\s+/g, "").replace(/,/g, ".");
        if (!/^[\d.+\-*/%^()]+$/.test(source) || !/\d/.test(source) || !/[+\-*/%^]/.test(source.replace(/^-/, "")))
            return null;
        let at = 0;
        const peek = () => source[at];
        const take = () => source[at++];
        function number() {
            const match = /^\d*\.?\d+|^\d+\./.exec(source.slice(at));
            if (!match)
                throw new Error("number");
            at += match[0].length;
            return parseFloat(match[0]);
        }
        function factor() {
            if (peek() === "-") {
                take();
                return -factor();
            }
            if (peek() === "+") {
                take();
                return factor();
            }
            let value;
            if (peek() === "(") {
                take();
                value = sum();
                if (take() !== ")")
                    throw new Error("parenthesis");
            } else {
                value = number();
            }
            if (peek() === "^") {
                take();
                value = Math.pow(value, factor());
            }
            return value;
        }
        function product() {
            let value = factor();
            while (peek() === "*" || peek() === "/" || peek() === "%") {
                const op = take();
                const right = factor();
                value = op === "*" ? value * right : op === "/" ? value / right : value % right;
            }
            return value;
        }
        function sum() {
            let value = product();
            while (peek() === "+" || peek() === "-") {
                const op = take();
                const right = product();
                value = op === "+" ? value + right : value - right;
            }
            return value;
        }
        try {
            const value = sum();
            if (at !== source.length || !isFinite(value))
                return null;
            return Number(value.toPrecision(12));
        } catch (e) {
            return null;
        }
    }

    /**
     * Formats a calculator result in the interface language, without thousands separators.
     * @param {real} value  result
     * @returns {string}
     */
    function formatNumber(value) {
        const text = String(value);
        return I18n.locale.decimalPoint === "," ? text.replace(".", ",") : text;
    }

    /**
     * Runs a shell command as a child of Hyprland.
     * @param {string} command  shell command
     */
    function exec(command) {
        Quickshell.execDetached(["hyprctl", "dispatch", `hl.dsp.exec_cmd(${Strings.luaString(command)})`]);
    }

    /**
     * Does what a row stands for and remembers application starts.
     * @param {object} row  result row
     */
    function activate(row) {
        switch (row.kind) {
        case "app":
            usage = Object.assign({}, usage, {
                [row.entry.id]: (usage[row.entry.id] ?? 0) + 1
            });
            usageFile.setText(JSON.stringify(usage));
            exec(`gtk-launch ${Strings.quoted(row.entry.id)}`);
            break;
        case "calc":
            exec(`wl-copy ${Strings.quoted(formatNumber(row.value))}`);
            break;
        case "command":
            exec(row.command);
            break;
        case "web":
            exec(`xdg-open ${Strings.quoted(Settings.webSearchUrl + encodeURIComponent(row.query))}`);
            break;
        case "file":
            exec(`xdg-open ${Strings.quoted(row.file.path)}`);
            break;
        case "clip":
            exec(`printf '%s' ${Strings.quoted(row.clip.line)} | cliphist decode | wl-copy`);
            break;
        }
    }

    /**
     * Shows a file in its folder, selected, in the file manager.
     * @param {object} file  file from a row
     */
    function showInFolder(file) {
        const uri = `file://${file.path.split("/").map(encodeURIComponent).join("/")}`;
        Quickshell.execDetached(["busctl", "--user", "call", "org.freedesktop.FileManager1", "/org/freedesktop/FileManager1", "org.freedesktop.FileManager1", "ShowItems", "ass", "1", uri, ""]);
    }

    /**
     * Removes a clipboard entry from the history.
     * @param {object} clip  entry from clipboard
     */
    function forget(clip) {
        Quickshell.execDetached(["sh", "-c", 'printf "%s" "$1" | cliphist delete', "hyprdora-clipboard", clip.line]);
        clipboard = clipboard.filter(c => c.line !== clip.line);
    }

    /** Reads the clipboard history again. */
    function refreshClipboard() {
        if (!clipboardReader.running)
            clipboardReader.running = true;
    }

    /** Reads the recently used files again, keeping the hundred newest that still exist. */
    function refreshRecent() {
        // Off, a program that does not follow the setting may still have written the list.
        if (!Settings.recentFiles) {
            recentFiles = [];
            return;
        }
        recentFile.reload();
        const found = [];
        const pattern = /<bookmark href="file:\/\/([^"]+)"[^>]*modified="([^"]+)"[\s\S]*?mime-type type="([^"]+)"/g;
        let m;
        while ((m = pattern.exec(recentFile.text())) !== null) {
            let path;
            try {
                path = decodeURIComponent(Strings.unescaped(m[1]));
            } catch (e) {
                continue;
            }
            found.push({
                path: path,
                modified: m[2],
                mime: m[3]
            });
        }
        found.sort((a, b) => b.modified.localeCompare(a.modified));
        const paths = found.slice(0, 100).map(f => f.path);
        const details = {};
        for (const f of found)
            details[f.path] = f;
        recentDetails = details;
        if (paths.length > 0 && !recentChecker.running) {
            recentChecker.command = ["sh", "-c", 'for p; do [ -e "$p" ] && printf "%s\n" "$p"; done', "hyprdora-recent", ...paths];
            recentChecker.running = true;
        } else if (paths.length === 0) {
            recentFiles = [];
        }
    }

    // Each recent file's type and time, by path, while the files are checked.
    property var recentDetails: ({})

    FileView {
        id: usageFile
        path: `${root.stateDir}/launcher.json`
        printErrors: false
        onLoaded: {
            try {
                root.usage = JSON.parse(text()) ?? {};
            } catch (e) {
                root.usage = {};
            }
        }
    }

    FileView {
        id: recentFile
        // Without a path it lets go of the text it has read, which it would keep once the file is removed.
        path: Settings.recentFiles ? RecentFiles.path : ""
        blockLoading: true
        printErrors: false
    }

    // Prints, of the paths given, those that exist, in their order.
    Process {
        id: recentChecker
        stdout: StdioCollector {
            onStreamFinished: root.recentFiles = text.split("\n").filter(Boolean).map(path => {
                const details = root.recentDetails[path];
                return FileSearch.entry(path, details?.mime ?? "", Date.parse(details?.modified) / 1000 || 0);
            })
        }
    }

    Process {
        id: clipboardReader
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            // Each line is an id, a tab and a preview.
            onStreamFinished: root.clipboard = text.split("\n").filter(Boolean).map(line => {
                const tab = line.indexOf("\t");
                return {
                    line: line,
                    id: line.slice(0, tab),
                    text: line.slice(tab + 1)
                };
            })
        }
    }
}
