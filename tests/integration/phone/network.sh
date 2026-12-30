#!/bin/bash
# For phone.sh: KDE Connect twice, as the computer on the test's session bus and as a phone on a bus and in a home
# of its own, each with its own address on a network the two share, as it takes no connection from its own address.
# Usage: unshare --user --net --map-current-user --keep-caps network.sh FOLDER PHONE_BUS
#   FOLDER     the test's result folder: the computer's settings in config/, the phone's in phone/
#   PHONE_BUS  the address of the phone's bus
set -eu
T=$1
export QT_FORCE_STDERR_LOGGING=1
for config in config phone/config; do
    mkdir -p "$T/$config/kdeconnect"
    # The network has no broadcast for them, so each is told the other's address.
    printf '[General]\ncustomDevices=10.9.0.1,10.9.0.2\nname=%s\n' "${config%%/*}" >"$T/$config/kdeconnect/config"
done
rm -f "$T/phone/pid"

# shellcheck disable=SC2016 # expanded by the phone's own shell
env HOME="$T/phone" XDG_CONFIG_HOME="$T/phone/config" XDG_DATA_HOME="$T/phone/data" XDG_CACHE_HOME="$T/phone/cache" \
    QT_QPA_PLATFORM=offscreen DBUS_SESSION_BUS_ADDRESS="$2" unshare --net sh -c '
        echo $$ >"$HOME/pid"
        while ! ip addr add 10.9.0.2/24 dev phone 2>/dev/null; do sleep 0.1; done
        ip link set phone up
        exec kdeconnectd' >"$T/phone.out" 2>&1 &
while [ ! -s "$T/phone/pid" ]; do sleep 0.1; done
ip link add computer type veth peer name phone netns "$(cat "$T/phone/pid")"
ip addr add 10.9.0.1/24 dev computer
ip link set computer up
XDG_CONFIG_HOME="$T/config" XDG_DATA_HOME="$T/data" XDG_CACHE_HOME="$T/cache" exec kdeconnectd >"$T/computer.out" 2>&1
