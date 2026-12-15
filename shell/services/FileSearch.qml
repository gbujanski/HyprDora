pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base

// The files and folders in the home folder, for the launcher to search by name. fd lists them each time the
// launcher opens, which is quick enough to need no index, and they are dropped when it closes. Left out are
// hidden files, those a project's .gitignore names, node_modules, and other file systems mounted in the home
// folder, since a network one that stopped answering would hold up the search.
Singleton {
    id: root

    // [{ path, key, mime, time }]: key is the normalized name, mime is known for folders alone, time is the last
    // change in seconds. The rest is worked out for the files shown, as there may be a hundred thousand here.
    property var files: []

    readonly property string home: Quickshell.env("HOME")

    // Whether the launcher is open, so that a list finished after it closed is not kept.
    property bool wanted: false

    // Types by file name extension, from the system's table of them.
    readonly property var types: {
        const found = new Map();
        // Lines are "weight:type:pattern", the heaviest first.
        for (const line of typesFile.text().split("\n")) {
            const m = /^\d+:([^:]+):\*\.([^*?[\]:]+)/.exec(line);
            if (m && !found.has(m[2]))
                found.set(m[2], m[1]);
        }
        return found;
    }

    /** Lists the files. */
    function load() {
        wanted = true;
        finder.running = true;
    }

    /** Drops the list. */
    function unload() {
        wanted = false;
        files = [];
    }

    /**
     * A file as the search keeps it.
     * @param {string} path  absolute path
     * @param {string} mime  type, or "" to leave it to the name
     * @param {real} time  last change or use, in seconds
     * @returns {object} { path, key, mime, time }
     */
    function entry(path, mime, time) {
        return {
            path: path,
            key: Strings.normalized(path.slice(path.lastIndexOf("/") + 1)),
            mime: mime,
            time: time
        };
    }

    /**
     * A file as the launcher shows it.
     * @param {object} file  from entry()
     * @returns {object} { path, name, folder, mime }
     */
    function describe(file) {
        const slash = file.path.lastIndexOf("/");
        const name = file.path.slice(slash + 1);
        const folder = file.path.slice(0, slash) || "/";
        return {
            path: file.path,
            name: name,
            folder: folder === home || folder.startsWith(`${home}/`) ? `~${folder.slice(home.length)}` : folder,
            mime: file.mime || typeOf(name)
        };
    }

    /**
     * A file's type by its name, the longest known extension first, so "a.tar.gz" is an archive of its own kind.
     * @param {string} name  file name
     * @returns {string} type, or "" when unknown
     */
    function typeOf(name) {
        const parts = name.toLowerCase().split(".");
        for (let i = 1; i < parts.length; i++) {
            const type = types.get(parts.slice(i).join("."));
            if (type)
                return type;
        }
        return "";
    }

    FileView {
        id: typesFile
        path: "/usr/share/mime/globs2"
        blockLoading: true
        printErrors: false
    }

    Process {
        id: finder
        command: ["fd", "--one-file-system", "--exclude", "node_modules", ".", root.home, "--exec-batch", "stat", "--printf", "%Y %f %n\\0"]
        stdout: StdioCollector {
            // Each entry is the time of the last change, the mode in hexadecimal and the path.
            onStreamFinished: {
                if (!root.wanted)
                    return;
                root.files = text.split("\0").filter(Boolean).map(line => {
                    const [time, mode] = line.split(" ", 2);
                    const folder = (parseInt(mode, 16) & 0xf000) === 0x4000;
                    return root.entry(line.slice(time.length + mode.length + 2), folder ? "inode/directory" : "", Number(time));
                });
            }
        }
    }
}
