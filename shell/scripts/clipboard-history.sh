#!/bin/sh
# Keeps the clipboard history while its setting is on. hypr/autostart.lua has wl-paste run it at each copy, all session
# long, rather than the shell starting wl-paste with the setting: wl-paste begins with what the clipboard already holds,
# such as a password copied while the history was off.
# Usage: clipboard-history.sh store   adds the copy on standard input, unless the history is off
#        clipboard-history.sh clear   removes the history, from the shell once the setting is off
# CLIPHIST_DB_PATH is the history's file (hypr/env.lua). Copies marked as secret are left out by cliphist.
folder=$(dirname "${CLIPHIST_DB_PATH:?}")
mkdir -p "$folder"
# A copy being stored when the setting changes ends before the history is removed, and a later one finds it off.
exec 9>"$folder/lock"

# Whether the setting is on. Settings that cannot be read, such as a file edited by hand and half written, are off.
on() {
    python3 -I -c '
import json, sys
try:
    with open(sys.argv[1]) as f:
        sys.exit(json.load(f).get("clipboardHistory") is False)
except FileNotFoundError:
    pass
' "${XDG_CONFIG_HOME:-$HOME/.config}/hyprdora/settings.json" 2>/dev/null
}

case ${1:-} in
store)
    flock -s 9
    if on; then
        cliphist store 9>&-
    else
        # Read to its end, so the program copied from is not cut off.
        cat >/dev/null
    fi
    ;;
clear)
    # The file rather than its entries, which cliphist would leave readable in it. At once, as a program that never
    # finishes handing over its copy holds the lock, then again for a copy stored meanwhile,
    # unless the history was turned on again by then.
    rm -f -- "$CLIPHIST_DB_PATH"
    flock -x 9
    on || rm -f -- "$CLIPHIST_DB_PATH"
    ;;
*) exit 2 ;;
esac
