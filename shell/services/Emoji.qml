pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.base
import qs.config

// The emoji picker's emoji: Unicode's list in its groups, with names and keywords in the shell's languages,
// written when the package builds; a development shell reads the one make emoji writes in build/. Read
// when the picker first opens. A chosen emoji goes to the clipboard, as in KDE's picker, and to the recently
// used ones, kept in the state folder. One skin tone, chosen in the picker and kept in the settings, applies
// to every emoji that has them, as in GNOME's and Windows' pickers; the recent ones are kept without it, so
// they follow a new choice.
Singleton {
    id: root

    // [{ char, group, name, words, tones }] in Unicode's order; name and words in the current language,
    // English where it has none, words with the English ones added, so either finds an emoji; tones the five
    // skin tone variants from light to dark, or none.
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
        const q = Strings.normalized(query.trim());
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
     * An emoji as shown and copied: in the chosen skin tone, if it has them.
     * @param {var} item  one of emoji
     * @returns {string}
     */
    function shown(item) {
        return Settings.emojiSkinTone > 0 && item.tones ? item.tones[Settings.emojiSkinTone - 1] : item.char;
    }

    /**
     * Puts an emoji on the clipboard, in the chosen skin tone, and among the recent ones.
     * @param {var} item  one of emoji
     */
    function copy(item) {
        const char = shown(item);
        Quickshell.execDetached(["wl-copy", "--", char]);
        recent = [item.char].concat(recent.filter(c => c !== item.char)).slice(0, recentLimit);
        recentFile.setText(JSON.stringify(recent));
        lastCopied = char;
        Indicator.show("copied");
    }

    /**
     * Chooses the skin tone emoji are shown in.
     * @param {int} tone  0 for the default, 1 to 5 from light to dark
     */
    function setSkinTone(tone) {
        Settings.set("emojiSkinTone", tone > 0 ? tone : undefined);
    }

    /** Builds the emoji with the current language's names. */
    function build(data) {
        const language = I18n.language;
        groups = data.groups;
        emoji = data.emoji.map(([char, group, names, words, tones]) => {
            const name = names[language] ?? names.en ?? "";
            return {
                char: char,
                tones: tones ?? null,
                group: group,
                label: name,
                name: Strings.normalized(name),
                words: Strings.normalized(` ${name} | ${(words[language] ?? "").replace(/ \| /g, " ")} ${names.en ?? ""} ${(words.en ?? "").replace(/ \| /g, " ")}`)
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
                const saved = JSON.parse(text());
                // A file edited by hand may hold anything; only a list of characters is taken.
                root.recent = Array.isArray(saved) ? saved.filter(c => typeof c === "string") : [];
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
