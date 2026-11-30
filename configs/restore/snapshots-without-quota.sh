#!/bin/sh
# Turns off the btrfs quota that HyprDora's installer used to set up for snapper, once, on a system installed
# before it stopped. Deleting a snapshot under quota makes btrfs rescan its quota groups, which can take
# minutes and keeps the computer from suspending meanwhile; on a laptop whose fallback sleep fails, closing
# the lid then hung it. Snapper keeps a number of snapshots instead, as Fedora's own setup does: the 10 newest
# and 4 important ones. Only the configuration the installer wrote is changed, so a quota set up by hand stays.
# Run as root by the package after an install or update.
set -u
marker=/var/lib/hyprdora/snapshots-without-quota
config=/etc/snapper/configs/root
[ -e "$marker" ] && exit 0

if [ -f "$config" ] && grep -q '^QGROUP="1/0"' "$config" && grep -q '^NUMBER_LIMIT="2-10"' "$config" && grep -q '^SPACE_LIMIT="0.1"' "$config"; then
    snapper --no-dbus -c root set-config QGROUP= NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=4 || exit 1
    btrfs quota disable / || exit 1
    # snapperd keeps the configuration in memory.
    systemctl try-restart snapperd.service >/dev/null 2>&1 || :
fi
mkdir -p "${marker%/*}" && touch "$marker"
