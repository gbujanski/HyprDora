pragma Singleton

import QtQuick
import Quickshell

// Text written into another language, Lua or a shell command, and text compared as a search compares it.
// Each lives here once, so escaping is right in one place: text from outside never becomes code.
Singleton {
    /**
     * Writes text as a Lua string literal it cannot leave, whatever it holds: a command can come from the
     * clipboard, which any web page may fill. Quotes and backslashes are escaped, control characters written
     * as decimal codes.
     * @param {string} text  any text
     * @returns {string}
     */
    function luaString(text) {
        return `"${String(text).replace(/[\\"\x00-\x1f\x7f]/g, c => c === "\\" || c === '"' ? `\\${c}` : `\\${String(c.charCodeAt(0)).padStart(3, "0")}`)}"`;
    }

    /**
     * Quotes text for a POSIX shell, for a command line that must stay one string; elsewhere text goes to
     * `sh -c` as a separate argument.
     * @param {string} text  any text
     * @returns {string}
     */
    function quoted(text) {
        return `'${String(text).replace(/'/g, `'\\''`)}'`;
    }

    /**
     * Reads text taken out of XML or markup: its five named entities become the characters they stand for.
     * @param {string} text  escaped text
     * @returns {string}
     */
    function unescaped(text) {
        const characters = {
            amp: "&",
            lt: "<",
            gt: ">",
            quot: '"',
            apos: "'"
        };
        return String(text).replace(/&(amp|lt|gt|quot|apos);/g, (_, name) => characters[name]);
    }

    /**
     * Lowercases text and drops diacritics, so "prze" finds "Przeglądarka" and "zolw" finds "Żółw".
     * @param {string} text  any text
     * @returns {string}
     */
    function normalized(text) {
        return (text ?? "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/ł/g, "l");
    }
}
