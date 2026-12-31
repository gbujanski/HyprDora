pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Which panel is open, and on which screen. Every panel takes the keyboard, so at most one is open: opening
// one closes the others. Panels by name: actioncenter, calendar, notifications, media, battery, sound, wifi,
// bluetooth, wired, vpn, displays, drives, updates, launcher, overview.
Singleton {
    id: root

    // The open panel's name, or "" when none is.
    property string current: ""
    property var currentScreen: null
    // Its size when the panel opened.
    property size currentScreenSize

    // The action center's page, and its settings menu, opened under its button.
    property string actionCenterPage: "main"
    property bool settingsMenuOpen: false
    property Item settingsButton: null
    property string settingsCategory: ""
    // A page of the category shown in place of its settings, such as "appPermissions" under privacy; "" for none.
    property string settingsPage: ""

    // The launcher's mode: "apps" or "clipboard".
    property string launcherMode: "apps"

    // The calendar's right column: "day", "tasks" or "notes".
    property string calendarTab: "day"

    // What in the open panel may hold back its closing, such as a note not saved: an item with `holding`, whether
    // it would, and `holdBack(then, closes)`, which says whether it does and calls `then` once the user lets it
    // go on; its `keyringWait` says that the panel is hidden for the keyring's prompt.
    property var keeper: null
    readonly property bool away: current !== "" && (keeper?.keyringWait ?? false)
    readonly property bool holding: current !== "" && (keeper?.holding ?? false)

    onCurrentChanged: settingsMenuOpen = false
    onCurrentScreenChanged: settingsMenuOpen = false
    onActionCenterPageChanged: settingsMenuOpen = false
    onSettingsMenuOpenChanged: settingsCategory = ""
    onSettingsCategoryChanged: settingsPage = ""

    /**
     * Returns the screen with Hyprland's focused monitor.
     * @returns {ShellScreen or null}
     */
    function focusedScreen() {
        const name = Hyprland.focusedMonitor?.name;
        return Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0] ?? null;
    }

    /**
     * Tells whether a panel is open.
     * @param {string} name  panel name
     * @returns {bool}
     */
    function isOpen(name) {
        return current === name;
    }

    /**
     * Does what closes the open panel or takes its place, at once or after what holds it back was asked about; not
     * at all if the user stays. What cannot wait for an answer sets `current` by itself.
     * @param {function} then  what to do
     * @param {bool} closes  whether it only closes the panel, with nothing to take its place
     */
    function leave(then, closes) {
        if (current === "" || !keeper?.holdBack(then, closes ?? false))
            then();
    }

    /**
     * Opens a panel, closing any other.
     * @param {string} name  panel name
     * @param {ShellScreen} screen  target, or null for the focused screen
     */
    function open(name, screen) {
        const target = screen ?? focusedScreen();
        if (!target || (current === name && currentScreen === target))
            return;
        leave(() => {
            // The screen may have been unplugged before the answer.
            const place = Quickshell.screens.includes(target) ? target : focusedScreen();
            if (!place)
                return;
            currentScreen = place;
            currentScreenSize = Qt.size(place.width, place.height);
            current = name;
        });
    }

    /**
     * Closes a panel, or whichever is open.
     * @param {string} name  panel name, or nothing for any
     */
    function close(name) {
        if (!name || current === name)
            leave(() => current = "", true);
    }

    /**
     * Closes a panel if it is open on this screen, otherwise opens it there. Without a screen, from a
     * shortcut, it closes the panel wherever it is open, rather than moving it to the screen with the pointer.
     * @param {string} name  panel name
     * @param {ShellScreen} screen  target, or null for the focused screen
     */
    function toggle(name, screen) {
        const target = screen ?? focusedScreen();
        if (current === name && (!screen || currentScreen === target))
            close();
        else
            open(name, target);
    }

    /**
     * Opens the action center on a page.
     * @param {ShellScreen} screen  target, or null for the focused screen
     * @param {string} page  page name, main by default
     */
    function openActionCenter(screen, page) {
        const target = screen ?? focusedScreen();
        leave(() => {
            actionCenterPage = page || "main";
            open("actioncenter", target);
        });
    }

    /**
     * Opens the calendar on a tab, or closes it when it already shows that tab on this screen, or anywhere
     * without a screen.
     * @param {ShellScreen} screen  screen, or null for the focused one
     * @param {string} tab  "day", "tasks" or "notes"
     */
    function toggleCalendar(screen, tab) {
        const target = screen ?? focusedScreen();
        if (current === "calendar" && (!screen || currentScreen === target) && calendarTab === tab) {
            close("calendar");
            return;
        }
        leave(() => {
            calendarTab = tab;
            open("calendar", target);
        });
    }

    /**
     * Shows another tab of the open calendar.
     * @param {string} tab  "day", "tasks" or "notes"
     */
    function showCalendarTab(tab) {
        if (calendarTab !== tab)
            leave(() => calendarTab = tab);
    }

    /**
     * Closes the action center if it shows this page on this screen, or anywhere without a screen, otherwise
     * shows the page there.
     * @param {ShellScreen} screen  target, or null for the focused screen
     * @param {string} page  page name, main by default
     */
    function toggleActionCenter(screen, page) {
        const target = screen ?? focusedScreen();
        if (current === "actioncenter" && (!screen || currentScreen === target) && (page || "main") === actionCenterPage)
            close();
        else
            openActionCenter(target, page);
    }

    /**
     * Opens the action center with a settings category shown.
     * @param {string} category  category id, as in the settings menu
     */
    function openSettings(category) {
        leave(() => {
            openActionCenter(null, "main");
            settingsMenuOpen = true;
            showSettings(category, "");
        });
    }

    /**
     * Shows a settings category in the open settings menu.
     * @param {string} category  category id, as in the settings menu
     * @param {string} page  a page of it, or "" for its settings
     */
    function showSettings(category, page) {
        settingsCategory = category;
        settingsPage = page;
    }

    /**
     * Closes the launcher if it shows this mode, otherwise opens it in this mode.
     * @param {string} mode  "apps" or "clipboard"
     */
    function toggleLauncher(mode) {
        const next = mode || "apps";
        if (current === "launcher" && launcherMode === next) {
            close();
            return;
        }
        leave(() => {
            launcherMode = next;
            open("launcher", null);
        });
    }

    // The screen holding the open panel may have just been unplugged.
    Connections {
        target: Quickshell
        function onScreensChanged() {
            if (root.current !== "" && !Quickshell.screens.includes(root.currentScreen)) {
                root.current = "";
                root.currentScreen = null;
            }
        }
    }

    // A new scale or resolution resizes the screen, and a panel laid out for the old size would be left
    // misplaced; the display change's own prompt is a window of its own, so closing the panel keeps it.
    Connections {
        target: root.current !== "" ? root.currentScreen : null
        function onGeometryChanged() {
            const screen = root.currentScreen;
            if (screen.width === root.currentScreenSize.width && screen.height === root.currentScreenSize.height)
                return;
            root.currentScreenSize = Qt.size(screen.width, screen.height);
            root.current = "";
        }
    }

    IpcHandler {
        target: "panel"

        // Opens or closes a panel by name on the focused screen.
        function toggle(name: string): void {
            root.toggle(name, null);
        }
        function open(name: string): void {
            root.open(name, null);
        }
        function close(): void {
            root.close();
        }
        // The open panel's name, or nothing.
        function current(): string {
            return root.current;
        }
        // The action center on a page: main, wifi, bluetooth, vpn or power; again closes it.
        function page(name: string): void {
            root.toggleActionCenter(null, name);
        }
        function actionCenterPage(): string {
            return root.current === "actioncenter" ? root.actionCenterPage : "";
        }
        // The action center with a settings category shown.
        function settings(category: string): void {
            root.openSettings(category);
        }
        // The calendar on a tab: day, tasks or notes; again on the same tab closes it.
        function calendar(tab: string): void {
            root.toggleCalendar(null, tab);
        }
        // The launcher in a mode: apps or clipboard; again closes it.
        function launcher(mode: string): void {
            root.toggleLauncher(mode);
        }
    }

    // A press only starts the countdown, so brushing the power button does nothing.
    Timer {
        id: powerHold
        interval: 2000
        onTriggered: Session.runById("poweroff")
    }

    IpcHandler {
        target: "powerbutton"

        function press(): void {
            powerHold.restart();
        }
        function release(): void {
            powerHold.stop();
        }
    }
}
