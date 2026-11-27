#!/bin/bash
# Run by systemd before and after sleep (/usr/lib/systemd/system-sleep). Some laptops, the MacBook Air 7,2
# among them, report the lid as an event a few seconds after going to sleep with the lid open, which wakes
# them at once: sleep after inactivity then lasted 8 to 10 seconds, and the locked screen seemed to turn on
# by itself. With the lid open, waking by the lid is turned off for that sleep and back on after it; with
# the lid closed nothing changes, so opening it still wakes the computer.
#
# Usage (by systemd): lid-wake pre|post suspend|hibernate|hybrid-sleep|suspend-then-hibernate
set -u

marker=/run/hyprdora/lid-wake-off

# The ACPI name of the lid's wake source, such as LID0: the line of /proc/acpi/wakeup for the lid device.
lid=$(awk '$4 ~ /PNP0C0D/ { print $1; exit }' /proc/acpi/wakeup 2>/dev/null)
[ -n "$lid" ] || exit 0

case "${1:-}" in
    pre)
        grep -qs open /proc/acpi/button/lid/*/state || exit 0
        grep -q "^${lid}[[:space:]].*\*enabled" /proc/acpi/wakeup || exit 0
        # Writing the name switches it, to disabled here.
        echo "$lid" >/proc/acpi/wakeup
        install -d -m 755 "${marker%/*}"
        touch "$marker"
        ;;
    post)
        [ -e "$marker" ] || exit 0
        rm -f "$marker"
        grep -q "^${lid}[[:space:]].*\*disabled" /proc/acpi/wakeup && echo "$lid" >/proc/acpi/wakeup
        ;;
esac
exit 0
