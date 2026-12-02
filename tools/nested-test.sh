#!/bin/bash
# Runs a test in a nested Hyprland with the shell from the repository, then closes it.
# Usage: [SETTINGS=file] [EMPTY_CONFIG=1] tools/nested-test.sh NAME BODY_FILE [SHELL_DIR]
#   NAME          results go to build/test/NAME: config/, shots/, hyprland.out
#   BODY_FILE     a bash file sourced once the shell answers; it can use
#                   q ARGS     the nested shell's IPC, as in `q panel open sound`
#                   W ARGS     wtype, to type or press keys, as in `W -k Escape`
#                   T R SH     the result folder, the repository, the shell folder
#                   TPID       the nested Hyprland's process
#                 screenshots: `grim "$T/shots/name.png"`, run inside the body
#   SHELL_DIR     another copy of the shell, the repository's by default
#   SETTINGS      a settings.json to start with, such as ~/.config/hyprdora/settings.json
#   STATE         a state folder to start with, such as an earlier test's build/test/NAME/state
#   DATA          a data folder to start with, such as an earlier test's build/test/NAME/data
#   EMPTY_CONFIG  start without the config folders, as on a new account
#   OWN_BUS       a session bus of its own, so the nested shell is the notification server and `notify-send`
#                 in the body reaches it; nothing starts on it by itself (tools/test-bus.conf)
# The real session is not touched, but for a window rule while the test runs: the nested one has its own
# config, state and data folders and Wayland socket, and its window opens on workspace 10, out of sight; it
# draws on a headless output, HYPRDORA-TEST, 1440x900, which screenshots show. The keyring is the session's own, unless OWN_BUS gives a bus without it.
set -u
[ -n "${1:-}" ] && [ -f "${2:-}" ] || { sed -n '3,4p' "$0"; exit 2; }
R=$(cd "$(dirname "$0")/.." && pwd)
if [ -n "${OWN_BUS:-}" ] && [ -z "${NESTED_TEST_BUS:-}" ]; then
    exec env NESTED_TEST_BUS=1 dbus-run-session --config-file="$R/tools/test-bus.conf" -- "$0" "$@"
fi
BODY_FILE=$(realpath "$2")
SH=$(realpath "${3:-$R/shell}")
T=$R/build/test/$1
rm -rf "$T"
mkdir -p "$T/config/hypr" "$T/config/hyprdora" "$T/shots"
[ -n "${SETTINGS:-}" ] && cp "$SETTINGS" "$T/config/hyprdora/settings.json"
if [ -n "${STATE:-}" ]; then cp -r "$(realpath "$STATE")" "$T/state"; else mkdir -p "$T/state"; fi
if [ -n "${DATA:-}" ]; then cp -r "$(realpath "$DATA")" "$T/data"; else mkdir -p "$T/data"; fi
if [ -n "${EMPTY_CONFIG:-}" ]; then
    rm -rf "$T/config/hypr" "$T/config/hyprdora"
    mkdir -p "$T/config/hypr"
else
    printf 'hl.monitor({ output = "HYPRDORA-TEST", mode = "1440x900", position = "0x0", scale = 1 })\n' >"$T/config/hypr/monitors.lua"
fi
# The nested Hyprland draws on a headless output of its own, HYPRDORA-TEST, rather than its window, which is
# out of sight and gets no frames there; settings.lua turns the window's output off, after any reload too.
printf 'hl.monitor({ output = "WAYLAND-1", disabled = true })\nhl.monitor({ output = "HYPRDORA-TEST", mode = "1440x900", position = "0x0", scale = 1 })\n' >"$T/config/hypr/settings.lua"

# The nested window opens on workspace 10 of the running session without taking the view or the focus, so a
# test does not get in the way of work there; the rule is turned off when the test ends.
instances() { hyprctl instances -j | python3 -I -c 'import json, sys; [print(i["instance"], i["wl_socket"]) for i in json.load(sys.stdin)]'; }
# The running session by its Wayland socket: HYPRLAND_INSTANCE_SIGNATURE may be left from an earlier login,
# as in a terminal that outlived it, and the rule would then go nowhere and the window show on screen.
outer=$(instances | awk -v socket="${WAYLAND_DISPLAY:-}" '$2 == socket { print $1; exit }')
[ -n "$outer" ] || { echo "no running Hyprland on WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-}"; exit 1; }
export HYPRLAND_INSTANCE_SIGNATURE=$outer
hyprctl eval 'HyprDoraNestedTest = hl.window_rule({ name = "hyprdora-nested-test", match = { class = "^(aquamarine)$" }, workspace = "10 silent" })' >/dev/null
trap 'HYPRLAND_INSTANCE_SIGNATURE=$outer hyprctl eval "HyprDoraNestedTest:set_enabled(false)" >/dev/null 2>&1' EXIT

before=$(instances)
cd "$R" || exit 1
# Hyprland by itself imports its environment into systemd at start and stops graphical-session.target at
# exit, which ended the real session's shell and portals; the variables turn both off.
HYPRLAND_NO_SD_VARS=1 HYPRLAND_NO_SD_TARGET=1 HYPRLAND_NO_SD_NOTIFY=1 \
    XDG_CONFIG_HOME=$T/config XDG_STATE_HOME=$T/state XDG_DATA_HOME=$T/data HYPRDORA_SHELL=$SH timeout 120 Hyprland --config "$R/hypr/init.lua" >"$T/hyprland.out" 2>&1 &
# shellcheck disable=SC2034 # used by test bodies
TPID=$!
nested=""
for _ in $(seq 1 40); do
    nested=$(instances | grep -vxF "$before" | head -1)
    [ -n "$nested" ] && break
    sleep 0.25
done
[ -n "$nested" ] || { echo "the nested Hyprland did not start; see $T/hyprland.out"; exit 1; }
read -r sig socket <<<"$nested"
export HYPRLAND_INSTANCE_SIGNATURE=$sig WAYLAND_DISPLAY=$socket
hyprctl output create headless HYPRDORA-TEST >/dev/null
hyprctl dispatch 'hl.dsp.focus({ workspace = 1 })' >/dev/null

q() { XDG_CONFIG_HOME=$T/config qs -p "$SH" ipc call "$@"; }
for _ in $(seq 1 40); do
    q panel current >/dev/null 2>&1 && break
    sleep 0.25
done
sleep 1

# wtype is unpacked into build/ rather than installed, as the system does not need it.
wtype_bin=$R/build/test/wtype/usr/bin/wtype
if [ ! -x "$wtype_bin" ]; then
    (mkdir -p "$R/build/test/wtype" && cd "$R/build/test/wtype" && dnf -q download wtype >/dev/null 2>&1 &&
        rpm2cpio wtype-*.rpm | cpio -idm --quiet)
fi
W() { "$wtype_bin" "$@"; }

# shellcheck source=/dev/null
. "$BODY_FILE"

XDG_CONFIG_HOME=$T/config qs -p "$SH" log 2>/dev/null | grep -E 'ERROR|TypeError|ReferenceError' | head -5
hyprctl dispatch 'hl.dsp.exit()' >/dev/null 2>&1
