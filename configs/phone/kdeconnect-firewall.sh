#!/bin/sh
# Opens or closes KDE Connect's ports (firewalld's kdeconnect service, 1714-1764 TCP and UDP) in the
# firewall's default zone, as other distributions open them. Opened once, at the first install or update
# that brings KDE Connect, so a user who closes them later keeps them closed; closed when HyprDora is
# removed, if it opened them. A running firewalld takes the change at once.
# Run as root by the package: "open" after an install or update, "close" after removal.
set -u
marker=/var/lib/hyprdora/kdeconnect-firewall
command -v firewall-offline-cmd >/dev/null 2>&1 || exit 0

# Adds or removes the service, through the running firewalld or in its files when it is stopped.
change() {
    if firewall-cmd --state >/dev/null 2>&1; then
        firewall-cmd --permanent "$1=kdeconnect" >/dev/null && firewall-cmd --reload >/dev/null
    else
        firewall-offline-cmd "$1=kdeconnect" >/dev/null
    fi
}

case "${1:-}" in
open)
    [ -e "$marker" ] && exit 0
    change --add-service || exit 1
    mkdir -p "${marker%/*}" && touch "$marker"
    ;;
close)
    [ -e "$marker" ] || exit 0
    change --remove-service
    rm -f "$marker"
    rmdir "${marker%/*}" 2>/dev/null || :
    ;;
*)
    echo "usage: $0 open|close" >&2
    exit 2
    ;;
esac
