pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The emoji picker's emoji: Unicode's list in its groups, with names and keywords in the shell's languages,
// written when the package builds; a development shell reads the one make emoji writes in build/. Read
// when the picker first opens. A chosen emoji goes to the clipboard, as in KDE's picker, and to the recently
// used ones, kept in the state folder.
Singleton {
    id: root

    // [{ char, group, name, words }] in Unicode's order; name and words in the current language, English
    // where it has none, words with the English ones added, so either finds an emoji.
    property var emoji: []
    property var groups: []
    property bool loaded: false
    // Set when the picker first opens, so the data is read only then.
    property bool wanted: false
    // The recently chosen emoji, the newest first.
    property var recent: []
    readonly property int recentLimit: 30
    // The last emoji copied, for the indicator.
    property string lastCopied: ""

    /** Reads the emoji, once. */
    function load() {
        wanted = true;
    }

    /**
     * The emoji a query finds, those whose name starts with it first, then those with a word starting with
     * it, then any containing it.
     * @param {string} query  any text
     * @returns {var}
     */
    function search(query) {
        const q = Launcher.normalized(query.trim());
        if (q === "")
            return [];
        const starts = [], wordStarts = [], contains = [];
        for (const e of emoji) {
            if (e.name.startsWith(q))
                starts.push(e);
            else if (e.words.includes(` ${q}`) || e.words.startsWith(q))
                wordStarts.push(e);
            else if (e.words.includes(q))
                contains.push(e);
        }
        return starts.concat(wordStarts, contains);
    }

    /**
     * Puts an emoji on the clipboard and among the recent ones.
     * @param {string} char  the emoji
     */
    function copy(char) {
        Quickshell.execDetached(["wl-copy", "--", char]);
        recent = [char].concat(recent.filter(c => c !== char)).slice(0, recentLimit);
        recentFile.setText(JSON.stringify(recent));
        lastCopied = char;
        Indicator.show("copied");
    }

    /** Builds the emoji with the current language's names. */
    function build(data) {
        const language = I18n.language;
        groups = data.groups;
        emoji = data.emoji.map(([char, group, names, words]) => {
            const name = names[language] ?? names.en ?? "";
            return {
                char: char,
                group: group,
                label: name,
                name: Launcher.normalized(name),
                words: Launcher.normalized(` ${name} | ${(words[language] ?? "").replace(/ \| /g, " ")} ${names.en ?? ""} ${(words.en ?? "").replace(/ \| /g, " ")}`)
            };
        });
        loaded = true;
    }

    Connections {
        target: I18n
        function onLanguageChanged() {
            if (root.loaded)
                dataFile.reload();
        }
    }

    FileView {
        id: dataFile

        path: !root.wanted ? "" : Quickshell.shellDir.startsWith("/etc/") ? "/usr/share/hyprdora/data/emoji.json" : `${Quickshell.shellDir}/../build/data/emoji.json`
        printErrors: false
        onLoaded: {
            try {
                root.build(JSON.parse(text()));
            } catch (e) {
                console.warn(log, `emoji data: ${e}`);
            }
        }
        onLoadFailed: console.warn(log, `no emoji data in ${path}: it is written when the package builds, or by make emoji`)
    }

    FileView {
        id: recentFile

        path: `${Launcher.stateDir}/emoji.json`
        printErrors: false
        onLoaded: {
            try {
                root.recent = JSON.parse(text()) ?? [];
            } catch (e) {
                root.recent = [];
            }
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.emoji"
    }
}
