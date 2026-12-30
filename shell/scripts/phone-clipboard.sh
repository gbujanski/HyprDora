#!/bin/sh
# Writes what paired phones get of the clipboard, into KDE Connect's own settings, which it keeps for each phone.
# Usage: phone-clipboard.sh SHARE [ID...]
#   SHARE  true or false: whether what is copied is sent; empty leaves each phone as it is
#   ID     a phone KDE Connect knows; those with settings from before are written too, also while it does not run
# What is marked as a password is never sent. A running KDE Connect takes a change at once, by its own signal.
config=${XDG_CONFIG_HOME:-$HOME/.config}/kdeconnect
share=$1
shift
case $share in
true | false | "") ;;
*) exit 2 ;;
esac

status=0
for file in "$config"/*/kdeconnect_clipboard/config; do
    [ -f "$file" ] || continue
    id=${file%/kdeconnect_clipboard/config}
    set -- "$@" "${id##*/}"
done

for id; do
    # A phone names itself, and its id becomes a folder's name and part of a D-Bus path.
    case $id in
    "" | *[!A-Za-z0-9_-]*) continue ;;
    esac
    file=$config/$id/kdeconnect_clipboard/config
    changed=
    for setting in sendPassword=false ${share:+"autoShare=$share"}; do
        grep -qsx "$setting" "$file" && continue
        if kwriteconfig6 --file "$file" --group General --key "${setting%=*}" "${setting#*=}" && grep -qsx "$setting" "$file"; then
            changed=1
        else
            status=1
        fi
    done
    # A D-Bus path takes no hyphen, which older ids have; KDE Connect reads the file when the phone connects.
    case $id in *-*) continue ;; esac
    [ -z "$changed" ] || busctl --user emit "/kdeconnect/$id/kdeconnect_clipboard" org.kde.kdeconnect.config configChanged 2>/dev/null || :
done
exit "$status"
