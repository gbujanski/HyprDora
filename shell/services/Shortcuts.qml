pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.base
import qs.config

// Keyboard shortcuts with their descriptions, read from Hyprland, so changes in the user's binds.lua show too,
// in the groups binds.lua gives them, and the touchpad gestures after them. The settings and the cheat sheet
// both list them, reading them again each time they open and after Hyprland reloads.
//
// The settings change a default's keys or turn it off, and add shortcuts of the user's own, which start an
// application or a command. They are kept in the settings and written to shortcuts.lua in the user's Hyprland
// folder, which hypr/lib/binds.lua reads before binds.lua: a default moves there by its keys in
// hypr/binds.lua, which Hyprland gives back after its description, so a moved one is known by them. Hyprland
// reloads a file it has read when it changes, so only the first one written is reloaded by hand. While a new
// combination is recorded, Hyprland is in an empty submap, so the keys pressed reach the settings rather than
// start what they are bound to.
Singleton {
    id: root

    // [{ title, rows: [{ description, keys }] }], in the order of binds.lua, for the cheat sheet.
    property var groups: []
    // The same with what the settings change: each row's combos, [{ label, origin, off }], origin being the
    // default's keys, or "" for one the settings cannot change; turned off defaults are among them, and the
    // user's own shortcuts are not, as the settings list them from their own data.
    property var settingsGroups: []
    // Hyprland's bindings, as hyprctl lists them, for whether a combination is taken.
    property var binds: []

    // What a recorded combination goes to: { origin } for a default, { index } for one of the user's own, or
    // { name, app } or { name, command } for a new one; null while nothing is recorded.
    property var recording: null
    // Why the last combination was not taken.
    property string error: ""

    readonly property string customGroup: "Custom"
    // In a development shell every SUPER is ALT, or CTRL with ALT, as hypr/lib/binds.lua binds them.
    readonly property bool dev: !!Quickshell.env("HYPRDORA_SHELL")

    readonly property var keyNames: ({
            left: "←",
            right: "→",
            up: "↑",
            down: "↓",
            minus: "-",
            equal: "=",
            period: ".",
            comma: ",",
            semicolon: ";",
            apostrophe: "'",
            grave: "`",
            backslash: "\\",
            bracketleft: "[",
            bracketright: "]",
            slash: "/",
            Return: "Enter",
            BackSpace: "Backspace",
            Escape: "Esc",
            SPACE: "Space",
            "mouse:272": I18n.t("shortcuts.leftMouse"),
            "mouse:273": I18n.t("shortcuts.rightMouse"),
            mouse_down: I18n.t("shortcuts.wheelDown"),
            mouse_up: I18n.t("shortcuts.wheelUp")
        })

    // Hyprland does not list gestures the way it lists bindings, so these follow hypr/input.lua by hand.
    readonly property var gestures: [
        {
            description: I18n.t("shortcuts.gesture.workspace"),
            keys: I18n.t("shortcuts.gesture.threeFingers") + " ← →"
        },
        {
            description: I18n.t("shortcut.Windows and workspaces"),
            keys: I18n.t("shortcuts.gesture.threeFingers") + " ↑"
        },
        {
            description: I18n.t("shortcut.App launcher"),
            keys: I18n.t("shortcuts.gesture.pinchFour")
        }
    ]

    // Qt's keys as Hyprland names them, for the ones that are not a letter, a digit or a function key. A
    // symbol typed with SHIFT is named by its key, as Hyprland matches it, by the US layout most share.
    readonly property var qtKeyNames: ({
            [Qt.Key_Space]: "SPACE",
            [Qt.Key_Return]: "Return",
            [Qt.Key_Enter]: "Return",
            [Qt.Key_Tab]: "Tab",
            [Qt.Key_Backtab]: "Tab",
            [Qt.Key_Backspace]: "BackSpace",
            [Qt.Key_Delete]: "Delete",
            [Qt.Key_Insert]: "Insert",
            [Qt.Key_Home]: "Home",
            [Qt.Key_End]: "End",
            [Qt.Key_PageUp]: "Prior",
            [Qt.Key_PageDown]: "Next",
            [Qt.Key_Left]: "left",
            [Qt.Key_Right]: "right",
            [Qt.Key_Up]: "up",
            [Qt.Key_Down]: "down",
            [Qt.Key_Escape]: "Escape",
            [Qt.Key_Print]: "Print",
            [Qt.Key_Menu]: "Menu",
            [Qt.Key_Minus]: "minus",
            [Qt.Key_Underscore]: "minus",
            [Qt.Key_Equal]: "equal",
            [Qt.Key_Plus]: "equal",
            [Qt.Key_BracketLeft]: "bracketleft",
            [Qt.Key_BraceLeft]: "bracketleft",
            [Qt.Key_BracketRight]: "bracketright",
            [Qt.Key_BraceRight]: "bracketright",
            [Qt.Key_Backslash]: "backslash",
            [Qt.Key_Bar]: "backslash",
            [Qt.Key_Semicolon]: "semicolon",
            [Qt.Key_Colon]: "semicolon",
            [Qt.Key_Apostrophe]: "apostrophe",
            [Qt.Key_QuoteDbl]: "apostrophe",
            [Qt.Key_Comma]: "comma",
            [Qt.Key_Less]: "comma",
            [Qt.Key_Period]: "period",
            [Qt.Key_Greater]: "period",
            [Qt.Key_Slash]: "slash",
            [Qt.Key_Question]: "slash",
            [Qt.Key_QuoteLeft]: "grave",
            [Qt.Key_AsciiTilde]: "grave",
            [Qt.Key_Exclam]: "1",
            [Qt.Key_At]: "2",
            [Qt.Key_NumberSign]: "3",
            [Qt.Key_Dollar]: "4",
            [Qt.Key_Percent]: "5",
            [Qt.Key_AsciiCircum]: "6",
            [Qt.Key_Ampersand]: "7",
            [Qt.Key_Asterisk]: "8",
            [Qt.Key_ParenLeft]: "9",
            [Qt.Key_ParenRight]: "0"
        })

    // shortcuts.lua: each changed default, then the user's own under a heading of their own.
    readonly property string fileText: {
        const lines = ["-- Written by the shell from the settings, under Keyboard shortcuts. Changes of your own belong in", "-- binds.lua, which comes after this file and wins.", "return {"];
        for (const [origin, change] of Object.entries(Settings.shortcutChanges))
            lines.push(change.keys === "" ? `    { ${Strings.luaString(origin)}, false },` : `    { ${Strings.luaString(change.keys)}, from = ${Strings.luaString(origin)} },`);
        if (Settings.customShortcuts.length > 0)
            lines.push(`    { group = ${Strings.luaString(customGroup)} },`);
        for (const s of Settings.customShortcuts) {
            const action = s.app ? `act.app(${Strings.luaString(s.app)})` : `act.exec(${Strings.luaString(s.command)})`;
            lines.push(`    { ${Strings.luaString(s.keys)}, ${action}, ${Strings.luaString(s.name)} },`);
        }
        lines.push("}");
        return lines.join("\n") + "\n";
    }

    /** Reads the shortcuts from Hyprland again. */
    function refresh() {
        if (!reader.running)
            reader.running = true;
    }

    /**
     * Writes the modifiers of a binding the way they are pressed, such as SUPER + SHIFT.
     * @param {int} modmask  modifier bits from hyprctl
     * @returns {list} names
     */
    function modifiers(modmask) {
        return [[64, "SUPER"], [4, "CTRL"], [8, "ALT"], [1, "SHIFT"]].filter(m => modmask & m[0]).map(m => m[1]);
    }

    /**
     * Writes a combination as hypr/binds.lua does for the keys shown, such as SUPER + ← for SUPER + left.
     * @param {string} keys  combination such as "SUPER + left"
     * @returns {string}
     */
    function label(keys) {
        const parts = keys.split(" + ");
        const key = parts.pop();
        return [...parts, keyNames[key] ?? key].join(" + ");
    }

    /**
     * A combination in a form that does not depend on case or order, as hypr/lib/binds.lua compares them.
     * @param {string} keys  combination such as "SUPER + T"
     * @returns {string}
     */
    function normalized(keys) {
        return keys.split(" + ").map(k => k.toLowerCase()).sort().join("+");
    }

    /**
     * A combination as Hyprland has it bound: in a development shell with SUPER replaced.
     * @param {string} keys  combination such as "SUPER + T"
     * @returns {string}
     */
    function bound(keys) {
        return dev ? keys.replace("SUPER", keys.includes("ALT") ? "CTRL" : "ALT") : keys;
    }

    /**
     * Splits a description from hypr/lib/binds.lua into its group, text and origin, which tabs separate.
     * @param {string} description  hyprctl's description
     * @returns {object} { group, text, origin }
     */
    function parts(description) {
        const [group, text, origin] = description.includes("\t") ? description.split("\t") : ["", description, ""];
        return {
            group: group,
            text: text,
            origin: origin ?? ""
        };
    }

    /**
     * A shortcut's description in the interface language; one of a numbered series keeps its number.
     * @param {string} text  the description in binds.lua, such as "Workspace 3"
     * @returns {string}
     */
    function description(text) {
        const series = text.match(/^(.*\S) (\d+)$/);
        return series ? `${I18n.tOr(`shortcut.${series[1]}`, series[1])} ${series[2]}` : I18n.tOr(`shortcut.${text}`, text);
    }

    /**
     * Turns hyprctl bindings into groups of rows, with the defaults the settings turned off among them. Bindings
     * with the same description share a row, and numbered series such as Workspace 1 to 10 collapse into one.
     * @param {list} binds  hyprctl bindings
     * @returns {list} groups of { name, title, rows: [{ name, description, combos, series }] }
     */
    function grouped(binds) {
        const groupList = [];
        const groupsByName = {};
        const rowsByName = {};
        function row(groupName, text) {
            let group = groupsByName[groupName];
            if (!group) {
                group = groupsByName[groupName] = {
                    name: groupName,
                    rows: []
                };
                groupList.push(group);
            }
            const series = text.match(/^(.*\S) (\d+)$/);
            const name = series ? series[1] : text;
            let found = rowsByName[name];
            if (!found) {
                found = rowsByName[name] = {
                    name: name,
                    combos: [],
                    numbers: [],
                    seriesKeys: []
                };
                group.rows.push(found);
            }
            return [found, series];
        }
        for (const b of binds) {
            // Hardware keys carry their meaning printed on them, and a release binding only completes a press.
            if (!b.has_description || b.release || b.key.startsWith("XF86") || b.submap !== "")
                continue;
            const d = parts(b.description);
            const [found, series] = row(d.group, d.text);
            const key = keyNames[b.key] ?? b.key;
            if (series) {
                found.numbers.push(Number(series[2]));
                found.seriesKeys.push(key);
                found.seriesModifiers = modifiers(b.modmask);
            } else {
                // A mouse button cannot be recorded from the keyboard, and a key would not drag.
                found.combos.push({
                    label: [...modifiers(b.modmask), key].join(" + "),
                    origin: b.mouse ? "" : d.origin,
                    off: false
                });
            }
        }
        for (const [origin, change] of Object.entries(Settings.shortcutChanges))
            if (change.keys === "")
                row(change.group, change.description)[0].combos.push({
                    label: I18n.t("shortcuts.off"),
                    origin: origin,
                    off: true
                });
        // Shortcuts without a group, as from an older binds.lua, come last.
        const ordered = [...groupList.filter(g => g.name !== ""), ...groupList.filter(g => g.name === "")];
        return ordered.map(g => ({
                    name: g.name,
                    title: g.name === "" ? I18n.t("shortcuts.group.other") : I18n.tOr(`shortcuts.group.${g.name}`, g.name.toUpperCase()),
                    rows: g.rows.map(row => {
                        const description = I18n.tOr(`shortcut.${row.name}`, row.name);
                        if (row.numbers.length === 0)
                            return {
                                name: row.name,
                                description: description,
                                combos: row.combos,
                                series: false
                            };
                        return {
                            name: row.name,
                            description: `${description} ${Math.min(...row.numbers)}–${Math.max(...row.numbers)}`,
                            combos: [
                                {
                                    label: [...row.seriesModifiers, `${row.seriesKeys[0]}…${row.seriesKeys[row.seriesKeys.length - 1]}`].join(" + "),
                                    origin: "",
                                    off: false
                                }
                            ],
                            series: true
                        };
                    })
                }));
    }

    /**
     * The combination a key press makes, as hypr/binds.lua writes one. Escape alone cancels and Backspace alone
     * turns the shortcut off. SUPER is added to a combination without it, so a key alone, or with ALT, never
     * takes what is typed; function keys, Print and Menu alone stay alone. In a development shell ALT stands for
     * SUPER, as the outer session takes SUPER.
     * @param {var} event  a KeyEvent
     * @returns {var} the combination, "cancel", "off", or null while it is not one yet
     */
    function combination(event) {
        const mods = event.modifiers;
        const bare = !(mods & (Qt.MetaModifier | Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier));
        if (bare && event.key === Qt.Key_Escape)
            return "cancel";
        if (bare && event.key === Qt.Key_Backspace)
            return "off";
        let key = qtKeyNames[event.key];
        if (event.key >= Qt.Key_A && event.key <= Qt.Key_Z || event.key >= Qt.Key_0 && event.key <= Qt.Key_9)
            key = String.fromCharCode(event.key);
        else if (event.key >= Qt.Key_F1 && event.key <= Qt.Key_F24)
            key = `F${event.key - Qt.Key_F1 + 1}`;
        if (!key)
            return null;
        let names = [[Qt.MetaModifier, "SUPER"], [Qt.ControlModifier, "CTRL"], [Qt.AltModifier, "ALT"], [Qt.ShiftModifier, "SHIFT"]].filter(m => mods & m[0]).map(m => m[1]);
        if (dev && names.includes("ALT") && !names.includes("SUPER"))
            names = names.filter(n => n !== "ALT");
        const alone = bare && (/^F\d+$/.test(key) || key === "Print" || key === "Menu");
        if (!alone && !names.includes("SUPER"))
            names = ["SUPER", ...names];
        return [...names, key].join(" + ");
    }

    /**
     * What a combination starts now, unless it is what is being recorded.
     * @param {string} keys  combination such as "SUPER + T"
     * @param {var} target  what is being recorded, as in recording
     * @returns {string} its description, or "" when the combination is free
     */
    function takenBy(keys, target) {
        const wanted = normalized(bound(keys));
        const own = target.index !== undefined ? normalized(bound(Settings.customShortcuts[target.index].keys)) : "";
        for (const b of binds) {
            if (b.submap !== "" || normalized([...modifiers(b.modmask), b.key].join(" + ")) !== wanted)
                continue;
            const d = parts(b.description);
            if (target.origin !== undefined && d.origin === target.origin || wanted === own)
                return "";
            return d.text ? description(d.text) : label(bound(keys));
        }
        return "";
    }

    /**
     * Starts recording a combination for a shortcut, in Hyprland's empty submap.
     * @param {var} target  what it goes to, as in recording
     */
    function record(target) {
        error = "";
        recording = target;
        Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.submap(\"record\")"]);
    }

    /** Stops recording, leaving Hyprland's submap. */
    function stopRecording() {
        if (recording === null)
            return;
        recording = null;
        Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.submap(\"reset\")"]);
    }

    /**
     * Takes a key press while recording: gives the shortcut its combination, turns it off or cancels.
     * @param {var} event  a KeyEvent
     * @returns {bool} whether the key was taken
     */
    function press(event) {
        const target = recording;
        const keys = combination(event);
        if (target === null || keys === null)
            return keys === null && target !== null;
        stopRecording();
        if (keys === "cancel")
            return true;
        if (keys === "off") {
            if (target.origin !== undefined)
                change(target, "");
            else if (target.index !== undefined)
                removeCustom(target.index);
            return true;
        }
        assign(target, keys);
        return true;
    }

    /**
     * Gives a shortcut a combination, unless another shortcut has it.
     * @param {var} target  what it goes to, as in recording
     * @param {string} keys  combination such as "SUPER + T"
     */
    function assign(target, keys) {
        const taken = takenBy(keys, target);
        if (taken !== "") {
            error = I18n.t("shortcuts.taken", {
                keys: label(bound(keys)),
                name: taken
            });
            return;
        }
        error = "";
        if (target.origin !== undefined) {
            change(target, keys);
        } else if (target.index !== undefined) {
            const list = Settings.customShortcuts.slice();
            list[target.index] = Object.assign({}, list[target.index], {
                keys: keys
            });
            Settings.set("customShortcuts", list);
        } else {
            const added = {
                keys: keys,
                name: target.name
            };
            if (target.app)
                added.app = target.app;
            else
                added.command = target.command;
            Settings.set("customShortcuts", [...Settings.customShortcuts, added]);
        }
    }

    /**
     * Changes a default's keys, or turns it off; its own keys put it back.
     * @param {var} target  { origin, description, group } of the default
     * @param {string} keys  its new combination, or "" for off
     */
    function change(target, keys) {
        const next = Object.assign({}, Settings.shortcutChanges);
        if (keys === target.origin)
            delete next[target.origin];
        else
            next[target.origin] = {
                keys: keys,
                description: target.description,
                group: target.group
            };
        Settings.set("shortcutChanges", Object.keys(next).length > 0 ? next : undefined);
    }

    /**
     * Puts a default back on its own keys, unless another shortcut took them meanwhile.
     * @param {string} origin  the default's keys
     */
    function reset(origin) {
        assign({
            origin: origin
        }, origin);
    }

    /**
     * Removes one of the user's own shortcuts.
     * @param {int} index  its place in the settings
     */
    function removeCustom(index) {
        const list = Settings.customShortcuts.filter((_, i) => i !== index);
        Settings.set("customShortcuts", list.length > 0 ? list : undefined);
    }

    /** Writes shortcuts.lua when it differs from the settings, and reloads Hyprland for a first one. */
    function write() {
        if (!configFile.loadedOnce)
            return;
        const current = configFile.text();
        if (current === fileText || current === "" && Object.keys(Settings.shortcutChanges).length === 0 && Settings.customShortcuts.length === 0)
            return;
        configFile.setText(fileText);
        if (!configFile.read) {
            configFile.read = true;
            Quickshell.execDetached(["hyprctl", "reload"]);
        }
    }

    onFileTextChanged: write()

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded")
                root.refresh();
            else
            // Escape in the submap, or anything else that leaves it, ends the recording.
            if (event.name === "submap" && event.data !== "record")
                root.recording = null;
        }
    }

    // In a nested session it is the nested Hyprland's, in its own config folder.
    FileView {
        id: configFile

        property bool loadedOnce: false
        // Whether Hyprland has read the file, so it reloads a change by itself: one there when the shell started.
        property bool read: false

        path: `${Settings.configDir}/hypr/shortcuts.lua`
        blockWrites: true
        printErrors: false
        onLoaded: {
            loadedOnce = true;
            read = true;
            root.write();
        }
        onLoadFailed: {
            loadedOnce = true;
            root.write();
        }
    }

    Process {
        id: reader
        command: ["hyprctl", "-j", "binds"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const binds = JSON.parse(text);
                    const groups = root.grouped(binds);
                    root.binds = binds;
                    root.settingsGroups = groups.filter(g => g.name !== root.customGroup);
                    root.groups = groups.length > 0 ? [...groups.map(g => ({
                                    title: g.title,
                                    rows: g.rows.map(r => ({
                                                description: r.description,
                                                keys: r.combos.filter(c => !c.off).map(c => c.label).join("  /  ")
                                            })).filter(r => r.keys !== "")
                                })).filter(g => g.rows.length > 0),
                        {
                            title: I18n.t("shortcuts.gestures"),
                            rows: root.gestures
                        }
                    ] : [];
                } catch (e) {
                    console.warn(log, "unreadable hyprctl response");
                }
            }
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.shortcuts"
    }
}
