import QtQuick
import qs.base
import qs.config
import qs.components
import qs.services
import qs.modules.displays

// Category list under the action center's settings button. Hovering a category opens its settings beside the list.
// A search above it finds a setting by its words, in the translations of each category's own keys, so a new
// setting is found with no list kept by hand; a result opens its category.
Item {
    id: root

    // In groups, with a line between them: the user; devices; look and behaviour; region; accounts and system.
    readonly property var categories: [
        {
            id: "user",
            label: I18n.t("settings.user"),
            icon: Icons.account,
            group: 0
        },
        {
            id: "displays",
            label: I18n.t("settings.displays"),
            icon: Icons.monitor,
            group: 1
        },
        {
            id: "pointer",
            label: I18n.t("settings.pointer"),
            icon: Icons.mouse,
            group: 1
        },
        {
            id: "keyboard",
            label: I18n.t("settings.keyboard"),
            icon: Icons.keyboardLayout,
            group: 1
        },
        {
            id: "sound",
            label: I18n.t("settings.sound"),
            icon: Icons.volume(1, false),
            group: 1
        },
        {
            id: "printers",
            label: I18n.t("settings.printers"),
            icon: Icons.printer,
            group: 1
        },
        {
            id: "appearance",
            label: I18n.t("settings.appearance"),
            icon: Icons.palette,
            group: 2
        },
        {
            id: "idle",
            label: I18n.t("settings.idle"),
            icon: Icons.idle,
            group: 2
        },
        {
            id: "accessibility",
            label: I18n.t("settings.accessibility"),
            icon: Icons.accessibility,
            group: 2
        },
        {
            id: "notifications",
            label: I18n.t("settings.notifications"),
            icon: Icons.bell,
            group: 2
        },
        {
            id: "automations",
            label: I18n.t("settings.automations"),
            icon: Icons.automation,
            group: 2
        },
        {
            id: "defaultApps",
            label: I18n.t("settings.defaultApps"),
            icon: Icons.apps,
            group: 2
        },
        {
            id: "autostart",
            label: I18n.t("settings.autostart"),
            icon: Icons.startup,
            group: 2
        },
        {
            id: "appPermissions",
            label: I18n.t("settings.appPermissions"),
            icon: Icons.permissions,
            group: 2
        },
        {
            id: "appWorkspaces",
            label: I18n.t("settings.appWorkspaces"),
            icon: Icons.workspaces,
            group: 2
        },
        {
            id: "shortcuts",
            label: I18n.t("settings.shortcuts"),
            icon: Icons.keyboard,
            group: 2
        },
        {
            id: "dateTime",
            label: I18n.t("settings.dateTime"),
            icon: Icons.clock,
            group: 3
        },
        {
            id: "language",
            label: I18n.t("settings.language"),
            icon: Icons.language,
            group: 3
        },
        {
            id: "weather",
            label: I18n.t("settings.weather"),
            icon: Icons.place,
            group: 3
        },
        {
            id: "extras",
            label: I18n.t("settings.extras"),
            icon: Icons.packages,
            group: 4
        },
        {
            id: "accounts",
            label: I18n.t("settings.accounts"),
            icon: Icons.cloud,
            group: 4
        },
        {
            id: "updates",
            label: I18n.t("settings.updates"),
            icon: Icons.update,
            group: 4
        },
        {
            id: "restore",
            label: I18n.t("settings.restore"),
            icon: Icons.restore,
            group: 4
        },
        {
            id: "about",
            label: I18n.t("settings.about"),
            icon: Icons.info,
            group: 4
        }
    ]
    // The translation keys each category's settings are named under, beyond settings.<id> itself.
    readonly property var searchKeys: ({
            user: ["user."],
            displays: ["displays."],
            pointer: ["pointer.", "touchpad."],
            keyboard: ["keyboard."],
            sound: ["sound."],
            printers: ["printers."],
            appearance: ["appearance."],
            idle: ["idle.", "lid."],
            accessibility: ["accessibility."],
            notifications: ["notificationSettings.", "notifications.dnd"],
            automations: ["automations."],
            defaultApps: ["defaultApps."],
            autostart: ["autostart."],
            appPermissions: ["appPermissions."],
            appWorkspaces: ["appWorkspaces."],
            shortcuts: ["shortcuts.", "shortcut."],
            dateTime: ["dateTime."],
            language: ["language."],
            weather: ["weather.search", "weather.clearPlace", "weather.refresh"],
            extras: ["extras."],
            accounts: ["accounts."],
            updates: ["updates.settings."],
            restore: ["restore."],
            about: ["about."]
        })
    property string query: ""
    // The result whose category is open, and where its row is, so the settings open beside it; -1 for none.
    property int openResult: -1
    property real openResultY: 0
    onQueryChanged: openResult = -1
    // [{ id, text, label, icon }]: what the query finds, the categories themselves first, up to twelve.
    readonly property var results: {
        const q = Strings.normalized(query.trim());
        if (q === "")
            return [];
        void I18n.strings;
        const keys = Object.keys(I18n.strings);
        const found = [];
        const seen = new Set();
        const add = (category, text) => {
            const id = `${category.id}|${text}`;
            if (!seen.has(id) && Strings.normalized(text).includes(q)) {
                seen.add(id);
                found.push({
                    id: category.id,
                    text: text,
                    label: category.label,
                    icon: category.icon
                });
            }
        };
        for (const category of categories)
            add(category, category.label);
        for (const category of categories)
            for (const key of keys.filter(k => (searchKeys[category.id] ?? []).some(prefix => k.startsWith(prefix)))) {
                const text = I18n.t(key);
                // Names of settings and choices, not notes, states, errors or texts with values in them.
                if (typeof text === "string" && text.length <= 60 && !text.includes("{") && !/\.(error|failed|none|op)(\.|$)|Note$|Warning$/.test(key))
                    // Section titles are written in capitals, some choices in lower case; a result reads as a sentence.
                    add(category, text.charAt(0).toUpperCase() + (text === text.toUpperCase() ? text.slice(1).toLowerCase() : text.slice(1)));
            }
        return found.slice(0, 12);
    }
    readonly property int currentIndex: categories.findIndex(c => c.id === Panels.settingsCategory)
    readonly property var current: categories[currentIndex] ?? null
    readonly property int rowHeight: Theme.px(34)
    readonly property int rowSpacing: Theme.px(2)
    // The line between groups, with its margins.
    readonly property int groupGap: Theme.px(9)
    // Where the current row starts in the list, past the rows and group lines above it.
    readonly property real currentOffset: currentIndex < 0 ? 0 : currentIndex * (rowHeight + rowSpacing) + categories.slice(1, currentIndex + 1).filter((c, i) => c.group !== categories[i].group).length * (groupGap + rowSpacing)

    // The action center panel, to tell a click on it from a click outside.
    property Item actionCenter: null

    // Bottom-right corner of the settings button, and the top of the button.
    property point anchor: Qt.point(0, 0)
    property real anchorTop: 0

    // Choices for one setting, shown beside the category's settings: { owner, y, options, current, select,
    // note }.
    property var submenu: null

    /**
     * Opens the choices for a setting beside its row.
     * @param {Item} owner  row of the setting
     * @param {array} options  [{ value, label }]
     * @param {var} current  current value
     * @param {function} select  called with the chosen value
     * @param {string} note  what the setting does, above the choices; none when empty
     * @param {bool} hoverable  whether hovering another row closes them, as for a choice row
     */
    function openSubmenu(owner, options, current, select, note, hoverable) {
        submenu = {
            owner: owner,
            y: owner.mapToItem(root, 0, 0).y,
            options: options,
            current: current,
            select: select,
            note: note ?? "",
            hoverable: hoverable ?? false
        };
    }

    // The pointer is over the settings, but not over the choice row whose choices are open. Choices a button
    // opened stay until a click: the way from a button at a row's end to them crosses its own row.
    readonly property bool awayFromSubmenu: {
        if (!submenu?.hoverable || !flyoutHover.hovered)
            return false;
        const owner = submenu.owner;
        return !owner.contains(owner.mapFromItem(flyout, flyoutHover.point.position));
    }
    onAwayFromSubmenuChanged: awayFromSubmenu ? submenuDelay.restart() : submenuDelay.stop()

    // A row with no choices closes the open ones only after a moment: the way from a row to its choices may
    // cross the rows next to it. Another choice row opens its own at once.
    Timer {
        id: submenuDelay
        interval: 300
        onTriggered: root.submenu = null
    }

    /** Places the menu under the settings button. */
    function place() {
        const button = Panels.settingsButton;
        if (button) {
            anchor = button.mapToItem(root, button.width, button.height);
            anchorTop = anchor.y - button.height;
        }
    }

    // Hidden until placed, so it never flashes in a corner.
    visible: Panels.settingsMenuOpen && anchor.x > 0
    // Opened, it takes typing in the search at once.
    onVisibleChanged: {
        submenu = null;
        searchField.clear();
        if (visible)
            Qt.callLater(searchField.focusInput);
    }

    // When the menu opens together with the panel, the button settles only after layout and the slide-in.
    Timer {
        id: placeDelay
        interval: Theme.animPanel + 20
        onTriggered: root.place()
    }

    Connections {
        target: Panels
        function onSettingsMenuOpenChanged() {
            if (!Panels.settingsMenuOpen)
                return;
            root.place();
            placeDelay.restart();
        }
        // The button goes with the main page, as when the action center closes; there is nothing to place then.
        function onSettingsButtonChanged() {
            if (Panels.settingsButton)
                placeDelay.restart();
        }
        function onSettingsCategoryChanged() {
            root.submenu = null;
        }
    }

    // A click outside the settings windows closes only them when it lands on the action center, and the
    // whole action center anywhere else, as a click outside the action center always does.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        onClicked: mouse => {
            const panel = root.actionCenter;
            const inside = panel && panel.contains(panel.mapFromItem(this, mouse.x, mouse.y));
            if (inside)
                Panels.settingsMenuOpen = false;
            else
                Panels.close("actioncenter");
        }
    }

    Rectangle {
        id: menu

        x: root.anchor.x - width
        // Under the button when it fits, otherwise above it, and always within the screen.
        y: {
            const below = root.anchor.y + Theme.px(4);
            const above = root.anchorTop - Theme.px(4) - height;
            const preferred = below + height <= root.height - Theme.panelMargin ? below : above;
            return Math.max(Theme.panelMargin, Math.min(preferred, root.height - height - Theme.panelMargin));
        }
        width: Theme.px(220)
        // Within the screen; a longer list, as with large text, scrolls.
        height: Math.min(searchField.height + Theme.px(6) + (root.query ? resultList.implicitHeight : list.implicitHeight) + Theme.px(12), root.height - Theme.panelMargin * 2)
        radius: Theme.panelRadius
        color: Theme.background
        border.width: 1
        border.color: Theme.surface

        // Absorbs clicks so they do not reach the panel or the closing area.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        }

        TextField {
            id: searchField

            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: Theme.px(6)
            }
            placeholder: I18n.t("settings.search")
            onTextChanged: root.query = text
            onAccepted: {
                if (root.results.length > 0) {
                    root.openResult = 0;
                    root.openResultY = 0;
                    Panels.settingsCategory = root.results[0].id;
                }
            }
            onCancelled: clear()
        }

        ScrollArea {
            id: listScroll

            anchors {
                left: parent.left
                right: parent.right
                top: searchField.bottom
                bottom: parent.bottom
                margins: Theme.px(6)
            }
            contentHeight: root.query ? resultList.implicitHeight : list.implicitHeight

            // What the search finds: the setting, its category under it; a click opens the category.
            Column {
                id: resultList

                width: listScroll.usableWidth
                visible: root.query !== ""
                spacing: root.rowSpacing

                Repeater {
                    model: root.results

                    ItemRow {
                        required property var modelData
                        required property int index
                        readonly property bool open: root.openResult === index && Panels.settingsCategory === modelData.id

                        width: resultList.width
                        icon: modelData.icon
                        iconColor: open ? Theme.accent : Theme.muted
                        title: modelData.text
                        subtitle: modelData.text === modelData.label ? "" : modelData.label
                        highlighted: open
                        onClicked: {
                            root.openResult = index;
                            root.openResultY = y;
                            Panels.settingsCategory = modelData.id;
                        }
                    }
                }

                EmptyState {
                    visible: root.results.length === 0
                    width: resultList.width
                    text: I18n.t("settings.noResults")
                }
            }

            Column {
                id: list

                width: listScroll.usableWidth
                visible: root.query === ""
                spacing: root.rowSpacing

                Repeater {
                    model: root.categories

                    Column {
                        id: entry

                        required property var modelData
                        required property int index

                        width: list.width
                        spacing: root.rowSpacing

                        // A line before the first category of a group.
                        Item {
                            width: entry.width
                            height: root.groupGap
                            visible: entry.index > 0 && root.categories[entry.index - 1].group !== entry.modelData.group

                            Rectangle {
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    leftMargin: Theme.px(8)
                                    rightMargin: Theme.px(8)
                                    verticalCenter: parent.verticalCenter
                                }
                                height: 1
                                color: Theme.surface
                            }
                        }

                        // Hovering a category opens it, as a click does.
                        ItemRow {
                            id: row

                            readonly property var modelData: entry.modelData
                            readonly property bool current: Panels.settingsCategory === modelData.id

                            width: list.width
                            height: root.rowHeight
                            icon: modelData.icon
                            iconColor: current ? Theme.accent : Theme.muted
                            title: modelData.label
                            highlighted: current
                            onHoveredChanged: {
                                if (hovered)
                                    Panels.settingsCategory = modelData.id;
                            }
                            onClicked: Panels.settingsCategory = modelData.id

                            trailing: Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                rightPadding: Theme.px(4)
                                text: Icons.chevronRight
                                color: Theme.muted
                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: flyout

        visible: root.current !== null
        // Beside the list, but never past the left edge of the screen.
        x: Math.max(Theme.panelMargin, menu.x - width - Theme.px(6))
        // Level with the category's row, but always on screen.
        // Beside the category, or the result, that opened it.
        y: Math.max(Theme.panelMargin, Math.min(menu.y + listScroll.y + (root.query ? root.openResultY : root.currentOffset) - listScroll.contentY - Theme.px(6), root.height - height - Theme.panelMargin))
        // The display layout needs the width of the panel.
        width: ["displays", "shortcuts", "automations", "accounts", "printers", "about"].includes(Panels.settingsCategory) ? Theme.panelWidth : Theme.px(320)
        height: Math.min(content.implicitHeight + Theme.panelPadding * 2, root.height - Theme.panelMargin * 2)
        radius: Theme.panelRadius
        color: Theme.background
        border.width: 1
        border.color: Theme.surface
        clip: true

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        }

        HoverHandler {
            id: flyoutHover
        }

        // Scrolls when the settings are taller than the screen.
        ScrollArea {
            id: settingsScroll

            anchors {
                fill: parent
                margins: Theme.panelPadding
            }
            contentHeight: content.implicitHeight
            // The choices stand level with their row, which a scroll moves away.
            onContentYChanged: root.submenu = null

            Column {
                id: content

                width: settingsScroll.usableWidth
                spacing: Theme.px(10)

                Title {
                    text: root.current?.label ?? ""
                }

                Loader {
                    width: parent.width
                    onLoaded: {
                        if ("menu" in item)
                            item.menu = root;
                    }
                    sourceComponent: {
                        switch (Panels.settingsCategory) {
                        case "user":
                            return userSettings;
                        case "idle":
                            return idleSettings;
                        case "language":
                            return languageSettings;
                        case "dateTime":
                            return dateTimeSettings;
                        case "weather":
                            return weatherSettings;
                        case "displays":
                            return displaySettings;
                        case "shortcuts":
                            return shortcutsSettings;
                        case "defaultApps":
                            return defaultAppsSettings;
                        case "autostart":
                            return autostartSettings;
                        case "appPermissions":
                            return appPermissionsSettings;
                        case "appWorkspaces":
                            return appWorkspacesSettings;
                        case "automations":
                            return automationsSettings;
                        case "notifications":
                            return notificationsSettings;
                        case "accessibility":
                            return accessibilitySettings;
                        case "appearance":
                            return appearanceSettings;
                        case "pointer":
                            return pointerSettings;
                        case "keyboard":
                            return keyboardSettings;
                        case "extras":
                            return extrasSettings;
                        case "updates":
                            return updatesSettings;
                        case "restore":
                            return restoreSettings;
                        case "accounts":
                            return accountsSettings;
                        case "printers":
                            return printersSettings;
                        case "sound":
                            return soundSettings;
                        case "about":
                            return aboutSettings;
                        default:
                            return null;
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: options

        visible: root.submenu !== null
        x: flyout.x - width - Theme.px(6)
        y: Math.max(Theme.panelMargin, Math.min((root.submenu?.y ?? 0) - Theme.px(6), root.height - height - Theme.panelMargin))
        // As wide as the longest choice, so names such as application names fit, within the screen; wider
        // with a note, so it reads in a few lines.
        width: Math.min(Math.max(root.submenu?.note ? Theme.px(240) : Theme.px(160), ...(root.submenu?.options ?? []).map(o => optionMetrics.advanceWidth(o.label))) + Theme.px(12) + Theme.px(10) + Theme.px(8) + Theme.px(30), flyout.x - Theme.panelMargin - Theme.px(6))
        height: optionList.implicitHeight + Theme.px(12)

        // Measures a selected label, which is the widest form because it is drawn medium.
        FontMetrics {
            id: optionMetrics
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            font.weight: Font.Medium
        }
        radius: Theme.panelRadius
        color: Theme.background
        border.width: 1
        border.color: Theme.surface

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        }

        Column {
            id: optionList

            anchors {
                fill: parent
                margins: Theme.px(6)
            }
            spacing: root.rowSpacing

            Label {
                width: optionList.width
                visible: text !== ""
                leftPadding: Theme.px(6)
                rightPadding: Theme.px(6)
                topPadding: Theme.px(4)
                bottomPadding: Theme.px(6)
                text: root.submenu?.note ?? ""
                color: Theme.muted
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.WordWrap
            }

            Repeater {
                model: root.submenu?.options ?? []

                ListRow {
                    required property var modelData
                    width: optionList.width
                    text: modelData.label
                    selected: modelData.value === root.submenu?.current
                    onClicked: {
                        root.submenu.select(modelData.value);
                        root.submenu = null;
                    }
                }
            }
        }
    }

    Component {
        id: userSettings
        UserSettings {}
    }

    Component {
        id: idleSettings
        IdleSettings {}
    }

    Component {
        id: languageSettings
        LanguageSettings {}
    }

    Component {
        id: dateTimeSettings
        DateTimeSettings {}
    }

    Component {
        id: aboutSettings
        AboutSettings {}
    }

    Component {
        id: printersSettings
        PrintersSettings {}
    }

    Component {
        id: soundSettings
        SoundSettings {}
    }

    Component {
        id: accountsSettings
        AccountsSettings {}
    }

    Component {
        id: appearanceSettings
        AppearanceSettings {}
    }

    Component {
        id: pointerSettings
        PointerSettings {}
    }

    Component {
        id: keyboardSettings
        KeyboardSettings {}
    }

    Component {
        id: extrasSettings
        ExtrasSettings {}
    }

    Component {
        id: updatesSettings
        UpdatesSettings {}
    }

    Component {
        id: restoreSettings
        RestoreSettings {}
    }

    Component {
        id: automationsSettings
        AutomationsSettings {}
    }

    Component {
        id: notificationsSettings
        NotificationsSettings {}
    }

    Component {
        id: accessibilitySettings
        AccessibilitySettings {}
    }

    Component {
        id: defaultAppsSettings
        DefaultAppsSettings {}
    }

    Component {
        id: autostartSettings
        AutostartSettings {}
    }

    Component {
        id: appPermissionsSettings
        AppPermissionsSettings {}
    }

    Component {
        id: appWorkspacesSettings
        AppWorkspacesSettings {}
    }

    Component {
        id: shortcutsSettings
        ShortcutsSettings {}
    }

    Component {
        id: displaySettings
        DisplaysPage {}
    }

    Component {
        id: weatherSettings
        WeatherSettings {}
    }
}
