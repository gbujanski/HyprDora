#!/bin/bash
# Sets what closing the laptop's lid does, for the shell's Idle and lock settings: on battery, on mains
# power, and while an external monitor is connected (logind's "docked"). Run as root through pkexec, which
# asks for the administrator password, as it changes how the whole computer behaves.
#
# Usage: lid-settings BATTERY POWER DOCKED
#   each suspend, lock or ignore (nothing); POWER may also be "same", as on battery.
#
# The choice goes to a logind drop-in, which logind reads again on SIGHUP, so it applies at once. With
# logind's own defaults (suspend, same, ignore) the drop-in is removed.
set -u

dropin=/etc/systemd/logind.conf.d/60-hyprdora-lid.conf

valid() {
    case "$1" in suspend | lock | ignore) return 0 ;; esac
    [ "$2" = power ] && [ "$1" = same ]
}

if [ $# -ne 3 ] || ! valid "$1" battery || ! valid "$2" power || ! valid "$3" docked; then
    echo "usage: $0 suspend|lock|ignore suspend|lock|ignore|same suspend|lock|ignore" >&2
    exit 2
fi

if [ "$1" = suspend ] && [ "$2" = same ] && [ "$3" = ignore ]; then
    rm -f "$dropin"
else
    install -d -m 755 "${dropin%/*}"
    {
        echo "# Written by the shell's Idle and lock settings through /usr/libexec/hyprdora/lid-settings."
        echo "[Login]"
        echo "HandleLidSwitch=$1"
        [ "$2" != same ] && echo "HandleLidSwitchExternalPower=$2"
        echo "HandleLidSwitchDocked=$3"
    } >"$dropin.new"
    chmod 644 "$dropin.new"
    mv -f "$dropin.new" "$dropin"
fi
systemctl kill --kill-whom=main --signal=SIGHUP systemd-logind.service
