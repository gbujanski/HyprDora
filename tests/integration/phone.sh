# shellcheck shell=bash
# What a paired phone gets of the clipboard, from the real KDE Connect to a second one that stands for the phone: a
# copy while the setting is on, never one marked as a password, nothing while it is off.

# The phone's own bus, and what it is asked there.
phone_bus=$(dbus-daemon --config-file="$R/tools/test-bus.conf" --fork --print-address)
on_phone() { DBUS_SESSION_BUS_ADDRESS=$phone_bus busctl --user "$@"; }
unshare --user --net --map-current-user --keep-caps "$R/tests/integration/phone/network.sh" "$T" "$phone_bus" &
network=$!

devices() { "$1" --json=short call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon devices bb false "$2" 2>/dev/null | grep -oE '[0-9a-f]{32}'; }
computer() { busctl --user "$@"; }
found() { if [ -n "$(devices computer false)" ] && [ -n "$(devices on_phone false)" ]; then echo yes; fi; }
# Announced again, as by KDE Connect's own refresh: the first time the other may not listen yet.
for _ in $(seq 1 10); do
    [ -z "$(found)" ] || break
    computer call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon forceOnNetworkChange >/dev/null 2>&1
    sleep 1.5
done
is "the computer and the phone find each other" yes found
[ -n "$(found)" ] || exit 1
phone=$(devices computer false)
computer=$(devices on_phone false)
written() { sort "$T/config/kdeconnect/$phone/kdeconnect_clipboard/config" | grep '=' | paste -sd' '; }
is "before pairing, passwords are kept from it" sendPassword=false written

pair() { "$1" call org.kde.kdeconnect "/modules/kdeconnect/devices/$2" org.kde.kdeconnect.device "$3" >/dev/null; }
pair computer "$phone" requestPairing
sleep 1
pair on_phone "$computer" acceptPairing
is "they pair" "$phone" devices computer true

# What the phone's clipboard holds: it sends it back to the computer, which copies something else first. That is
# marked as a password, so it stays here.
on_the_phone() {
    printf "not asked yet" | wl-copy --sensitive
    on_phone call org.kde.kdeconnect "/modules/kdeconnect/devices/$computer/clipboard" org.kde.kdeconnect.device.clipboard sendClipboard >/dev/null
    sleep 0.5
    wl-paste -n 2>/dev/null
}
# Copies TEXT, with wl-copy's options after it, and gives it the time to arrive, or not to.
copy() { printf %s "$1" | wl-copy "${@:2}"; sleep 1; }
settings() { printf '%s\n' "$1" >"$T/config/hyprdora/settings.json"; }

copy plain
is "a copy reaches the phone" plain on_the_phone
copy hunter2 --sensitive
is "one marked as a password does not" plain on_the_phone

settings '{"clipboardToPhone": false}'
is "turned off, KDE Connect is told" "autoShare=false sendPassword=false" written
copy private
is "and a copy stays here" plain on_the_phone

relaunch
is "the shell's restart keeps it off" "autoShare=false sendPassword=false" written
settings '{}'
is "turned on again, KDE Connect is told" "autoShare=true sendPassword=false" written
copy shared
is "and a copy reaches the phone" shared on_the_phone

# One phone turned off in KDE Connect's own window, which the shell leaves alone.
sed -i s/autoShare=true/autoShare=false/ "$T/config/kdeconnect/$phone/kdeconnect_clipboard/config"
relaunch
sleep 1
is "a phone turned off on its own stays off" "autoShare=false sendPassword=false" written

# KDE Connect's settings in the way of a write, as with another owner.
rm "$T/config/kdeconnect/$phone/kdeconnect_clipboard/config"
chmod a-w "$T/config/kdeconnect/$phone/kdeconnect_clipboard"
settings '{"clipboardToPhone": false}'
# shellcheck disable=SC2016 # expanded by sh
is "a failed write is said" yes sh -c 'grep -q "cannot write what the phones get" "$1" && echo yes' - "$T/hyprland.out"
chmod u+w "$T/config/kdeconnect/$phone/kdeconnect_clipboard"
q panel settings privacy
is "and tried again when the page opens" "autoShare=false sendPassword=false" written
q panel close

# The same while it is turned on: the next try still turns the phone on.
chmod a-w "$T/config/kdeconnect/$phone/kdeconnect_clipboard" "$T/config/kdeconnect/$phone/kdeconnect_clipboard/config"
settings '{}'
sleep 1
is "nothing written while it cannot be" "autoShare=false sendPassword=false" written
chmod u+w "$T/config/kdeconnect/$phone/kdeconnect_clipboard" "$T/config/kdeconnect/$phone/kdeconnect_clipboard/config"
q panel settings privacy
is "turned on at the next try" "autoShare=true sendPassword=false" written

kill "$network" "$(cat "$T/phone/pid")"
