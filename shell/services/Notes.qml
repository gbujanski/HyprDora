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
// text as a second item in the keyring, never beside the database's text. The database says what there is, a
// draft's text too: a keyring item it does not back, left over from work cut short or from a keyring locked
// when it was to go, is never read, and is removed once it can be.
// Text the keyring did not take, as when its unlocking is cancelled, is held in memory alone until it does.
// Each database has an id of its own, an attribute of each of its items, so that another database, as a
// test's, never reads, writes or removes this one's items.
Singleton {
    id: root

    // [{ id, title, body, draft, draftText, secret, created, modified }], the last changed first; body is empty
    // for a secret. draft is null without one; for a secret it is the title, and draftText says whether the
    // keyring has a text of the draft's own.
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
    // The drafts' texts the keyring did not take, by their note's id. Each is the note's latest, newer than
    // its draft in the keyring, and is lost with the shell, as nothing else may keep a secret.
    property var held: ({})
    // Whether the shell still has something of a secret note to bring to the keyring, or a change there under
    // way, which its stopping would lose or cut short.
    readonly property bool unsettled: working || Object.keys(held).length > 0

    // A secret note's text read for showing it.
    signal secretRead(int id, string text)
    // A secret note's title and text saved.
    signal secretSaved(int id)
    // The keyring did not do its part for a secret note: "save" its text, keep its "draft" or "read" it. Other
    // work for the same note may still be waiting its turn.
    signal keyringFailed(int id, string work)

    readonly property var db: LocalStorage.openDatabaseSync("hyprdora-notes", "", "HyprDora notes", 1000000, created => {
        created.changeVersion("", "3", tx => tx.executeSql("CREATE TABLE notes (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL DEFAULT '', body TEXT NOT NULL DEFAULT '', secret INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL, modified INTEGER NOT NULL, draft TEXT, draftText INTEGER NOT NULL DEFAULT 0)"));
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
        const from = db.version;
        if (from !== "1" && from !== "2")
            return;
        db.changeVersion(from, "3", tx => {
            // Version 2: drafts.
            if (from === "1")
                tx.executeSql("ALTER TABLE notes ADD COLUMN draft TEXT");
            // Version 3: whether a secret's draft has a text of its own. Not known of those there are, so the
            // keyring is asked.
            tx.executeSql("ALTER TABLE notes ADD COLUMN draftText INTEGER NOT NULL DEFAULT 0");
            tx.executeSql("UPDATE notes SET draftText = 1 WHERE secret = 1 AND draft IS NOT NULL");
        });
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
                    draftText: r.hasDraft === 1 && r.draftText === 1,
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
     * Gives whether a secret note's draft has a text of its own in the keyring.
     * @param {int} id  note
     * @returns {bool}
     */
    function hasDraftText(id) {
        return notes.find(n => n.id === id)?.draftText ?? false;
    }

    /**
     * Gives whether a secret note's draft text waits in memory, not taken by the keyring.
     * @param {int} id  note
     * @returns {bool}
     */
    function isHeld(id) {
        return held[id] !== undefined;
    }

    /**
     * Holds a secret note's draft text in memory, or lets go of it.
     * @param {int} id  note
     * @param {string} text  the text, or null to let go
     */
    function hold(id, text) {
        const next = Object.assign({}, held);
        if (text === null)
            delete next[id];
        else
            next[id] = text;
        held = next;
    }

    /**
     * Marks a secret note's draft in the database, with the title typed. A new draft has no text yet, whatever
     * an earlier one left in the keyring.
     * @param {int} id  note
     * @param {string} title  the title typed
     */
    function markSecretDraft(id, title) {
        db.transaction(tx => tx.executeSql("UPDATE notes SET draftText = draftText AND draft IS NOT NULL, draft = ? WHERE id = ? AND secret = 1", [title.trim(), id]));
        reload();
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
     * Finds the keyring's items by their attributes, without unlocking it.
     * @param {list<string>} match  attribute names and values
     * @param {function} done  called with the paths of the unlocked and of the locked items, or with nothing
     *                         if the keyring did not answer
     */
    function searchItems(match, done) {
        secretService(["call", "org.freedesktop.secrets", "/org/freedesktop/secrets", "org.freedesktop.Secret.Service", "SearchItems", "a{ss}", String(match.length / 2)].concat(match), found => done(found?.[0], found?.[1]));
    }

    /**
     * Writes a secret note's text, or its draft's, to the keyring; within a step. The item's label
     * leaves out the title, as it shows in secret-tool's arguments and a title may hold the secret: an
     * ordinary note's is the first line of the text about to become secret.
     * @param {int} id  note
     * @param {bool} draft  whether the draft's
     * @param {string} text  the secret
     * @param {function} done  called with whether it was stored
     */
    function write(id, draft, text, done) {
        secretTool(["store", `--label=HyprDora: note${draft ? " (draft)" : ""}`].concat(keyringItem(id, draft)), text, (output, ok) => {
            if (!ok) {
                console.warn(log, "the keyring did not take note", id);
                keyringFailed(id, draft ? "draft" : "save");
            }
            done(ok);
        });
    }

    /**
     * Reads a secret note's text, or its draft's, from the keyring; within a step.
     * @param {int} id  note
     * @param {bool} draft  whether the draft's
     * @param {function} done  called with the text, or null if it was not read, and then whether the keyring
     *                         has no such item, rather than being locked or not answering
     */
    function read(id, draft, done) {
        const item = keyringItem(id, draft);
        secretTool(["lookup"].concat(item), null, (text, ok) => {
            if (ok) {
                done(text, false);
                return;
            }
            // secret-tool fails alike without the item and with its unlocking cancelled; the search also
            // finds the items of a locked keyring, without unlocking it.
            searchItems(item, (open, locked) => done(null, open?.length === 0 && locked?.length === 0));
        });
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
     * Queues the removal of a note's text and draft from the keyring, and of a draft's held in memory.
     * @param {int} id  note
     */
    function clearNote(id) {
        enqueue(done => {
            hold(id, null);
            clear(id, false, () => clear(id, true, done));
        });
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
     * the text as the draft's item in the keyring, or in memory if the keyring does not take it. The secret
     * itself stays as it was saved.
     * @param {int} id  note
     * @param {string} title  the title typed
     * @param {string} text  the text typed, or null to keep the draft's text as it is
     */
    function saveSecretDraft(id, title, text) {
        enqueue(done => {
            markSecretDraft(id, title);
            if (text === null) {
                done();
                return;
            }
            write(id, true, text, ok => {
                if (ok) {
                    // Only now, so that a text an earlier draft left there is never taken for this one's.
                    db.transaction(tx => tx.executeSql("UPDATE notes SET draftText = 1 WHERE id = ? AND secret = 1 AND draft IS NOT NULL", [id]));
                    reload();
                    hold(id, null);
                } else {
                    hold(id, text);
                }
                done();
            });
        });
    }

    /**
     * Saves a secret note's title and text, which ends its draft, then says so with secretSaved. Without a
     * text given, a draft's text is saved as it is, unseen. When the keyring does not give the draft's text
     * or take the note's, what was to be saved stays as the draft.
     * @param {int} id  note
     * @param {string} title  its title
     * @param {string} text  its text as shown, or null when it was not shown
     */
    function saveSecret(id, title, text) {
        enqueue(done => {
            // The draft's item goes before its mark, so the keyring never holds a draft the database does not
            // know of.
            const finish = () => clear(id, true, () => {
                    hold(id, null);
                    db.transaction(tx => tx.executeSql("UPDATE notes SET title = ?, draft = NULL, modified = ? WHERE id = ? AND secret = 1", [title.trim(), Date.now(), id]));
                    reload();
                    secretSaved(id);
                    done();
                });
            const store = secret => {
                // A draft until the keyring has it: the note may close and open again while its unlocking is
                // asked for, and leaving it then asks before dropping the text.
                markSecretDraft(id, title);
                write(id, false, secret, ok => {
                    if (ok) {
                        finish();
                        return;
                    }
                    // The note may have closed meanwhile, so nothing else has the text.
                    hold(id, secret);
                    done();
                });
            };
            if (text !== null)
                store(text);
            else if (isHeld(id))
                store(held[id]);
            else if (hasDraftText(id))
                read(id, true, (draft, absent) => {
                    if (draft !== null) {
                        store(draft);
                    } else if (absent) {
                        finish();
                    } else {
                        console.warn(log, "the keyring did not give the draft of note", id);
                        markSecretDraft(id, title);
                        keyringFailed(id, "save");
                        done();
                    }
                });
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
        searchItems(["application", "hyprdora"].concat(match), (open, locked) => {
            const paths = open ?? [];
            const whole = locked?.length === 0;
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
     * their secret note, and a draft with a text for a draft's item; others are left as they are. Tried at
     * each start until it has once seen the whole keyring unlocked.
     */
    function adoptKeyring() {
        enqueue(done => forEachNoteItem([], (path, id, draft, attributes, next) => {
                const note = notes.find(n => n.id === id);
                if (attributes["notes-db"] !== undefined || !note?.secret || (draft && !note.draftText)) {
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
     * a draft's where it knows of no draft's text. Those of a locked keyring wait for another time.
     */
    function tidyKeyring() {
        enqueue(done => forEachNoteItem(["notes-db", keyringId], (path, id, draft, attributes, next) => {
                const note = notes.find(n => n.id === id);
                if (note?.secret && (!draft || note.draftText)) {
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
                hold(id, null);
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
        clearNote(id);
    }

    /**
     * Turns an ordinary note into a secret one, its text moving to the keyring, or back. A note made secret
     * starts without a title, as its first line, the title until then, may be the secret itself.
     * @param {int} id  note
     * @param {bool} on  whether it becomes secret
     * @param {string} text  the note's text: the body now, or the secret shown, its draft's if it has one
     */
    function setSecret(id, on, text) {
        if (on) {
            converting = converting.concat([id]);
            enqueue(done => write(id, false, text, ok => {
                    if (ok) {
                        db.transaction(tx => tx.executeSql("UPDATE notes SET secret = 1, title = '', body = '', draft = NULL, modified = ? WHERE id = ?", [Date.now(), id]));
                        reload();
                    }
                    converting = converting.filter(c => c !== id);
                    done();
                }));
        } else {
            // Its title becomes its first line again, as an ordinary note's is.
            db.transaction(tx => tx.executeSql("UPDATE notes SET secret = 0 WHERE id = ?", [id]));
            save(id, text);
            clearNote(id);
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
            const give = text => {
                if (text !== null) {
                    secretRead(id, text);
                } else {
                    console.warn(log, "the keyring did not give the text of note", id);
                    keyringFailed(id, "read");
                }
                done();
            };
            // A draft of the title alone has no text of its own. One whose text could not be read does not show
            // the saved text in its place, as a change to that would be kept over the draft.
            if (isHeld(id))
                give(held[id]);
            else if (hasDraftText(id))
                read(id, true, (text, absent) => absent ? read(id, false, give) : give(text));
            else
                read(id, false, give);
        });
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
                Lock.clearWrongPasswords();
                root.now = Date.now();
                root.unlockedUntil = root.now + 5 * 60 * 1000;
            } else {
                root.checkError = "failed";
            }
        }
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
