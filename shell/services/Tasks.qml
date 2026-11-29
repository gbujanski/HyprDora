pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// Tasks from the Nextcloud accounts, for the calendar: the task lists, as Nextcloud Tasks keeps them, and
// their tasks not yet done, those due first, each subtask under the task it belongs to. Tasks also show on
// the day they are due, and today's with the overdue ones. The calendar's helper talks CalDAV and reads the
// app passwords from the keyring itself. A task ticked off leaves the list at once, with its subtasks; if
// the server refuses, it comes back with the next read.
Singleton {
    id: root

    // Accounts for the helper: [{ spec, key }], as the calendar has them.
    readonly property var accounts: CalendarEvents.accounts
    // [{ href, name, color, writable, account }]
    property var lists: []
    // [{ uid, href, etag, summary, description, start, startAllDay, due, dueAllDay, parent, priority, list,
    // listName, color }]; start and due as YYYY-MM-DD or YYYY-MM-DDTHH:MM, parent as a uid or empty.
    property var tasks: []
    property bool loaded: false
    property bool loading: reader.running
    // "" when idle, or "add", "complete" or "list" while a change is sent.
    property string busy: ""
    property string error: ""
    // Tasks ticked off and not yet confirmed by the server, by href.
    property var completing: ({})
    // The list new tasks went to last.
    property string lastList: ""
    // A task to change, asked for from the day's view; the tasks tab opens the form for it.
    property var requestedEdit: null

    readonly property var writableLists: lists.filter(l => l.writable)
    readonly property var shown: tasks.filter(t => !completing[t.href])
    // The shown tasks as rows of a tree: [{ task, depth }], each subtask under its task. One whose task is
    // done or on another list stands on its own.
    readonly property var rows: {
        const uids = new Set(shown.map(t => t.uid));
        const result = [];
        const add = (task, depth) => {
            result.push({
                task: task,
                depth: depth
            });
            for (const child of shown.filter(t => t.parent === task.uid))
                add(child, depth + 1);
        };
        for (const task of shown.filter(t => t.parent === "" || !uids.has(t.parent)))
            add(task, 0);
        return result;
    }

    /**
     * The tasks due on a day; for today, the overdue ones too.
     * @param {date} day  any time on that day
     * @returns {list}
     */
    function dueOn(day) {
        const key = CalendarEvents.key(day);
        const today = CalendarEvents.key(new Date());
        return shown.filter(t => t.due !== "" && (t.due.slice(0, 10) === key || (key === today && t.due.slice(0, 10) < today)));
    }

    /**
     * A task and its subtasks, at any depth.
     * @param {object} task  task from tasks
     * @returns {list}
     */
    function withSubtasks(task) {
        return shown.filter(t => t.parent === task.uid).reduce((all, child) => all.concat(withSubtasks(child)), [task]);
    }

    /** Reads the task lists and their tasks again. */
    function refresh() {
        if (accounts.length === 0 || reader.running)
            return;
        reader.command = [CalendarEvents.helper, "tasks", ...accounts.map(a => a.spec)];
        reader.running = true;
    }

    /**
     * The helper's argument for the account of a task list.
     * @param {string} list  list href
     * @returns {string} empty when unknown
     */
    function accountOf(list) {
        const key = lists.find(l => l.href === list)?.account;
        return accounts.find(a => a.key === key)?.spec ?? "";
    }

    /** The list a new task goes to: the one used last, or the first. */
    function preferredList() {
        return writableLists.some(l => l.href === lastList) ? lastList : (writableLists[0]?.href ?? "");
    }

    /**
     * Adds a task.
     * @param {object} task  { summary, description, start, due, parent }, as the helper takes it
     * @param {string} list  list href
     */
    function add(task, list) {
        const account = accountOf(list);
        if (task.summary.trim() === "" || account === "" || busy !== "")
            return;
        lastList = list;
        run("add", [CalendarEvents.helper, "add-task", account, list], JSON.stringify(task));
    }

    /**
     * Changes a task.
     * @param {object} task  task from tasks
     * @param {object} values  { summary, description, start, due, parent }
     */
    function edit(task, values) {
        const account = accountOf(task.list);
        if (values.summary.trim() === "" || account === "" || busy !== "")
            return;
        run("edit", [CalendarEvents.helper, "edit-task", account, task.href, task.etag], JSON.stringify(values));
    }

    /**
     * Ticks a task off, with its subtasks.
     * @param {object} task  task from tasks
     */
    function complete(task) {
        const account = accountOf(task.list);
        if (account === "" || busy !== "")
            return;
        const all = withSubtasks(task);
        const next = Object.assign({}, completing);
        for (const t of all)
            next[t.href] = true;
        completing = next;
        run("complete", [CalendarEvents.helper, "complete", account, ...all.reduce((args, t) => args.concat([t.href, t.etag]), [])], "");
    }

    /** Makes a task list, named in the interface language, on the first Nextcloud account. */
    function createList() {
        if (accounts.length === 0 || busy !== "")
            return;
        run("list", [CalendarEvents.helper, "add-list", accounts[0].spec, I18n.t("tasks.defaultList")], "");
    }

    function run(action, command, input) {
        error = "";
        busy = action;
        writer.input = input;
        writer.command = command;
        writer.stdinEnabled = input !== "";
        writer.running = true;
    }

    // An account signed in or out changes the lists at once.
    onAccountsChanged: {
        lists = [];
        tasks = [];
        loaded = false;
        refresh();
    }

    // { "lists", "tasks", "failed" }; an account not reached keeps what was shown.
    Process {
        id: reader
        // A helper that fails says nothing on its output.
        onExited: exitCode => {
            if (exitCode === 0)
                return;
            root.loaded = true;
            root.error = exitCode === 4 ? I18n.t("calendar.error.offline") : exitCode === 3 ? I18n.t("calendar.error.password") : I18n.t("tasks.error.read");
        }
        stdout: StdioCollector {
            onStreamFinished: {
                let reply;
                try {
                    reply = JSON.parse(text);
                } catch (e) {
                    return;
                }
                root.loaded = true;
                if (reply.failed.length > 0 && reply.lists.length === 0) {
                    root.error = I18n.t("calendar.error.offline");
                    return;
                }
                root.lists = reply.lists;
                root.tasks = reply.tasks;
                root.completing = {};
            }
        }
    }

    Process {
        id: writer

        property string input: ""

        stderr: StdioCollector {
            id: writerErrors
        }

        onStarted: {
            if (input !== "") {
                write(input);
                stdinEnabled = false;
            }
        }

        onExited: exitCode => {
            const action = root.busy;
            root.busy = "";
            if (exitCode !== 0) {
                console.warn(log, writerErrors.text.trim());
                root.error = exitCode === 4 ? I18n.t("calendar.error.offline") : exitCode === 3 ? I18n.t("calendar.error.password") : I18n.t(`tasks.error.${action}`);
            }
            root.refresh();
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.tasks"
    }
}
