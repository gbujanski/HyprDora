pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.base
import qs.config
import "DisplayGeometry.js" as Geometry

// Monitors: state, draft changes, safe application and saving.
Singleton {
    id: root

    readonly property int confirmSeconds: 15
    readonly property string configPath: `${Settings.configDir}/hypr/monitors.lua`
    // Written on top of monitors.lua, for whoever opens it.
    readonly property string savedHeader: ["-- HyprDora display layout, saved here by the display settings and loaded by Hyprland.", "-- You may edit or replace this file; Hyprland applies it when its configuration is reloaded.", "-- Saving the layout in the display settings writes the file anew, replacing changes made here.", "-- With no rules below, Hyprland's defaults apply. Deleting the file does the same: the shell makes it", "-- again, with no rules.", ""].join("\n")
    // Whether monitors.lua exists and is watched.
    property bool savedReady: false
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR")

    property var monitors: []
    property var draft: []
    property string selectedName: ""
    property string errorMessage: ""

    // A change waits for confirmation; without one, the previous state returns.
    property bool pending: false
    property int secondsLeft: 0
    property var previousTargets: []
    property var pendingTargets: []
    // Whether the lid was closed when the change began, so that the laptop's screen was off for it.
    property bool pendingLidClosed: false
    // What keeping the change saves in place of it, or null.
    property var pendingSaved: null
    property var savedInstead: null
    // Rules to apply once the running change has been.
    property var queuedRules: []
    // Monitors to mirror a screen that the change is still turning on, once it is on.
    property var waitingMirrors: []
    property string watchdogToken: ""
    property int changeCounter: 0
    property bool saveAfterFetch: false
    // Connector names seen by the last refresh, to notice a monitor being plugged in.
    property var knownNames: []

    // The laptop's lid: closed, from logind at start and from Hyprland's lid switch after, through IPC. While
    // it is closed and another screen is on, the laptop's own screen is off, in the running session only;
    // it comes back when the lid opens or the other screen goes, but only if the shell turned it off, so a
    // laptop screen turned off by hand in monitors.lua stays off.
    property bool lidClosed: false
    // The monitors, as monitorSet names them, with which the user keeps the laptop's screen off. The saved layout has
    // it on, and Hyprland applies that each time its configuration is reloaded, so it is turned off again; with
    // other monitors it is on.
    property string externalOnlySet: ""
    property string turnedOff: ""

    Component.onCompleted: externalOnlySet = externalOnlyFile.text()

    readonly property var selected: draft.find(m => m.name === selectedName) ?? draft[0] ?? null
    readonly property var activeDraft: draft.filter(m => m.enabled && !m.mirrorOf)
    readonly property bool hasExternal: monitors.some(m => !isInternal(m))
    // Where notifications and the indicator show: the screen chosen in the display settings while it is on and not
    // a mirror, else the leftmost external monitor, else any.
    readonly property var mainScreen: {
        const shown = Quickshell.screens.filter(s => !monitors.find(m => m.name === s.name)?.mirrorOf);
        const chosen = monitors.find(m => monitorId(m) === Settings.mainScreen)?.name;
        const externals = shown.filter(s => !isInternal(s)).sort((a, b) => a.x - b.x || a.y - b.y);
        return shown.find(s => s.name === chosen) ?? externals[0] ?? shown[0] ?? Quickshell.screens[0] ?? null;
    }
    readonly property bool dirty: JSON.stringify(draft.map(rule)) !== JSON.stringify(monitors.map(rule))

    /**
     * Tells whether a monitor is a built-in panel.
     * @param {object} monitor  monitor entry
     * @returns {bool}
     */
    function isInternal(monitor) {
        return /^(eDP|LVDS|DSI)/.test(monitor.name);
    }

    /**
     * Returns what names a monitor across sessions: its description, which stays with the monitor whatever port it is
     * plugged into, or its connector name when it has none.
     * @param {object} monitor  monitor entry
     * @returns {string}
     */
    function monitorId(monitor) {
        return monitor.description || monitor.name;
    }

    /**
     * Returns a readable monitor name.
     * @param {object} monitor  monitor entry
     * @returns {string}
     */
    function displayName(monitor) {
        if (isInternal(monitor))
            return I18n.t("displays.laptopScreen");
        return monitorId(monitor);
    }

    /**
     * Parses Hyprland mode strings such as 1920x1080@60.00Hz.
     * @param {list} modes  mode strings
     * @returns {list}
     */
    function parseModes(modes) {
        const result = [];
        for (const text of modes) {
            const match = /^(\d+)x(\d+)@([\d.]+)Hz$/.exec(text);
            if (match)
                result.push({
                    width: Number(match[1]),
                    height: Number(match[2]),
                    refresh: Number(match[3])
                });
        }
        return result;
    }

    /**
     * Parses `hyprctl -j monitors all` output.
     * @param {string} text  JSON output
     * @returns {list}
     */
    function parseMonitors(text) {
        const raw = JSON.parse(text);
        const names = {};
        for (const m of raw)
            names[String(m.id)] = m.name;
        return raw.map(m => ({
                    name: m.name,
                    description: m.description ?? "",
                    width: m.width,
                    height: m.height,
                    // Rounded as in availableModes, whose 60.00 is 60.00100 here, so that it equals its mode's.
                    refresh: Number(m.refreshRate.toFixed(2)),
                    x: m.x,
                    y: m.y,
                    scale: m.scale,
                    transform: m.transform ?? 0,
                    vrr: m.vrr ?? false,
                    enabled: !m.disabled,
                    mirrorOf: m.mirrorOf && m.mirrorOf !== "none" ? (names[m.mirrorOf] ?? "") : "",
                    modes: parseModes(m.availableModes ?? [])
                }));
    }

    /**
     * Returns the mode part of a monitor rule.
     * @param {object} monitor  monitor entry
     * @returns {string}
     */
    function modeText(monitor) {
        if (monitor.width > 0 && monitor.height > 0)
            return `${monitor.width}x${monitor.height}@${Number(monitor.refresh).toFixed(2)}`;
        return "preferred";
    }

    /**
     * Builds a Lua monitor rule for a given identifier. hl.monitor merges with the existing
     * rule, so an enabled monitor states every field that could otherwise stay from before.
     * @param {string} id  connector name or desc: selector
     * @param {object} monitor  monitor entry
     * @param {string} position  position override, optional
     * @returns {string}
     */
    function ruleFor(id, monitor, position) {
        const output = Strings.luaString(id);
        if (!monitor.enabled)
            return `hl.monitor({ output = ${output}, disabled = true })`;
        const where = position ?? (monitor.mirrorOf ? "auto" : `${monitor.x}x${monitor.y}`);
        return `hl.monitor({ output = ${output}, disabled = false, mode = ${Strings.luaString(modeText(monitor))}, position = ${Strings.luaString(where)}, ` + `scale = ${monitor.scale}, mirror = ${Strings.luaString(monitor.mirrorOf ?? "")}, ` + `transform = ${monitor.transform}, vrr = ${monitor.vrr ? 1 : 0} })`;
    }

    /**
     * Builds a monitor rule addressed by connector name.
     * @param {object} monitor  monitor entry
     * @returns {string}
     */
    function rule(monitor) {
        return ruleFor(monitor.name, monitor);
    }

    /**
     * Builds the rule stored on disk. The description is more stable than the connector name, and the laptop screen always stays on so booting without an external monitor cannot give a black screen.
     * @param {object} monitor  monitor entry
     * @returns {string}
     */
    function savedRule(monitor) {
        const id = monitor.description ? `desc:${monitor.description}` : monitor.name;
        if (isInternal(monitor) && !monitor.enabled)
            return ruleFor(id, Object.assign({}, monitor, {
                enabled: true,
                mirrorOf: ""
            }), "auto");
        return ruleFor(id, monitor);
    }

    /**
     * Builds the argv that applies rules.
     * @param {list} rules  Lua monitor rules
     * @returns {list}
     */
    function applyCommand(rules) {
        return ["hyprctl", "eval", rules.join(" ")];
    }

    /**
     * Returns rules with enabled monitors first, so there is always an active screen.
     * @param {list} targets  monitor entries
     * @returns {list}
     */
    function orderedRules(targets) {
        const on = targets.filter(m => m.enabled);
        const off = targets.filter(m => !m.enabled);
        return [...on, ...off].map(rule);
    }

    /**
     * Checks a target layout.
     * @param {list} targets  monitor entries
     * @returns {string} empty when valid
     */
    function validationError(targets) {
        if (!targets.some(m => m.enabled && !m.mirrorOf))
            return I18n.t("displays.error.needOne");
        for (const m of targets) {
            if (m.mirrorOf && !targets.some(o => o.name === m.mirrorOf && o.enabled && !o.mirrorOf))
                return I18n.t("displays.error.mirrorSource");
        }
        return "";
    }

    /** Turns the laptop's screen off or back on for the lid or external only, as described at lidClosed and externalOnlySet. */
    function applyLid() {
        const internal = monitors.find(isInternal);
        if (!internal || pending || lidApplier.running)
            return;
        // FALLBACK is Hyprland's stand-in output when no real one is left, not a screen to work on.
        const otherOn = monitors.some(m => !isInternal(m) && m.name !== "FALLBACK" && m.enabled && !m.mirrorOf);
        const externalOnly = externalOnlySet === monitorSet();
        const wantedOff = otherOn && (lidClosed || externalOnly);
        if (externalOnly && !internal.enabled)
            turnedOff = internal.name;
        if (wantedOff && internal.enabled) {
            turnedOff = internal.name;
            lidApplier.command = applyCommand([ruleFor(internal.name, Object.assign({}, internal, {
                    enabled: false
                }))]);
            lidApplier.running = true;
        } else if (!wantedOff && turnedOff === internal.name && !internal.enabled) {
            turnedOff = "";
            // As saved in the settings, or Hyprland's choice for a screen with no saved place.
            const saved = savedTargets()?.find(m => m.name === internal.name);
            lidApplier.command = applyCommand([saved?.enabled ? rule(saved) : `hl.monitor({ output = ${Strings.luaString(internal.name)}, disabled = false, mode = "preferred", position = "auto", scale = "auto" })`]);
            lidApplier.running = true;
        }
    }

    /** Reads the current monitor state unless a read is running. */
    function refresh() {
        if (!fetcher.running)
            fetcher.running = true;
    }

    /**
     * Selects the monitor edited on the page.
     * @param {string} name  connector name
     */
    function select(name) {
        selectedName = name;
    }

    /** Discards the draft and returns to the current state. */
    function resetDraft() {
        draft = monitors.map(m => Object.assign({}, m));
        errorMessage = "";
    }

    /**
     * Merges changes into one draft monitor.
     * @param {string} name  connector name
     * @param {object} patch  fields to change
     */
    function editDraft(name, patch) {
        draft = draft.map(m => m.name === name ? Object.assign({}, m, patch) : m);
    }

    /**
     * Sets a draft monitor's mode.
     * @param {string} name  connector name
     * @param {int} width  width in pixels
     * @param {int} height  height in pixels
     * @param {real} refreshRate  refresh rate in Hz
     */
    function setMode(name, width, height, refreshRate) {
        editDraft(name, {
            width: width,
            height: height,
            refresh: refreshRate
        });
        draft = Geometry.layoutWithoutOverlap(draft);
    }

    /**
     * Sets a draft monitor's scale.
     * @param {string} name  connector name
     * @param {real} scale  new scale
     */
    function setScale(name, scale) {
        editDraft(name, {
            scale: scale
        });
        draft = Geometry.layoutWithoutOverlap(draft);
    }

    /**
     * Turns a draft monitor on or off.
     * @param {string} name  connector name
     * @param {bool} enabled  new state
     */
    function setEnabled(name, enabled) {
        const target = draft.find(m => m.name === name);
        if (!target)
            return;
        let width = target.width;
        let height = target.height;
        let refreshRate = target.refresh;
        if (enabled && !(width > 0) && target.modes.length > 0) {
            width = target.modes[0].width;
            height = target.modes[0].height;
            refreshRate = target.modes[0].refresh;
        }
        editDraft(name, {
            enabled: enabled,
            mirrorOf: "",
            width: width,
            height: height,
            refresh: refreshRate
        });
        draft = Geometry.layoutWithoutOverlap(draft);
    }

    /**
     * Reads a saved layout, by default the one in monitors.lua.
     * @param {string} text  Lua monitor rules, one a line
     * @returns {object} entries keyed by the rule's output, such as "desc:..." or a connector name
     */
    function savedLayout(text = savedFile.text()) {
        const layout = {};
        for (const line of text.split("\n")) {
            const output = /output = "([^"]+)", disabled = (true|false)/.exec(line);
            if (!output)
                continue;
            if (output[2] === "true") {
                layout[output[1]] = {
                    enabled: false
                };
                continue;
            }
            const mode = /mode = "(\d+)x(\d+)@([\d.]+)"/.exec(line);
            const position = /position = "(-?\d+)x(-?\d+)"/.exec(line);
            const scale = /scale = ([\d.]+)/.exec(line);
            const mirror = /mirror = "([^"]*)"/.exec(line);
            const transform = /transform = (\d+)/.exec(line);
            layout[output[1]] = {
                enabled: true,
                width: mode ? Number(mode[1]) : 0,
                height: mode ? Number(mode[2]) : 0,
                refresh: mode ? Number(mode[3]) : 0,
                // null for "auto", which the file uses for a laptop screen forced back on.
                x: position ? Number(position[1]) : null,
                y: position ? Number(position[2]) : null,
                scale: scale ? Number(scale[1]) : 1,
                mirrorOf: mirror ? mirror[1] : "",
                transform: transform ? Number(transform[1]) : 0
            };
        }
        return layout;
    }

    /**
     * Applies a saved layout, by default the one in monitors.lua, to the connected monitors.
     * @param {object} layout  entries from savedLayout
     * @returns {list or null when a monitor has no saved entry or no exact position}
     */
    function savedTargets(layout = savedLayout()) {
        const targets = [];
        for (const m of monitors) {
            const entry = layout[`desc:${m.description}`] ?? layout[m.name];
            if (!entry || (entry.enabled && !entry.mirrorOf && entry.x === null))
                return null;
            const target = Object.assign({}, m, entry);
            if (!(target.width > 0)) {
                target.width = m.width;
                target.height = m.height;
                target.refresh = m.refresh;
            }
            targets.push(target);
        }
        return targets.length > 0 ? targets : null;
    }

    /**
     * Tells whether a layout shows something of its own on every monitor, without overlaps.
     * @param {list} targets  monitor entries, or null
     * @returns {bool}
     */
    function isExtended(targets) {
        return targets !== null && targets.every(m => m.enabled && !m.mirrorOf) && !Geometry.hasOverlap(targets);
    }

    /**
     * Names the set of connected monitors, as each set has an arrangement of its own.
     * @returns {string}
     */
    function monitorSet() {
        return monitors.map(monitorId).sort().join("\n");
    }

    /**
     * Reads the remembered arrangements.
     * @returns {object} Lua monitor rules by monitorSet
     */
    function arrangements() {
        try {
            const saved = JSON.parse(arrangementsFile.text() || "{}");
            return saved && typeof saved === "object" && !Array.isArray(saved) ? saved : {};
        } catch (e) {
            return {};
        }
    }

    /**
     * Returns the user's arrangement of the connected monitors: the saved one, or the one from before another mode
     * was saved.
     * @returns {list or null when there is none}
     */
    function extendedLayout() {
        return [savedLayout(), savedLayout(String(arrangements()[monitorSet()] ?? ""))].map(layout => savedTargets(layout)).find(isExtended) ?? null;
    }

    /**
     * Returns the monitors that mirror a screen which another layout has off.
     * @param {list} targets  monitor entries to apply
     * @param {list} from  monitor entries in use before
     * @returns {list}
     */
    function mirrorsToWait(targets, from) {
        return targets.filter(m => m.enabled && from.some(o => o.name === m.mirrorOf && !o.enabled));
    }

    /**
     * Remembers the arrangement in monitors.lua before another mode replaces it there, for Extend to bring back.
     */
    function rememberArrangement() {
        if (monitors.length < 2 || !isExtended(savedTargets()))
            return;
        const all = arrangements();
        all[monitorSet()] = savedFile.text().split("\n").filter(line => line.startsWith("hl.monitor(")).join("\n");
        arrangementsFile.setText(JSON.stringify(all));
    }

    /**
     * Restores the saved layout after a monitor is plugged in. Rules applied at runtime, such as the
     * one moving a lone laptop screen to 0x0, would otherwise outrank the saved ones.
     */
    function restoreSavedLayout() {
        const targets = savedTargets();
        if (!targets || validationError(targets) !== "")
            return;
        if (JSON.stringify(targets.map(rule)) === JSON.stringify(monitors.map(rule)))
            return;
        applier.command = applyCommand(orderedRules(targets));
        applier.running = true;
    }

    /**
     * Moves a dropped screen to the nearest free spot along another screen's edge.
     * @param {string} name  connector name
     * @param {int} x  drop position
     * @param {int} y  drop position
     */
    function placeDraft(name, x, y) {
        const moving = draft.find(m => m.name === name);
        const others = activeDraft.filter(m => m.name !== name);
        if (!moving || others.length === 0)
            return;
        const best = Geometry.snapPosition(moving, others, x, y);
        if (best) {
            editDraft(name, {
                x: best[0],
                y: best[1]
            });
            draft = Geometry.normalized(draft);
        }
    }

    /**
     * Builds the layout for a preset.
     * @param {string} preset  extend, mirror, internal or external
     * @returns {list or null when unavailable}
     */
    function presetTargets(preset) {
        const copy = monitors.map(m => Object.assign({}, m, {
                mirrorOf: ""
            }));
        const internal = copy.find(isInternal) ?? copy[0];
        const externals = copy.filter(m => m !== internal);
        const enable = m => {
            m.enabled = true;
            if (!(m.width > 0) && m.modes.length > 0) {
                m.width = m.modes[0].width;
                m.height = m.modes[0].height;
                m.refresh = m.modes[0].refresh;
            }
        };
        switch (preset) {
        case "internal":
            enable(internal);
            internal.x = 0;
            internal.y = 0;
            for (const m of externals)
                m.enabled = false;
            return copy;
        case "external":
            {
                if (externals.length === 0)
                    return null;
                let x = 0;
                for (const m of externals) {
                    enable(m);
                    m.x = x;
                    m.y = 0;
                    x += Geometry.logicalWidth(m);
                }
                internal.enabled = false;
                return copy;
            }
        case "extend":
            {
                // An extended layout stays as arranged, and coming from another mode restores the saved one, or
                // the one from before that mode was saved.
                if (isExtended(monitors))
                    return copy;
                const saved = extendedLayout();
                if (saved)
                    return saved;
                let x = 0;
                for (const m of [internal, ...externals]) {
                    enable(m);
                    m.x = x;
                    m.y = 0;
                    x += Geometry.logicalWidth(m);
                }
                return copy;
            }
        case "mirror":
            if (externals.length === 0)
                return null;
            enable(internal);
            for (const m of externals) {
                enable(m);
                m.mirrorOf = internal.name;
            }
            return copy;
        default:
            return null;
        }
    }

    /**
     * Applies a preset, pending confirmation.
     * @param {string} preset  preset name
     */
    function applyPreset(preset) {
        const targets = presetTargets(preset);
        // Without the laptop's screen only for the session: the next one starts with the user's arrangement.
        if (targets)
            startChange(targets, preset === "external" && monitors.some(isInternal) ? extendedLayout() : null);
    }

    /** Applies the draft, pending confirmation. */
    function applyDraft() {
        startChange(draft);
    }

    /**
     * Applies a layout, arming a watchdog that restores the previous one.
     * @param {list} targets  monitor entries
     * @param {list} saved  monitor entries that keeping the change saves in its place, or null
     */
    function startChange(targets, saved = null) {
        if (pending || applier.running)
            return;
        const problem = validationError(targets);
        if (problem !== "") {
            errorMessage = problem;
            return;
        }
        const current = JSON.stringify(monitors.map(rule));
        if (JSON.stringify(targets.map(rule)) === current)
            return;
        errorMessage = "";
        previousTargets = monitors;

        // The watchdog runs outside the shell, so it reverts the change even if the shell crashes.
        changeCounter++;
        watchdogToken = `${runtimeDir}/hyprdora-display-${Quickshell.processId}-${changeCounter}`;
        Quickshell.execDetached(["sh", "-c", 'touch "$1"; sleep "$3"; if [ -e "$1" ]; then rm -f "$1"; hyprctl eval "$2"; if [ -n "$4" ]; then sleep 1; hyprctl eval "$4"; fi; fi', "hyprdora-display-watchdog", watchdogToken, orderedRules(previousTargets).join(" "), String(confirmSeconds + 3), mirrorsToWait(previousTargets, targets).map(rule).join(" ")]);

        waitingMirrors = mirrorsToWait(targets, monitors);
        saveAfterFetch = false;
        applier.command = applyCommand(orderedRules(targets));
        applier.running = true;
        secondsLeft = confirmSeconds;
        pendingTargets = targets;
        pendingLidClosed = lidClosed;
        pendingSaved = saved;
        pending = true;
        countdown.restart();
    }

    /** Applies the mirrors left for later, once the screens they show are on. */
    function applyWaitingMirrors() {
        // Workaround: hyprland-mirror-source
        if (waitingMirrors.length === 0 || queuedRules.length > 0 || applier.running || !waitingMirrors.every(m => monitors.some(o => o.name === m.mirrorOf && o.enabled)))
            return;
        applier.command = applyCommand(waitingMirrors.map(rule));
        waitingMirrors = [];
        applier.running = true;
    }

    /** Cancels the running watchdog. */
    function disarmWatchdog() {
        if (watchdogToken !== "")
            Quickshell.execDetached(["rm", "-f", watchdogToken]);
        watchdogToken = "";
    }

    /**
     * Writes the rules to monitors.lua, keeping the previous version as a backup.
     * @param {list} rules  Lua monitor rules
     */
    function save(rules) {
        const previous = savedFile.text();
        if (previous !== "")
            backupFile.setText(previous);
        rememberArrangement();
        savedFile.setText(`${root.savedHeader}${rules.join("\n")}\n`);
    }

    /**
     * Shows a failed save to the user.
     * @param {int} error  FileViewError value
     */
    function reportSaveError(error) {
        root.errorMessage = I18n.t("displays.error.saveFailed");
        console.warn(log, "save:", FileViewError.toString(error));
    }

    /** Confirms the pending change and saves it, unless it is for this session only. */
    function keepChange() {
        if (!pending)
            return;
        countdown.stop();
        pending = false;
        disarmWatchdog();
        const laptopOff = pendingTargets.some(m => isInternal(m) && !m.enabled);
        if (!laptopOff)
            setExternalOnly("");
        else if (!pendingLidClosed)
            setExternalOnly(monitorSet());
        savedInstead = pendingSaved;
        // Writing the file makes Hyprland turn the laptop's screen on for a moment.
        saveAfterFetch = !pendingSaved || !isExtended(savedTargets());
        refresh();
    }

    /**
     * Keeps the laptop's screen off with a set of monitors until the session ends, also when the shell restarts.
     * @param {string} monitorNames  from monitorSet, or "" for none
     */
    function setExternalOnly(monitorNames) {
        if (externalOnlySet === monitorNames)
            return;
        externalOnlySet = monitorNames;
        externalOnlyFile.setText(monitorNames);
    }

    /** Restores the layout from before the pending change. */
    function revertChange() {
        if (!pending)
            return;
        countdown.stop();
        pending = false;
        disarmWatchdog();
        waitingMirrors = mirrorsToWait(previousTargets, pendingTargets);
        queuedRules = orderedRules(previousTargets);
        applyQueued();
    }

    /** Applies the queued rules unless a change is being applied, after which they follow. */
    function applyQueued() {
        if (queuedRules.length === 0 || applier.running)
            return;
        applier.command = applyCommand(queuedRules);
        queuedRules = [];
        applier.running = true;
    }

    /** Turns a screen back on when the only active one was unplugged, for example in external-only mode. */
    function rescueIfNoActiveScreen() {
        if (pending || monitors.length === 0 || monitors.some(m => m.enabled && !m.mirrorOf))
            return;
        const internal = monitors.find(isInternal) ?? monitors[0];
        applier.command = applyCommand([ruleFor(internal.name, Object.assign({}, internal, {
                enabled: true,
                mirrorOf: ""
            }), "auto")]);
        applier.running = true;
    }

    /**
     * Moves a lone screen to 0x0 after a monitor is unplugged, when it can keep an old position such as
     * 3360x0. Not at sign-in: a saved position such as 240x1080 is harmless with one screen, and moving
     * it then reconfigures the screen, which flashes and slides in from the old position.
     */
    function normalizeSingleScreen() {
        if (pending || applier.running)
            return;
        const active = monitors.filter(m => m.enabled && !m.mirrorOf);
        if (active.length !== 1 || (active[0].x === 0 && active[0].y === 0))
            return;
        applier.command = applyCommand([ruleFor(active[0].name, active[0], "0x0")]);
        applier.running = true;
    }

    Timer {
        id: countdown
        interval: 1000
        repeat: true
        onTriggered: {
            root.secondsLeft--;
            if (root.secondsLeft <= 0)
                root.revertChange();
        }
    }

    Process {
        id: fetcher

        command: ["hyprctl", "-j", "monitors", "all"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                let parsed;
                try {
                    parsed = root.parseMonitors(text);
                } catch (e) {
                    console.warn(log, "unreadable hyprctl response");
                    return;
                }
                const plugged = root.knownNames.length > 0 && parsed.some(m => !root.knownNames.includes(m.name));
                const unplugged = root.knownNames.some(name => !parsed.some(m => m.name === name));
                root.knownNames = parsed.map(m => m.name);
                root.monitors = parsed;
                if (!root.pending)
                    root.resetDraft();
                if (!parsed.some(m => m.name === root.selectedName))
                    root.selectedName = parsed[0]?.name ?? "";
                root.applyWaitingMirrors();
                if (root.saveAfterFetch && root.waitingMirrors.length === 0 && !applier.running) {
                    root.saveAfterFetch = false;
                    root.save((root.savedInstead ?? parsed).map(root.savedRule));
                }
                if (plugged && !root.pending && !applier.running)
                    root.restoreSavedLayout();
                root.rescueIfNoActiveScreen();
                // Only after a monitor is unplugged: at sign-in the move made the screen flash and slide in.
                if (unplugged)
                    root.normalizeSingleScreen();
                root.applyLid();
            }
        }
    }

    Process {
        id: applier

        stdout: StdioCollector {
            id: applierOutput
        }

        onExited: exitCode => {
            const failed = exitCode !== 0 || applierOutput.text.split(/\s+/).some(word => word !== "" && word !== "ok");
            if (failed) {
                root.errorMessage = I18n.t("displays.error.rejected");
                console.warn(log, "hyprctl response:", applierOutput.text.trim());
                root.revertChange();
            }
            Qt.callLater(root.applyQueued);
            refreshDelay.restart();
        }
    }

    Process {
        id: lidApplier
        onExited: refreshDelay.restart()
    }

    // Whether the lid is closed when the shell starts; Hyprland's lid switch tells of changes after.
    Process {
        command: ["busctl", "get-property", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "LidClosed"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                root.lidClosed = text.trim() === "b true";
                root.applyLid();
            }
        }
    }

    // Hyprland needs a moment to apply the rules.
    Timer {
        id: refreshDelay
        interval: 400
        onTriggered: root.refresh()
    }

    FileView {
        id: savedFile
        path: root.configPath
        blockLoading: true
        // Written at once, so a file just made is there to be watched.
        blockWrites: true
        printErrors: false
        onLoaded: root.savedReady = true
        // Missing at start or deleted later, it is made again with no rules: watching needs a file, and a
        // deleted folder ends the watch of the old one.
        onLoadFailed: {
            console.info(log, "monitors.lua is missing; made it with no rules");
            root.savedReady = false;
            setText(root.savedHeader);
            root.savedReady = true;
        }
        onSaveFailed: error => root.reportSaveError(error)
    }

    EventSubscription {
        file: savedFile.path
        enabled: root.savedReady
        onChanged: savedFile.reload()
    }

    FileView {
        id: backupFile
        path: `${root.configPath}.bak`
        printErrors: false
        onSaveFailed: error => root.reportSaveError(error)
    }

    // In Hyprland's own runtime folder, which goes with the session.
    FileView {
        id: externalOnlyFile
        path: `${root.runtimeDir}/hypr/${Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")}/hyprdora-external-only`
        blockLoading: true
        printErrors: false
        onSaveFailed: error => console.warn(log, "external only:", FileViewError.toString(error))
    }

    FileView {
        id: arrangementsFile
        path: `${Launcher.stateDir}/displays.json`
        blockLoading: true
        printErrors: false
        onSaveFailed: error => console.warn(log, "arrangement:", FileViewError.toString(error))
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name.startsWith("monitor") || event.name === "configreloaded")
                refreshDelay.restart();
        }
    }

    IpcHandler {
        target: "displays"

        // From Hyprland's lid switch, in hypr/input.lua.
        function lid(closed: bool): void {
            root.lidClosed = closed;
            root.applyLid();
        }

        function describe(): string {
            return JSON.stringify({
                pending: root.pending,
                secondsLeft: root.secondsLeft,
                dirty: root.dirty,
                selected: root.selectedName,
                mainScreen: root.mainScreen?.name ?? "",
                error: root.errorMessage,
                rules: root.monitors.map(root.rule),
                draft: root.draft.map(root.rule),
                saved: root.monitors.map(root.savedRule)
            });
        }
        function preview(preset: string): string {
            const targets = root.presetTargets(preset);
            return targets ? JSON.stringify({
                rules: root.orderedRules(targets),
                error: root.validationError(targets)
            }) : "null";
        }
        function preset(name: string): void {
            root.applyPreset(name);
        }
        function select(name: string): void {
            root.select(name);
        }
        function setEnabled(name: string, enabled: bool): void {
            root.setEnabled(name, enabled);
        }
        function setScale(name: string, scale: real): void {
            root.setScale(name, scale);
        }
        function setMode(name: string, width: int, height: int, rate: real): void {
            root.setMode(name, width, height, rate);
        }
        function place(name: string, x: int, y: int): void {
            root.placeDraft(name, x, y);
        }
        function apply(): void {
            root.applyDraft();
        }
        function reset(): void {
            root.resetDraft();
        }
        function keep(): void {
            root.keepChange();
        }
        function revert(): void {
            root.revertChange();
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.displays"
    }
}
