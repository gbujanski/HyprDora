#!/bin/sh
# Opens or closes KDE Connect's ports (firewalld's kdeconnect service, 1714-1764 TCP and UDP) in the
# firewall's home zone, where the shell puts a network marked trusted, so a phone reaches the computer only
# on such a network. Opened once, at the first install or update that brings this, so a user who closes
# them later keeps them closed; closed when HyprDora is removed, if it opened them. A running firewalld
# takes the change at once.
# The marker says what HyprDora opened: "home" the home zone; "none" nothing, as the ports were closed by
# hand before; empty the default zone, as earlier versions did, which an update moves to the home zone.
# Run as root by the package: "open" after an install or update, "close" before removal.
set -u
marker=/var/lib/hyprdora/kdeconnect-firewall
command -v firewall-offline-cmd >/dev/null 2>&1 || exit 0

# Runs a firewall command on the saved configuration: through the running firewalld, or in its files
# when it is stopped.
firewall() {
    if firewall-cmd --state >/dev/null 2>&1; then
        firewall-cmd --permanent "$@"
    else
        firewall-offline-cmd "$@"
    fi
}

# Applies the saved configuration to a running firewalld.
reload() {
    if firewall-cmd --state >/dev/null 2>&1; then
        firewall-cmd --reload >/dev/null
    fi
}

# The default zone's name.
default_zone() {
    if firewall-cmd --state >/dev/null 2>&1; then
        firewall-cmd --get-default-zone
    else
        firewall-offline-cmd --get-default-zone
    fi
}

# Writes the marker.
mark() {
    mkdir -p "${marker%/*}" && printf '%s\n' "$1" >"$marker"
}

case "${1:-}" in
open)
    if [ ! -e "$marker" ]; then
        firewall --zone=home --add-service=kdeconnect >/dev/null || exit 1
        reload
        mark home
    elif [ ! -s "$marker" ]; then
        # Added to the home zone first, so a failure leaves the ports where they were, for the next update.
        if firewall --query-service=kdeconnect >/dev/null; then
            firewall --zone=home --add-service=kdeconnect >/dev/null || exit 1
            if [ "$(default_zone)" != home ]; then
                firewall --remove-service=kdeconnect >/dev/null || exit 1
            fi
            reload
            mark home
        else
            mark none
        fi
    fi
    ;;
close)
    [ -e "$marker" ] || exit 0
    case "$(cat "$marker")" in
    home) firewall --zone=home --remove-service=kdeconnect >/dev/null ;;
    none) ;;
    *) firewall --remove-service=kdeconnect >/dev/null ;;
    esac
    reload
    rm -f "$marker"
    rmdir "${marker%/*}" 2>/dev/null || :
    ;;
*)
    echo "usage: $0 open|close" >&2
    exit 2
    ;;
esac
