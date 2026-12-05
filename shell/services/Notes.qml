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
// which counts for five minutes. A note may have a draft, what was typed and not saved yet, kept apart from
// the note itself: an ordinary note's text in the database; a secret note's title in the database and its
// text as a second item in the keyring, never beside the database's text. The database says what there is:
// a keyring item it does not back is left over from work cut short, and is removed; a draft it marks without
// an item in the keyring has a title of its own alone, or its text was cut short, and the saved text shows.
// Each database has an id of its own, an attribute of each of its items, so that another database, as a
// test's, never reads, writes or removes this one's items. Copying a secret marks the copy
// sensitive, so it stays out of the clipboard history, and clears the clipboard 30 seconds later if it still
// holds it.
Singleton {
    id: root

    // [{ id, title, body, draft, secret, created, modified }], the last changed first; body is empty for a
    // secret. draft is null without one; for a secret it is the title, its text being in the keyring.
    property var notes: []
    // Until when the account's password counts for showing secrets, in milliseconds since the epoch.
    property real unlockedUntil: 0
    readonly property bool unlocked: unlockedUntil > now
    property real now: Date.now()
    // A password check under way, and why the last one failed.
    readonly property bool checking: pam.active
    property string checkError: ""
    property string pendingPassword: ""
    // This database's id, which its keyring items carry.
    property string keyringId: ""
    // The notes whose text is on its way to the keyring to become secret.
    property var converting: []
    // Keyring work, done one step at a time in the order asked: a draft written on hiding is there for the
    // next showing, and the clearing after a delete comes after any write still under way, so no secret
    // is left behind without its note.
    property var steps: []
    property bool working: false

    // A secret note's text read for showing it.
    signal secretRead(int id, string text)
    // A secret note's title and text saved.
    signal secretSaved(int id)
    // The keyring did not take a secret note's text or draft.
    signal keyringFailed(int id)

    readonly property var db: LocalStorage.openDatabaseSync("hyprdora-notes", "", "HyprDora notes", 1000000, created => {
        created.changeVersion("", "2", tx => tx.executeSql("CREATE TABLE notes (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL DEFAULT '', body TEXT NOT NULL DEFAULT '', secret INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL, modified INTEGER NOT NULL, draft TEXT)"));
    })

    /**
     * Reads a value kept about this database.
     * @param {string} key  its name
     * @returns {string} the value, or "" without one
     */
    function meta(key) {
        let value = "";
        db.transaction(tx => {
            tx.executeSql("CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)");
            const rows = tx.executeSql("SELECT value FROM meta WHERE key = ?", [key]).rows;
            if (rows.length > 0)
                value = rows.item(0).value;
        });
        return value;
    }

    /**
     * Keeps a value about this database.
     * @param {string} key  its name
     * @param {string} value  the value
     */
    function setMeta(key, value) {
        db.transaction(tx => tx.executeSql("INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", [key, value]));
    }

    /** Reads this database's id, making one the first time. */
    function ensureKeyringId() {
        let id = meta("keyring");
        if (id === "") {
            // Only to tell databases apart, so it needs to be unique, not secret.
            id = Qt.md5(`${Date.now()} ${Math.random()} ${Math.random()}`);
            setMeta("keyring", id);
        }
        keyringId = id;
    }

    /** Brings a database made by an older version up to date. */
    function migrate() {
        // Version 2: drafts.
        if (db.version === "1")
            db.changeVersion("1", "2", tx => tx.executeSql("ALTER TABLE notes ADD COLUMN draft TEXT"));
    }

    /**
     * Gives an ordinary note's title: its first line that is not blank.
     * @param {string} body  text
     * @returns {string}
     */
    function titleOf(body) {
        return body.split("\n").find(line => line.trim() !== "")?.trim() ?? "";
    }

    /** Reads the notes again. */
    function reload() {
        const list = [];
        db.readTransaction(tx => {
            const rows = tx.executeSql("SELECT *, draft IS NOT NULL AS hasDraft FROM notes ORDER BY modified DESC").rows;
            for (let i = 0; i < rows.length; i++) {
                const r = rows.item(i);
                list.push({
                    id: r.id,
                    title: r.title,
                    body: r.body,
                    draft: r.hasDraft ? r.draft : null,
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
     * Saves an ordinary note's text, which ends its draft; its first line becomes the title.
     * @param {int} id  note
     * @param {string} body  text
     */
    function save(id, body) {
        db.transaction(tx => tx.executeSql("UPDATE notes SET title = ?, body = ?, draft = NULL, modified = ? WHERE id = ? AND secret = 0", [titleOf(body), body, Date.now(), id]));
        reload();
    }

    /**
     * Gives the attributes of a secret note's text in the keyring, or of its draft's.
     * @param {int} id  note
     * @param {bool} draft  whether the draft's
     * @returns {list<string>}
     */
    function keyringItem(id, draft) {
        return ["application", "hyprdora", "notes-db", keyringId, draft ? "note-draft" : "note", String(id)];
    }

    /**
     * Gives whether a note has a draft.
     * @param {int} id  note
     * @returns {bool}
     */
    function hasDraft(id) {
        return notes.find(n => n.id === id)?.draft != null;
    }

    /**
     * Queues a step of keyring work.
     * @param {function} step  called with a function to call once it is done
     */
    function enqueue(step) {
        steps = steps.concat([step]);
        if (!working)
            next();
    }

    /** Starts the next step of keyring work, if any. */
    function next() {
        working = steps.length > 0;
        if (!working)
            return;
        const step = steps[0];
        steps = steps.slice(1);
        step(() => Qt.callLater(next));
    }

    /**
     * Runs a program, a secret on its standard input so it never shows in a command line.
     * @param {list<string>} command  the program and its arguments
     * @param {string} input  what to give it, or null
     * @param {function} done  called with its output and whether it succeeded
     */
    function run(command, input, done) {
        const call = keyringCall.createObject(root, {
            input: input,
            done: done,
            stdinEnabled: input !== null
        });
        call.command = command;
        call.running = true;
    }

    /**
     * Runs secret-tool.
     * @param {list<string>} args  its arguments
     * @param {string} input  a secret to give it, or null
     * @param {function} done  called with its output and whether it succeeded
     */
    function secretTool(args, input, done) {
        run(["secret-tool"].concat(args), input, done);
    }

    /**
     * Calls the keyring's Secret Service over D-Bus, with busctl's JSON output.
     * @param {list<string>} args  busctl's arguments after its options
     * @param {function} done  called with the result's data, or null if it failed
     */
    function secretService(args, done) {
        // After "--", an argument is never read as an option, whatever an item's attribute holds.
        run(["busctl", "--user", "--json=short", "--"].concat(args), null, (output, ok) => {
            let data = null;
            try {
                data = ok ? JSON.parse(output).data : null;
            } catch (e) {
                console.warn(log, "unreadable busctl output");
            }
            done(data);
        });
    }

    /**
     * Writes a secret note's text, or its draft's, to the keyring; within a step.
     * @param {int} id  note
     * @param {bool} draft  whether the draft's
     * @param {string} text  the secret
     * @param {function} done  called with whether it was stored
     */
    function write(id, draft, text, done) {
        const title = notes.find(n => n.id === id)?.title || "note";
        secretTool(["store", `--label=HyprDora: ${title}${draft ? " (draft)" : ""}`].concat(keyringItem(id, draft)), text, (output, ok) => {
            if (!ok) {
                console.warn(log, "the keyring did not take note", id);
                keyringFailed(id);
            }
            done(ok);
        });
    }

    /**
     * Reads a secret note's text, or its draft's, from the keyring; within a step.
     * @param {int} id  note
     * @param {bool} draft  whether the draft's
     * @param {function} done  called with the text and whether the keyring has it
     */
    function read(id, draft, done) {
        secretTool(["lookup"].concat(keyringItem(id, draft)), null, done);
    }

    /**
     * Removes a secret note's text, or its draft's, from the keyring; within a step.
     * @param {int} id  note
     * @param {bool} draft  whether the draft's
     * @param {function} done  called once it is gone
     */
    function clear(id, draft, done) {
        secretTool(["clear"].concat(keyringItem(id, draft)), null, () => done());
    }

    /**
     * Keeps an ordinary note's unsaved text; the note stays as it was saved, its time and place too.
     * @param {int} id  note
     * @param {string} text  the text typed
     */
    function saveDraft(id, text) {
        db.transaction(tx => tx.executeSql("UPDATE notes SET draft = ? WHERE id = ? AND secret = 0", [text, id]));
        reload();
    }

    /**
     * Keeps a secret note's unsaved title and text: the title, which marks the draft, in the database, then
     * the text as the draft's item in the keyring. The secret itself stays as it was saved.
     * @param {int} id  note
     * @param {string} title  the title typed
     * @param {string} text  the text typed, or null to keep the draft's text as it is
     */
    function saveSecretDraft(id, title, text) {
        enqueue(done => {
            // The mark first, so the keyring never holds a draft the database does not know of; put back as it
            // was if the keyring does not take the text, so no draft is listed that has nothing to show.
            const before = notes.find(n => n.id === id)?.draft ?? null;
            db.transaction(tx => tx.executeSql("UPDATE notes SET draft = ? WHERE id = ? AND secret = 1", [title.trim(), id]));
            reload();
            if (text === null) {
                done();
                return;
            }
            write(id, true, text, ok => {
                if (!ok) {
                    db.transaction(tx => {
                        if (before === null)
                            tx.executeSql("UPDATE notes SET draft = NULL WHERE id = ?", [id]);
                        else
                            tx.executeSql("UPDATE notes SET draft = ? WHERE id = ?", [before, id]);
                    });
                    reload();
                }
                done();
            });
        });
    }

    /**
     * Saves a secret note's title and text, which ends its draft, then says so with secretSaved. Without a
     * text given, a draft's text is saved as it is, unseen. On a failed write the draft stays as it was.
     * @param {int} id  note
     * @param {string} title  its title
     * @param {string} text  its text as shown, or null when it was not shown
     */
    function saveSecret(id, title, text) {
        enqueue(done => {
            // The draft's item goes before its mark, so the keyring never holds a draft the database does not
            // know of.
            const finish = () => clear(id, true, () => {
                    db.transaction(tx => tx.executeSql("UPDATE notes SET title = ?, draft = NULL, modified = ? WHERE id = ? AND secret = 1", [title.trim(), Date.now(), id]));
                    reload();
                    secretSaved(id);
                    done();
                });
            const store = secret => write(id, false, secret, ok => ok ? finish() : done());
            if (text !== null)
                store(text);
            else if (hasDraft(id))
                read(id, true, (draft, found) => found ? store(draft) : finish());
            else
                finish();
        });
    }

    /**
     * Goes through the notes' items in the unlocked keyring that match, by their attributes alone, never
     * their secrets; within a step. The online accounts' items, also HyprDora's, have neither attribute.
     * @param {list<string>} match  attribute names and values besides the application's
     * @param {function} visit  called with an item's path, the note's id, whether it is a draft's, its
     *                          attributes, and a function to call to go on
     * @param {function} done  called once all are seen, with whether the search answered and found no
     *                        locked items
     */
    function forEachNoteItem(match, visit, done) {
        secretService(["call", "org.freedesktop.secrets", "/org/freedesktop/secrets", "org.freedesktop.Secret.Service", "SearchItems", "a{ss}", String(1 + match.length / 2), "application", "hyprdora"].concat(match), found => {
            const paths = found?.[0] ?? [];
            const whole = found !== null && (found[1]?.length ?? 0) === 0;
            const check = () => {
                if (paths.length === 0) {
                    done(whole);
                    return;
                }
                const path = paths.shift();
                secretService(["get-property", "org.freedesktop.secrets", path, "org.freedesktop.Secret.Item", "Attributes"], attributes => {
                    const draft = attributes?.["note-draft"] !== undefined;
                    const value = draft ? attributes["note-draft"] : attributes?.note;
                    const id = Number(value);
                    if (value === undefined || String(id) !== value)
                        check();
                    else
                        visit(path, id, draft, attributes, check);
                });
            };
            check();
        });
    }

    /**
     * Gives this database's id to the items an older version left without one, where this database has
     * their secret note, and their draft's mark for a draft's item; others are left as they are. Tried at
     * each start until it has once seen the whole keyring unlocked.
     */
    function adoptKeyring() {
        enqueue(done => forEachNoteItem([], (path, id, draft, attributes, next) => {
                const note = notes.find(n => n.id === id);
                if (attributes["notes-db"] !== undefined || !note?.secret || (draft && note.draft === null)) {
                    next();
                    return;
                }
                const pairs = Object.entries(Object.assign({}, attributes, {
                    "notes-db": keyringId
                }));
                const args = ["--user", "--", "set-property", "org.freedesktop.secrets", path, "org.freedesktop.Secret.Item", "Attributes", "a{ss}", String(pairs.length)];
                pairs.forEach(pair => args.push(pair[0], pair[1]));
                run(["busctl"].concat(args), null, next);
            }, whole => {
                // Once a walk has seen the whole keyring unlocked it is done for good; a later one could only
                // take another database's old items, as a test's database might.
                if (whole)
                    setMeta("adopted", "1");
                done();
            }));
    }

    /**
     * Removes this database's keyring items it does not back: a note's text where it is not a secret note,
     * a draft's where it marks no draft. Those of a locked keyring wait for another time.
     */
    function tidyKeyring() {
        enqueue(done => forEachNoteItem(["notes-db", keyringId], (path, id, draft, attributes, next) => {
                const note = notes.find(n => n.id === id);
                if (note?.secret && (!draft || note.draft !== null)) {
                    next();
                    return;
                }
                console.info(log, "removing a keyring item left over, of note", id);
                clear(id, draft, next);
            }, done));
    }

    /**
     * Drops a note's draft, and a secret note's draft text from the keyring once any write of it is done.
     * @param {int} id  note
     */
    function discardDraft(id) {
        const drop = () => {
            db.transaction(tx => tx.executeSql("UPDATE notes SET draft = NULL WHERE id = ?", [id]));
            reload();
        };
        if (!notes.find(n => n.id === id)?.secret) {
            drop();
            return;
        }
        enqueue(done => clear(id, true, () => {
                drop();
                done();
            }));
    }

    /**
     * Deletes a note, and then a secret note's text and draft from the keyring.
     * @param {int} id  note
     */
    function remove(id) {
        db.transaction(tx => tx.executeSql("DELETE FROM notes WHERE id = ?", [id]));
        reload();
        // Always, as an ordinary note may be on its way to the keyring still; there is nothing to clear
        // otherwise.
        enqueue(done => clear(id, false, () => clear(id, true, done)));
    }

    /**
     * Turns an ordinary note into a secret one, its text moving to the keyring, or back.
     * @param {int} id  note
     * @param {bool} on  whether it becomes secret
     * @param {string} text  the note's text: the body now, or the secret shown, its draft's if it has one
     */
    function setSecret(id, on, text) {
        if (on) {
            converting = converting.concat([id]);
            enqueue(done => write(id, false, text, ok => {
                    if (ok) {
                        db.transaction(tx => tx.executeSql("UPDATE notes SET secret = 1, body = '', draft = NULL, modified = ? WHERE id = ?", [Date.now(), id]));
                        reload();
                    }
                    converting = converting.filter(c => c !== id);
                    done();
                }));
        } else {
            // Its title becomes its first line again, as an ordinary note's is.
            db.transaction(tx => tx.executeSql("UPDATE notes SET secret = 0 WHERE id = ?", [id]));
            save(id, text);
            enqueue(done => clear(id, false, () => clear(id, true, done)));
        }
    }

    /**
     * Reads a secret note's text for showing it, its draft's if it has one, then gives it with secretRead;
     * only while the password counts.
     * @param {int} id  note
     */
    function readSecret(id) {
        if (!unlocked)
            return;
        enqueue(done => {
            // Nothing found is not an empty secret: showing it as one could have it saved over the secret.
            const give = (text, found) => {
                if (found) {
                    secretRead(id, text);
                } else {
                    console.warn(log, "the keyring has no text of note", id);
                    keyringFailed(id);
                }
                done();
            };
            // A draft of the title alone has no text of its own.
            if (hasDraft(id))
                read(id, true, (text, found) => found ? give(text, true) : read(id, false, give));
            else
                read(id, false, give);
        });
    }

    /**
     * Copies a secret marked as sensitive, and clears the clipboard 30 seconds later if it still holds it.
     * @param {string} text  the secret
     */
    function copySecret(text) {
        const copier = keyringCall.createObject(root, {
            input: text,
            stdinEnabled: true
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

    Component.onCompleted: {
        migrate();
        ensureKeyringId();
        reload();
        if (meta("adopted") === "")
            adoptKeyring();
        tidyKeyring();
    }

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

    // A program given a secret on its standard input, which then closes, or reading one from its output.
    // It is done once both its output has ended and it has exited, in whichever order they come: the exit
    // says whether it succeeded, as whether the keyring had the item.
    Component {
        id: keyringCall

        Process {
            id: call

            property var input: null
            property var done: null
            property string output: ""
            property bool ok: false
            property int ended: 0
            property bool began: false

            function end() {
                // Exactly once, even should a signal come after a start that failed.
                if (++ended !== 2)
                    return;
                done?.(output, ok);
                destroy();
            }

            // A program that does not start sends neither its exit nor its output's end, only this; the queue
            // would wait for it for ever.
            onRunningChanged: {
                if (running || began)
                    return;
                console.warn(log, "could not start", command[0]);
                ended = 1;
                end();
            }
            onStarted: {
                began = true;
                if (input === null)
                    return;
                write(input);
                input = null;
                stdinEnabled = false;
            }
            stdout: StdioCollector {
                onStreamFinished: {
                    call.output = text;
                    call.end();
                }
            }
            onExited: exitCode => {
                // wl-copy leaves a child holding the clipboard, and its output, behind.
                if (call.done === null) {
                    call.destroy();
                    return;
                }
                call.ok = exitCode === 0;
                call.end();
            }
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.notes"
    }
}
