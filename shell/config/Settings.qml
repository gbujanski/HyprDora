pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base

// Defaults, overridden by ~/.config/hyprdora/settings.json. Saving the file applies it.
Singleton {
    id: root

    property var overrides: ({})

    readonly property string configDir: Quickshell.env("XDG_CONFIG_HOME") || `${Quickshell.env("HOME")}/.config`

    // "auto" follows the system language when a translation exists.
    readonly property string language: overrides.language ?? "auto"

    // Coordinates rather than a city name, so results do not depend on a place search.
    // Weather stays hidden until a location is set.
    readonly property var weather: overrides.weather ?? null
    readonly property bool hasWeatherLocation: typeof weather?.latitude === "number" && typeof weather?.longitude === "number"
    readonly property string weatherPlace: weather?.place ?? ""
    readonly property real weatherLatitude: weather?.latitude ?? 0
    readonly property real weatherLongitude: weather?.longitude ?? 0
    readonly property int weatherInterval: 30 * 60 * 1000
    readonly property int weatherRetry: 5 * 60 * 1000
    // Older results are hidden so the bar never passes them off as current.
    readonly property int weatherMaxAge: 3 * 60 * 60 * 1000

    // Minimum delay in ms between month changes when scrolling the calendar.
    readonly property int calendarScrollDelay: overrides.calendarScrollDelay ?? 100

    // Backlight power, as a fraction of maximum, used for 0% on the slider and keys.
    readonly property real brightnessMinimum: overrides.brightnessMinimum ?? 0.016
    // The built-in screen's brightness follows the ambient light sensor, where there is one.
    readonly property bool automaticBrightness: overrides.automaticBrightness ?? true
    // The levels the user's own changes taught it, one per point of services/LightCurve.js; null for its own.
    readonly property var brightnessCurve: overrides.brightnessCurve ?? null
    // A light within this fraction of the one the level follows, or within 1 lux, changes nothing; a light
    // beyond it changes the level only once it has lasted brightnessFollowDelay ms, so a passing shadow does not.
    readonly property real brightnessFollowBand: 0.1
    readonly property int brightnessFollowDelay: 2000
    // How long the level takes to move up and down; dimming slower, as a sudden dark screen is more noticeable.
    readonly property int brightnessRaiseTime: 1000
    readonly property int brightnessLowerTime: 3000

    // Battery warning thresholds as a charge fraction, matching UPower.conf.
    readonly property real batteryLow: 0.20
    readonly property real batteryCritical: 0.05

    readonly property int statsInterval: 2000

    // Idle steps in seconds; 0 turns a step off. On battery the steps below; on mains power the same, or with
    // idleSeparate their own, under idle.ac, where suspend is off unless set, as it always was on mains power.
    readonly property int idleDim: overrides.idle?.dim ?? 240
    readonly property int idleLock: overrides.idle?.lock ?? 300
    readonly property int idleSuspend: overrides.idle?.suspend ?? 900
    readonly property bool idleSeparate: overrides.idle?.separate ?? true
    readonly property int idleAcDim: idleSeparate ? (overrides.idle?.ac?.dim ?? idleDim) : idleDim
    readonly property int idleAcLock: idleSeparate ? (overrides.idle?.ac?.lock ?? idleLock) : idleLock
    readonly property int idleAcSuspend: idleSeparate ? (overrides.idle?.ac?.suspend ?? 0) : idleSuspend
    // The keyboard's light: off while the screen is dimmed, or on its own after idleKeyboardOff seconds (0 for
    // never).
    readonly property bool idleKeyboardWithScreen: overrides.idle?.keyboardWithScreen ?? true
    readonly property int idleKeyboardOff: overrides.idle?.keyboardOff ?? 30

    // Sound recorded with the screen; both off by default.
    readonly property bool captureSystemAudio: overrides.capture?.systemAudio ?? false
    readonly property bool captureMicrophone: overrides.capture?.microphone ?? false

    // Command that runs a program in the default terminal, chosen in the settings; the program is appended.
    readonly property var terminalCommand: overrides.terminalCommand ?? ["xdg-terminal-exec"]
    readonly property var btopCommand: [...terminalCommand, "btop"]
    // "dark" or "light", for the shell and GTK applications; the terminal stays dark.
    readonly property string theme: overrides.theme ?? "dark"
    // The wallpaper's path; left out, HyprDora's default. Wallpaper shows it and keeps it.
    readonly property string wallpaper: typeof overrides.wallpaper === "string" ? overrides.wallpaper : ""
    // The main screen: a monitor's description, or its connector name when it has none; "" picks one.
    readonly property string mainScreen: typeof overrides.mainScreen === "string" ? overrides.mainScreen : ""
    // Whether anything may have the location, through HyprDora's Geoclue agent; off until turned on.
    readonly property bool location: overrides.location === true
    // Whether the time zone follows the location, kept while the location is off; Location.automaticTimezone is
    // whether it does.
    readonly property bool automaticTimezone: overrides.automaticTimezone === true
    // Time before asking again for the zone of a place, after no answer.
    readonly property int timezoneRetry: 5 * 60 * 1000
    // Icon theme for applications, the launcher and GTK: one of iconThemes. The shell reads it at start.
    readonly property var iconThemes: ["Papirus", "Adwaita"]
    readonly property string iconTheme: iconThemes.includes(overrides.iconTheme) ? overrides.iconTheme : "Papirus"

    // Days that ordinary updates wait before the bar shows them: 0, 1 or 7. Security updates and HyprDora's own
    // show at once.
    readonly property int updateReminderDays: [0, 1, 7].includes(overrides.updates?.reminderDays) ? overrides.updates.reminderDays : 7

    // Animations, under Appearance: all off at once, or each kind on its own: the shell's, the windows' in
    // Hyprland, and the applications' (GTK's, which also tells web pages whether to reduce motion).
    readonly property bool animationsOff: overrides.animations?.off === true
    readonly property bool shellAnimations: !animationsOff && overrides.animations?.shell !== false
    readonly property bool windowAnimations: !animationsOff && overrides.animations?.windows !== false
    readonly property bool appAnimations: !animationsOff && overrides.animations?.apps !== false

    // Automations set in the settings: { dnd, coffee, mute: schedule, headphones: { enabled },
    // vpn: { enabled, offNetworks, connection } }; a schedule is { enabled, from, to, days }, with times
    // in minutes after midnight and days numbered 1 (Monday) to 7.
    readonly property var automations: overrides.automations ?? {}

    // Desktop entry ids left out of the launcher because the settings cover them: printer settings open from
    // "more settings" under printers and scanners.
    readonly property var hiddenApplications: overrides.hiddenApplications ?? ["system-config-printer"]

    // Applications quit a few seconds after their last window closes, by Wayland application id: the command
    // that quits each. GNOME Software otherwise stays in the background as a service of about 400 MB.
    // Pointer and keyboard, which Input writes for Hyprland. Touchpad scrolling that moves the content with the
    // fingers, as on a phone; a tap that clicks; pointer speed from -1 to 1 for the mouse and the touchpad.
    readonly property bool touchpadNaturalScroll: overrides.touchpadNaturalScroll ?? false
    readonly property bool touchpadTapToClick: overrides.touchpadTapToClick ?? true
    readonly property real pointerSpeed: Math.max(-1, Math.min(1, Number(overrides.pointerSpeed ?? 0) || 0))
    // Buttons swapped for the left hand; "flat" acceleration moves the pointer by the hand's distance alone,
    // rather than more for a quick move; scrolling speed for the mouse and the touchpad, 1 as libinput gives
    // it; the touchpad off while typing; a middle click pasting the selected text, as on X11.
    readonly property bool leftHanded: overrides.leftHanded === true
    readonly property string pointerAcceleration: overrides.pointerAcceleration === "flat" ? "flat" : "adaptive"
    readonly property var scrollSpeeds: [0.5, 1, 1.5, 2]
    readonly property real mouseScrollSpeed: scrollSpeeds.includes(overrides.mouseScrollSpeed) ? overrides.mouseScrollSpeed : 1
    readonly property real touchpadScrollSpeed: scrollSpeeds.includes(overrides.touchpadScrollSpeed) ? overrides.touchpadScrollSpeed : 1
    readonly property bool touchpadOffWhileTyping: overrides.touchpadOffWhileTyping !== false
    // The touchpad on or off, as its key or the settings leave it, and off while a mouse is plugged in.
    readonly property bool touchpadEnabled: overrides.touchpadEnabled !== false
    readonly property bool touchpadOffWithMouse: overrides.touchpadOffWithMouse === true
    readonly property bool middleClickPaste: overrides.middleClickPaste !== false
    // A held key repeats after keyRepeatDelay milliseconds, keyRepeatRate times a second, as Hyprland's
    // defaults are; a Compose key for characters such as € or ß ("" for none, or an XKB compose option's
    // name); and what Caps Lock does ("" as usual, or an XKB caps option's name).
    readonly property var keyRepeatDelays: [250, 400, 600, 800]
    readonly property var keyRepeatRates: [15, 25, 40, 60]
    readonly property int keyRepeatDelay: keyRepeatDelays.includes(overrides.keyRepeatDelay) ? overrides.keyRepeatDelay : 600
    readonly property int keyRepeatRate: keyRepeatRates.includes(overrides.keyRepeatRate) ? overrides.keyRepeatRate : 25
    readonly property var composeKeys: ["", "rwin", "rctrl", "menu", "caps"]
    readonly property string composeKey: composeKeys.includes(overrides.composeKey) ? overrides.composeKey : ""
    readonly property var capsLockModes: ["", "ctrl_modifier", "escape", "none"]
    readonly property string capsLock: capsLockModes.includes(overrides.capsLock) ? overrides.capsLock : ""
    // Keyboard layouts, the first the default: [{ layout, variant }] as xkb names them, such as
    // { layout: "pl", variant: "" }. Left out, the system's layouts chosen in the installer apply.
    readonly property var keyboardLayouts: overrides.keyboardLayouts ?? null
    // How each application's notifications show, by its desktop entry id or else its name: "history" without
    // a pop-up, "popup" without keeping it in the history, "off" for neither; left out, both.
    readonly property var notificationApps: {
        const chosen = {};
        for (const [app, mode] of Object.entries(overrides.notificationApps ?? {}))
            if (["history", "popup", "off"].includes(mode))
                chosen[app] = mode;
        return chosen;
    }
    // Whether notifications' pop-ups are left out of a shared screen, screenshots and recordings.
    readonly property bool privateNotifications: overrides.privateNotifications !== false
    // Whether what is copied is kept in the clipboard history, and whether it is sent to the paired phones.
    readonly property bool clipboardHistory: overrides.clipboardHistory !== false
    readonly property bool clipboardToPhone: overrides.clipboardToPhone !== false
    // Whether applications keep a list of the files opened lately, which the launcher shows.
    readonly property bool recentFiles: overrides.recentFiles !== false
    // Date and time: the clock's format, "24" or "12", and the first day of the week, "monday" or "sunday";
    // left out, as the language has them, and only kept when they differ from it.
    readonly property string timeFormat: ["24", "12"].includes(overrides.timeFormat) ? overrides.timeFormat : ""
    readonly property string weekStart: ["monday", "sunday"].includes(overrides.weekStart) ? overrides.weekStart : ""
    // Output volume up to 150%, as GNOME's over-amplification; off, it stops at 100%.
    readonly property bool overAmplification: overrides.overAmplification === true
    // System sounds, each event on or off: the volume keys, a screenshot, USB devices plugged in and out, the
    // charger, a low battery, and notifications, off unless set, as their applications often have sounds of their own.
    readonly property var soundEvents: ["volume", "screenshot", "devices", "power", "battery", "notifications"]
    readonly property var soundsOffByDefault: ["notifications"]
    readonly property var sounds: {
        const on = {};
        for (const event of soundEvents)
            on[event] = typeof overrides.sounds?.[event] === "boolean" ? overrides.sounds[event] : !soundsOffByDefault.includes(event);
        return on;
    }
    // Text size: the shell's scale, read at its start, and GTK's text scaling; and the pointer's size.
    readonly property real textScale: [1.25, 1.5].includes(overrides.textScale) ? overrides.textScale : 1
    readonly property int cursorSize: [32, 48, 64].includes(overrides.cursorSize) ? overrides.cursorSize : 24
    // The magnifier, on or off, and how much it magnifies; Accessibility writes them for Hyprland.
    readonly property bool magnifier: overrides.magnifier === true
    readonly property real magnifierFactor: [1.5, 2, 3, 4, 6].includes(overrides.magnifierFactor) ? overrides.magnifierFactor : 2
    // Workspaces applications open on, by desktop entry id: a workspace from 1 to 10 for each.
    readonly property var appWorkspaces: {
        const chosen = {};
        for (const [id, workspace] of Object.entries(overrides.appWorkspaces ?? {}))
            if (Number.isInteger(workspace) && workspace >= 1 && workspace <= 10)
                chosen[id] = workspace;
        return chosen;
    }
    // Default keyboard shortcuts changed in the settings, by their keys in hypr/binds.lua: { keys, description,
    // group }, keys "" for off; the description and group show it while it is off. Shortcuts writes them for
    // Hyprland, with the user's own: [{ keys, name, app }] for an application by its desktop entry id, or
    // [{ keys, name, command }].
    readonly property var shortcutChanges: {
        const changes = {};
        for (const [origin, change] of Object.entries(overrides.shortcutChanges ?? {}))
            if (isKeys(origin) && (change?.keys === "" || isKeys(change?.keys)))
                changes[origin] = {
                    keys: change.keys,
                    description: String(change.description ?? origin),
                    group: String(change.group ?? "")
                };
        return changes;
    }
    readonly property var customShortcuts: (Array.isArray(overrides.customShortcuts) ? overrides.customShortcuts : []).filter(s => isKeys(s?.keys) && typeof s.name === "string" && (typeof s.app === "string" && s.app !== "" || typeof s.command === "string" && s.command.trim() !== ""))
    readonly property var quitWithLastWindow: overrides.quitWithLastWindow ?? {
        "org.gnome.Software": ["gnome-software", "--quit"]
    }

    // The skin tone the emoji picker shows emoji in: 0 for the default yellow, 1 to 5 from light to dark.
    readonly property int emojiSkinTone: [1, 2, 3, 4, 5].includes(overrides.emojiSkinTone) ? overrides.emojiSkinTone : 0

    // Address the launcher appends a search to when nothing else matches.
    readonly property string webSearchUrl: overrides.webSearchUrl ?? "https://duckduckgo.com/?q="

    /**
     * Whether text is a key combination as hypr/binds.lua writes one, such as "SUPER + SHIFT + period".
     * @param {var} text  any value
     * @returns {bool}
     */
    function isKeys(text) {
        return typeof text === "string" && /^[A-Za-z0-9_:]+( \+ [A-Za-z0-9_:]+)*$/.test(text);
    }

    /**
     * Parses the settings file.
     * @param {string} text  file contents
     * @returns {object} overrides, or null when the file is invalid
     */
    function parsed(text) {
        try {
            const value = JSON.parse(text);
            if (value !== null && typeof value === "object" && !Array.isArray(value)) {
                delete value["//"];
                return value;
            }
        } catch (e) {}
        console.warn(log, "invalid settings.json, not read");
        return null;
    }

    // Whether the last change could not be saved: it holds in the shell alone, until its end.
    property bool saveFailed: false
    // Whether settings.json exists and is watched.
    property bool fileReady: false
    // Written on top of settings.json, for whoever opens it.
    readonly property var note: ["HyprDora shell settings, saved here by the settings in the action center.", "You may edit or replace this file; a change applies at once.", "A setting not listed keeps its default, so with none listed everything is at its default.", "To go back to the defaults, remove the settings below. Deleting the file does the same: the shell makes it again, with none."]

    /**
     * Saves a top-level setting to settings.json and applies it.
     * @param {string} key  top-level key
     * @param {var} value  new value, or undefined to remove the key
     */
    function set(key, value) {
        const next = Object.assign({}, overrides);
        if (value === undefined)
            delete next[key];
        else
            next[key] = value;
        overrides = next;
        write(next);
    }

    /**
     * Writes settings.json, the note on top.
     * @param {object} values  the settings
     */
    function write(values) {
        saveFailed = false;
        file.setText(JSON.stringify(Object.assign({
            "//": note
        }, values), null, 2) + "\n");
    }

    /** Makes settings.json again, with no settings, and watches the new file. */
    function recreate() {
        fileReady = false;
        write({});
        fileReady = true;
    }

    /**
     * Saves one value inside an object setting, keeping its other values.
     * @param {string} key  top-level key of the object
     * @param {string} name  value inside it
     * @param {var} value  new value
     */
    function setIn(key, name, value) {
        const next = Object.assign({}, overrides[key] ?? {});
        next[name] = value;
        set(key, next);
    }

    FileView {
        id: file
        path: `${root.configDir}/hyprdora/settings.json`
        atomicWrites: true
        // Written at once, so a file just made is there to be watched.
        blockWrites: true
        blockLoading: true
        printErrors: false
        onLoaded: {
            // Edited by hand and half written, it changes nothing, so no switch turned off comes back on.
            root.overrides = root.parsed(text()) ?? root.overrides;
            root.fileReady = true;
        }
        // Missing at start or deleted later, it is made again with no settings: watching needs a file, and a
        // deleted folder ends the watch of the old one.
        onLoadFailed: {
            console.info(log, "settings.json is missing; made it with no settings");
            root.overrides = {};
            root.recreate();
        }
        onSaveFailed: error => {
            root.saveFailed = true;
            console.warn(log, "cannot write settings.json:", error);
        }
    }

    // Edited by hand or by another tool, it is read again.
    EventSubscription {
        file: file.path
        enabled: root.fileReady
        onChanged: file.reload()
    }

    LoggingCategory {
        id: log
        name: "hyprdora.settings"
    }
}
