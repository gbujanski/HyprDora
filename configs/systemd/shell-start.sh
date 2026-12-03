#!/bin/bash
# Starts the shell with the icon theme and the text size chosen in the settings, which are read once at start:
# the theme from QS_ICON_THEME, the size as Qt's scale for the whole shell (QT_SCALE_FACTOR), so text, icons
# and spacing grow together and nothing is cut. Only the values the settings offer are passed on; anything
# else falls back to Papirus and the normal size.
# Arguments go to Quickshell, such as -c hyprdora or -p for a development copy. A development copy logs the
# shell's debug messages too; otherwise warnings from other components that say nothing about the shell
# are left out, such as Fedora's desktop files Quickshell cannot parse.
# The installed shell runs through a link named hyprdora-shell, the name a process list such as top shows,
# which takes it from the file executed; a development copy stays qs, so the two are told apart.
settings="${XDG_CONFIG_HOME:-$HOME/.config}/hyprdora/settings.json"
read -r theme scale <<<"$(python3 -I -c '
import json, sys
try:
    with open(sys.argv[1]) as f:
        settings = json.load(f)
except Exception:
    settings = {}
print(settings.get("iconTheme") or "-", settings.get("textScale") or "-")
' "$settings" 2>/dev/null)"
case "$theme" in
    Papirus | Adwaita) ;;
    *) theme=Papirus ;;
esac
export QS_ICON_THEME="$theme"
case "$scale" in
    1.25 | 1.5) export QT_SCALE_FACTOR="$scale" ;;
esac
if [ "${1:-}" = -p ]; then
    program=/usr/bin/qs
    rules="hyprdora.*.debug=true"
else
    program=/usr/libexec/hyprdora/hyprdora-shell
    rules="quickshell.desktopentry.warning=false;qt.accessibility.atspi.warning=false;quickshell.service.pipewire.node.warning=false"
fi
exec "$program" --log-rules "$rules" "$@"
