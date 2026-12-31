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

    // All there is to know of a category, with its settings inside, loaded only once it is opened.
    component Category: QtObject {
        // What IPC and Panels.settingsCategory call it.
        required property string name
        required property string label
        required property string icon
        required property int group
        // What the translation keys of its settings start with, for the search.
        required property list<string> searchKeys
        // The same for its pages, by what Panels.settingsPage calls each.
        property var pageKeys: ({})
        property int panelWidth: Theme.px(320)
        default required property Component page
    }

    // In groups, with a line between them: the user; devices; look and behaviour; region; accounts and system.
    readonly property list<Category> categories: [
        Category {
            name: "user"
            label: I18n.t("settings.user")
            icon: Icons.account
            group: 0
            searchKeys: ["user.", "bootUnlock."]

            UserSettings {}
        },
        Category {
            name: "displays"
            label: I18n.t("settings.displays")
            icon: Icons.monitor
            group: 1
            searchKeys: ["displays."]
            panelWidth: Theme.panelWidth

            DisplaysPage {}
        },
        Category {
            name: "pointer"
            label: I18n.t("settings.pointer")
            icon: Icons.mouse
            group: 1
            searchKeys: ["pointer.", "touchpad."]

            PointerSettings {}
        },
        Category {
            name: "keyboard"
            label: I18n.t("settings.keyboard")
            icon: Icons.keyboardLayout
            group: 1
            searchKeys: ["keyboard."]

            KeyboardSettings {}
        },
        Category {
            name: "sound"
            label: I18n.t("settings.sound")
            icon: Icons.volume(1, false)
            group: 1
            searchKeys: ["sound."]

            SoundSettings {}
        },
        Category {
            name: "printers"
            label: I18n.t("settings.printers")
            icon: Icons.printer
            group: 1
            searchKeys: ["printers."]
            panelWidth: Theme.panelWidth

            PrintersSettings {}
        },
        Category {
            name: "appearance"
            label: I18n.t("settings.appearance")
            icon: Icons.palette
            group: 2
            searchKeys: ["appearance."]

            AppearanceSettings {}
        },
        Category {
            name: "idle"
            label: I18n.t("settings.idle")
            icon: Icons.idle
            group: 2
            searchKeys: ["idle.", "lid."]

            IdleSettings {}
        },
        Category {
            name: "accessibility"
            label: I18n.t("settings.accessibility")
            icon: Icons.accessibility
            group: 2
            searchKeys: ["accessibility."]

            AccessibilitySettings {}
        },
        Category {
            name: "notifications"
            label: I18n.t("settings.notifications")
            icon: Icons.bell
            group: 2
            searchKeys: ["notificationSettings.", "notifications.dnd"]

            NotificationsSettings {}
        },
        Category {
            name: "automations"
            label: I18n.t("settings.automations")
            icon: Icons.automation
            group: 2
            searchKeys: ["automations."]
            panelWidth: Theme.panelWidth

            AutomationsSettings {}
        },
        Category {
            name: "defaultApps"
            label: I18n.t("settings.defaultApps")
            icon: Icons.apps
            group: 2
            searchKeys: ["defaultApps."]

            DefaultAppsSettings {}
        },
        Category {
            name: "autostart"
            label: I18n.t("settings.autostart")
            icon: Icons.startup
            group: 2
            searchKeys: ["autostart."]

            AutostartSettings {}
        },
        Category {
            name: "privacy"
            label: I18n.t("settings.privacy")
            icon: Icons.privacy
            group: 2
            searchKeys: ["privacySettings."]
            pageKeys: ({
                    appPermissions: ["settings.appPermissions", "appPermissions."]
                })

            PrivacySettings {}
        },
        Category {
            name: "appWorkspaces"
            label: I18n.t("settings.appWorkspaces")
            icon: Icons.workspaces
            group: 2
            searchKeys: ["appWorkspaces."]

            AppWorkspacesSettings {}
        },
        Category {
            name: "shortcuts"
            label: I18n.t("settings.shortcuts")
            icon: Icons.keyboard
            group: 2
            searchKeys: ["shortcuts.", "shortcut."]
            panelWidth: Theme.panelWidth

            ShortcutsSettings {}
        },
        Category {
            name: "dateTime"
            label: I18n.t("settings.dateTime")
            icon: Icons.clock
            group: 3
            searchKeys: ["dateTime."]

            DateTimeSettings {}
        },
        Category {
            name: "language"
            label: I18n.t("settings.language")
            icon: Icons.language
            group: 3
            searchKeys: ["language."]

            LanguageSettings {}
        },
        Category {
            name: "weather"
            label: I18n.t("settings.weather")
            icon: Icons.place
            group: 3
            searchKeys: ["weather.search", "weather.clearPlace", "weather.refresh"]

            WeatherSettings {}
        },
        Category {
            name: "extras"
            label: I18n.t("settings.extras")
            icon: Icons.packages
            group: 4
            searchKeys: ["extras."]

            ExtrasSettings {}
        },
        Category {
            name: "accounts"
            label: I18n.t("settings.accounts")
            icon: Icons.cloud
            group: 4
            searchKeys: ["accounts."]
            panelWidth: Theme.panelWidth

            AccountsSettings {}
        },
        Category {
            name: "updates"
            label: I18n.t("settings.updates")
            icon: Icons.update
            group: 4
            searchKeys: ["updates.settings."]

            UpdatesSettings {}
        },
        Category {
            name: "restore"
            label: I18n.t("settings.restore")
            icon: Icons.restore
            group: 4
            searchKeys: ["restore."]

            RestoreSettings {}
        },
        Category {
            name: "about"
            label: I18n.t("settings.about")
            icon: Icons.info
            group: 4
            searchKeys: ["about."]
            panelWidth: Theme.panelWidth

            AboutSettings {}
        }
    ]
    property string query: ""
    // The result whose category is open, and where its row is, so the settings open beside it; -1 for none.
    property int openResult: -1
    property real openResultY: 0
    onQueryChanged: openResult = -1
    // [{ category, page, text }]: what the query finds, the categories themselves first, up to twelve.
    readonly property var results: {
        const q = Strings.normalized(query.trim());
        if (q === "")
            return [];
        void I18n.strings;
        const keys = Object.keys(I18n.strings);
        const found = [];
        const seen = new Set();
        const add = (category, page, text) => {
            const id = `${category.name}|${text}`;
            if (!seen.has(id) && Strings.normalized(text).includes(q)) {
                seen.add(id);
                found.push({
                    category: category,
                    page: page,
                    text: text
                });
            }
        };
        for (const category of categories)
            add(category, "", category.label);
        for (const category of categories)
            for (const [page, prefixes] of [["", category.searchKeys], ...Object.entries(category.pageKeys)])
                for (const key of keys.filter(k => prefixes.some(prefix => k.startsWith(prefix)))) {
                    const text = I18n.t(key);
                    // Names of settings and choices, not notes, states, errors or texts with values in them.
                    if (typeof text === "string" && text.length <= 60 && !text.includes("{") && !/\.(error|failed|none|op)(\.|$)|Note$|Warning$/.test(key))
                        // Section titles are written in capitals, some choices in lower case; a result reads as a sentence.
                        add(category, page, text.charAt(0).toUpperCase() + (text === text.toUpperCase() ? text.slice(1).toLowerCase() : text.slice(1)));
                }
        return found.slice(0, 12);
    }
    readonly property int currentIndex: categories.findIndex(c => c.name === Panels.settingsCategory)
    readonly property Category current: categories[currentIndex] ?? null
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
                    Panels.showSettings(root.results[0].category.name, root.results[0].page);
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
                        readonly property Category category: modelData.category
                        readonly property bool open: root.openResult === index && Panels.settingsCategory === category.name

                        width: resultList.width
                        icon: category.icon
                        iconColor: open ? Theme.accent : Theme.muted
                        title: modelData.text
                        subtitle: modelData.text === category.label ? "" : category.label
                        highlighted: open
                        onClicked: {
                            root.openResult = index;
                            root.openResultY = y;
                            Panels.showSettings(category.name, modelData.page);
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

                        required property Category modelData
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

                            readonly property bool current: Panels.settingsCategory === entry.modelData.name

                            width: list.width
                            height: root.rowHeight
                            icon: entry.modelData.icon
                            iconColor: current ? Theme.accent : Theme.muted
                            title: entry.modelData.label
                            highlighted: current
                            onHoveredChanged: {
                                if (hovered)
                                    Panels.settingsCategory = entry.modelData.name;
                            }
                            // A click also leaves a page of the category.
                            onClicked: Panels.showSettings(entry.modelData.name, "")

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
        width: root.current?.panelWidth ?? 0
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

        // Scrolls when the settings are taller than the screen.
        ScrollArea {
            id: settingsScroll

            anchors {
                fill: parent
                margins: Theme.panelPadding
            }
            contentHeight: content.implicitHeight

            Column {
                id: content

                width: settingsScroll.usableWidth
                spacing: Theme.px(10)

                Title {
                    text: root.current?.label ?? ""
                }

                Loader {
                    width: parent.width
                    sourceComponent: root.current?.page ?? null
                }
            }
        }
    }
}
