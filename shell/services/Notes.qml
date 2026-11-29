pragma Singleton

import QtQuick
import QtQuick.LocalStorage
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam

// Quick notes kept on this computer, in an SQLite database Qt keeps in
// ~/.local/share/quickshell/QML/OfflineStorage/Databases. A note's title is its first line. A secret note,
// for a key or a password kept for a while, has its own title in the database and its text in the user's
// keyring, which the login password encrypts on disk; showing that text asks for the account's password,
// which counts for five minutes. Copying it marks the copy sensitive, so it stays out of the clipboard
// history, and clears the clipboard 30 seconds later if it still holds it.
Singleton {
    id: root

    // [{ id, title, body, secret, created, modified }], the last changed first; body is empty for a secret.
    property var notes: []
    // Until when the account's password counts for showing secrets, in milliseconds since the epoch.
    property real unlockedUntil: 0
    readonly property bool unlocked: unlockedUntil > now
    property real now: Date.now()
    // A password check under way, and why the last one failed.
    readonly property bool checking: pam.active
    property string checkError: ""
    property string pendingPassword: ""

    readonly property var db: LocalStorage.openDatabaseSync("hyprdora-notes", "", "HyprDora notes", 1000000, created => {
        created.changeVersion("", "1", tx => tx.executeSql("CREATE TABLE notes (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL DEFAULT '', body TEXT NOT NULL DEFAULT '', secret INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL, modified INTEGER NOT NULL)"));
    })

    /** Reads the notes again. */
    function reload() {
        const list = [];
        db.readTransaction(tx => {
            const rows = tx.executeSql("SELECT * FROM notes ORDER BY modified DESC").rows;
            for (let i = 0; i < rows.length; i++) {
                const r = rows.item(i);
                list.push({
                    id: r.id,
                    title: r.title,
                    body: r.body,
                    secret: r.secret === 1,
                    created: r.created,
                    modified: r.modified
                });
            }
        });
        notes = list;
    }

    /**
     * Makes an empty note.
     * @returns {int} its id
     */
    function create() {
        let id = 0;
        const time = Date.now();
        db.transaction(tx => {
            id = Number(tx.executeSql("INSERT INTO notes (created, modified) VALUES (?, ?)", [time, time]).insertId);
        });
        reload();
        return id;
    }

    /**
     * Saves an ordinary note's text; its first line becomes the title.
     * @param {int} id  note
     * @param {string} body  text
     */
    function save(id, body) {
        const title = body.split("\n").find(line => line.trim() !== "")?.trim() ?? "";
        db.transaction(tx => tx.executeSql("UPDATE notes SET title = ?, body = ?, modified = ? WHERE id = ? AND secret = 0", [title, body, Date.now(), id]));
        reload();
    }

    /**
     * Renames a secret note, whose title is its own.
     * @param {int} id  note
     * @param {string} title  new title
     */
    function rename(id, title) {
        db.transaction(tx => tx.executeSql("UPDATE notes SET title = ?, modified = ? WHERE id = ?", [title.trim(), Date.now(), id]));
        reload();
    }

    /**
     * Deletes a note, and a secret note's text from the keyring.
     * @param {int} id  note
     */
    function remove(id) {
        db.transaction(tx => tx.executeSql("DELETE FROM notes WHERE id = ?", [id]));
        Quickshell.execDetached(["secret-tool", "clear", "application", "hyprdora", "note", String(id)]);
        reload();
    }

    /**
     * Turns an ordinary note into a secret one, its text moving to the keyring, or back.
     * @param {int} id  note
     * @param {bool} on  whether it becomes secret
     * @param {string} text  the note's text: the body now, or the secret read for showing it
     */
    function setSecret(id, on, text) {
        if (on) {
            storeSecret(id, text, () => {
                db.transaction(tx => tx.executeSql("UPDATE notes SET secret = 1, body = '', modified = ? WHERE id = ?", [Date.now(), id]));
                reload();
            });
        } else {
            db.transaction(tx => tx.executeSql("UPDATE notes SET secret = 0, body = ?, modified = ? WHERE id = ?", [text, Date.now(), id]));
            Quickshell.execDetached(["secret-tool", "clear", "application", "hyprdora", "note", String(id)]);
            reload();
        }
    }

    /**
     * Writes a secret note's text to the keyring, through standard input so it never shows in a command line.
     * @param {int} id  note
     * @param {string} text  the secret
     * @param {function} done  called once it is stored
     */
    function storeSecret(id, text, done) {
        const note = notes.find(n => n.id === id);
        const writer = secretWriter.createObject(root, {
            input: text,
            done: done ?? null
        });
        writer.command = ["secret-tool", "store", `--label=HyprDora: ${note?.title || "note"}`, "application", "hyprdora", "note", String(id)];
        writer.running = true;
        db.transaction(tx => tx.executeSql("UPDATE notes SET modified = ? WHERE id = ?", [Date.now(), id]));
    }

    /**
     * Reads a secret note's text from the keyring; only while the password counts.
     * @param {int} id  note
     * @param {function} done  called with the text
     */
    function readSecret(id, done) {
        if (!unlocked)
            return;
        const reader = secretReader.createObject(root, {
            done: done
        });
        reader.command = ["secret-tool", "lookup", "application", "hyprdora", "note", String(id)];
        reader.running = true;
    }

    /**
     * Copies a secret marked as sensitive, and clears the clipboard 30 seconds later if it still holds it.
     * @param {string} text  the secret
     */
    function copySecret(text) {
        const copier = secretWriter.createObject(root, {
            input: text
        });
        copier.command = ["wl-copy", "--sensitive"];
        copier.running = true;
        clearCheck.sum = Qt.md5(text);
        clearCheck.restart();
    }

    /**
     * Checks the account's password; while it counts, secrets can be shown.
     * @param {string} password  typed password
     */
    function unlock(password) {
        if (pam.active || password === "")
            return;
        checkError = "";
        pendingPassword = password;
        pam.start();
    }

    Component.onCompleted: reload()

    // The time the password counts until, checked while it counts.
    Timer {
        running: root.unlockedUntil > 0
        interval: 1000
        repeat: true
        onTriggered: {
            root.now = Date.now();
            if (!root.unlocked)
                root.unlockedUntil = 0;
        }
    }

    // The same check as the lock screen's.
    PamContext {
        id: pam

        config: "hyprdora-lock"

        onResponseRequiredChanged: {
            if (!responseRequired)
                return;
            respond(root.pendingPassword);
            root.pendingPassword = "";
        }

        onCompleted: result => {
            root.pendingPassword = "";
            if (result === PamResult.Success) {
                root.now = Date.now();
                root.unlockedUntil = root.now + 5 * 60 * 1000;
            } else {
                root.checkError = "failed";
            }
        }
    }

    // Clears the clipboard 30 seconds after a secret was copied, if it still holds it; compared by digest,
    // so the secret is not on a command line.
    Timer {
        id: clearCheck

        property string sum: ""

        interval: 30 * 1000
        onTriggered: Quickshell.execDetached(["sh", "-c", '[ "$(wl-paste --no-newline 2>/dev/null | md5sum | cut -d " " -f 1)" = "$1" ] && wl-copy --clear', "hyprdora-notes", sum])
    }

    // Gives a secret to a program on its standard input, which then closes, once the program has started.
    Component {
        id: secretWriter

        Process {
            id: writer

            property string input: ""
            property var done: null

            stdinEnabled: true
            onStarted: {
                write(input);
                input = "";
                stdinEnabled = false;
            }
            onExited: exitCode => {
                if (exitCode === 0 && writer.done)
                    writer.done();
                writer.destroy();
            }
        }
    }

    Component {
        id: secretReader

        Process {
            id: reader

            property var done: null

            stdout: StdioCollector {
                onStreamFinished: {
                    reader.done(text);
                    reader.destroy();
                }
            }
        }
    }
}
