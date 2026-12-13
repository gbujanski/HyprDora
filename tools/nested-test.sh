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
#   KEYRING       a gnome-keyring of its own, empty and unlocked, its password "test", on a bus of its own
#                 (OWN_BUS is implied); in the body `keyring lock`, `keyring stop` and `keyring start`, which
#                 also unlocks it again. No prompt can show, so an unlock the shell asks for fails, until
#                 `keyring prompter` lets the real one show in the nested session; then `keyring answer TEXT`
#                 types a password of small letters and digits into it, wherever the keyboard is, and `keyring cancel` closes it
#                 `keyring refuse draft|note|lookup` fails the next write of a note's draft or text, or the
#                 next read, after a second, as a prompt cancelled (tools/test-bin/secret-tool)
#   HOOKS         names in tools/test-hooks, such as notes or "notes restart": the shell runs from a copy in build/test/NAME/shell
#                 with IPC of its own for the test, to drive what has no IPC and cannot be clicked. Each file
#                 there, PATH.qml.in, goes into the copy's PATH.qml before its last brace, its imports on top.
#                 With restart, `q restarttest ask` asks for the shell's own restart, and `restarted` in the
#                 body says yes or no, then forgets it; the real service is never restarted
#                 (tools/test-bin/systemctl)
#   OPENMETEO     a server of the test's own for Open-Meteo's forecast (tools/test-openmeteo.py) and a time
#                 zone of its own (tools/test-bin/timedatectl), for the automatic time zone and the weather: the
#                 real zone is never changed. The shell runs from a copy that waits 2 s for a zone and asks
#                 again after 3. In the body
#                   openmeteo answer WHAT  a zone (Asia/Tokyo at first), a status such as 503, "slow ZONE",
#                                          hang, or "text ..."
#                   openmeteo asked        the requests since the last time, one a line
#                   zone changes           the zones set since the last time, one a line
#                   zone slow SECONDS      how long reading the zone takes, 0 at first
#                   `q location located LATITUDE LONGITUDE METRES` hands the shell a place
#   SCREENS       screens and a light sensor of the test's own (tools/test-screens), for the brightness, dimming
#                 when idle and the automatic brightness, which then run as in a real session; locking and
#                 suspending are still only logged. The laptop's screen is a backlight at half. In the body
#                   screen plug NAME [LEVEL]  connects a monitor, such as DP-7, each with a number of its own,
#                                             with its brightness, 0 to 100; without LEVEL as it was
#                   screen unplug NAME        disconnects it; plug eDP-1 for the automatic brightness
#                   screen deaf NAME          it stays connected but stops answering, until plugged
#                   screen level NAME         prints the brightness the monitor has
#                   light LUX                 changes the light, 300 at first
#                 It needs SETTINGS for a short time before dimming: {"idle": {"dim": 3, "ac": {"dim": 3}}};
#                 `W -k Shift_L` brings the user back
#   LAYOUT        the display layout can be changed: the shell does not count the nested session's own window,
#                 WAYLAND-1, as a monitor, and HYPRDORA-TEST is not put back at every reload. A laptop's screen
#                 is `hyprctl output create headless eDP-1` in the body
#   TIMEOUT       seconds until the nested Hyprland is ended, 120 at first; a test that runs into it says so
# The real session is not touched, but for a window rule while the test runs: the nested one has its own
# config, state and data folders and Wayland socket, and its window opens on workspace 10, out of sight; it
# draws on a headless output, HYPRDORA-TEST, 1440x900, which screenshots show. The keyring is the session's own, unless OWN_BUS gives a bus without it
# or KEYRING another one.
set -u
[ -n "${1:-}" ] && [ -f "${2:-}" ] || { sed -n '3,4p' "$0"; exit 2; }
R=$(cd "$(dirname "$0")/.." && pwd)
if [ -n "${OWN_BUS:-}${KEYRING:-}" ] && [ -z "${NESTED_TEST_BUS:-}" ]; then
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

[ -z "${LAYOUT:-}" ] || sed -i '/HYPRDORA-TEST/d' "$T/config/hypr/settings.lua"

if [ -n "${HOOKS:-}" ]; then
    cp -r "$SH" "$T/shell"
    SH=$T/shell
    read -ra names <<<"$HOOKS"
    for name in "${names[@]}"; do
        hooks=$R/tools/test-hooks/$name
        [ -d "$hooks" ] || { echo "no hooks in $hooks"; exit 2; }
        while IFS= read -r -d '' hook; do
            file=${hook#"$hooks"/}
            file=$SH/${file%.in}
            [ -f "$file" ] || { echo "the shell has no ${file#"$SH"/} for its hook"; exit 1; }
            { grep '^import ' "$hook"; sed '$d' "$file"; grep -v '^import ' "$hook"; echo "}"; } >"$file.new"
            # A pragma comes before any import.
            { grep '^pragma ' "$file.new"; grep -v '^pragma ' "$file.new"; } >"$file"
            rm "$file.new"
        done < <(find "$hooks" -name '*.qml.in' -print0)
    done
fi

# Changes a line of the shell's copy for the test: FILE PATTERN TEXT, for sed. Each has to find its line, or the
# test would reach the real thing.
replace() {
    if [ "$SH" != "$T/shell" ]; then
        cp -r "$SH" "$T/shell"
        SH=$T/shell
    fi
    grep -q "$2" "$SH/$1" || { echo "the shell's $1 has no $2 to replace for the test"; exit 1; }
    sed -i "s#$2#$3#" "$SH/$1"
}

if [ -n "${LAYOUT:-}" ]; then
    replace services/Displays.qml 'return raw\.map(' 'return raw.filter(m => m.name !== "WAYLAND-1").map('
fi
if [ -n "${SCREENS:-}" ]; then
    export SCREENS_DIR=$T/screens
    mkdir -p "$SCREENS_DIR/monitors" "$SCREENS_DIR/unplugged"
    touch "$SCREENS_DIR/light"
    # A nested shell otherwise only logs what it would do to the screens; Idle's other steps keep to that.
    replace services/Idle.qml '^        if (dev) {$' '        if (false) {'
    replace services/AutoBrightness.qml '^        if (dev) {$' '        if (false) {'
    replace services/AutoBrightness.qml 'command: \["busctl".*"HasAmbientLight".*' \
        'command: ["printf", "%s\\\\n", "{\\"data\\":true}", "{\\"data\\":\\"lux\\"}"]'
fi
screen() {
    local here=$SCREENS_DIR/monitors/$2 away=$SCREENS_DIR/unplugged/$2
    case $1 in
    plug)
        [ ! -e "$away" ] || mv "$away" "$here"
        [ -z "${3:-}" ] || echo "$3" >"$here"
        hyprctl -j monitors all | grep -q "\"name\": \"$2\"" || hyprctl output create headless "$2" >/dev/null
        ;;
    unplug)
        screen deaf "$2"
        hyprctl output remove "$2" >/dev/null
        ;;
    deaf) [ ! -e "$here" ] || mv "$here" "$away" ;;
    level) cat "$here" ;;
    esac
}
light() { echo "    Light changed: $1 (lux)" >>"$SCREENS_DIR/light"; }

openmeteo_pid=""
if [ -n "${OPENMETEO:-}" ]; then
    export OPENMETEO_DIR=$T/openmeteo
    mkdir "$OPENMETEO_DIR"
    echo Asia/Tokyo >"$OPENMETEO_DIR/answer"
    echo Europe/Warsaw >"$OPENMETEO_DIR/zone"
    echo 0 >"$OPENMETEO_DIR/delay"
    touch "$OPENMETEO_DIR/asked" "$OPENMETEO_DIR/changes"
    python3 -I "$R/tools/test-openmeteo.py" "$OPENMETEO_DIR" &
    openmeteo_pid=$!
    trap 'kill "$openmeteo_pid" 2>/dev/null' EXIT
    for _ in $(seq 1 40); do
        [ -s "$OPENMETEO_DIR/port" ] && break
        sleep 0.1
    done
    [ -s "$OPENMETEO_DIR/port" ] || { echo "the test's Open-Meteo did not start"; exit 1; }
    server=http://127.0.0.1:$(cat "$OPENMETEO_DIR/port")
    replace services/Location.qml 'https://api\.open-meteo\.com' "$server"
    replace services/Weather.qml 'https://api\.open-meteo\.com' "$server"
    replace services/Location.qml 'interval: 15000' 'interval: 2000'
    replace config/Settings.qml 'timezoneRetry: .*' 'timezoneRetry: 3000'
fi
# Prints a file of notes and empties it.
take() { cat "$1" && : >"$1"; }
openmeteo() {
    case $1 in
    answer) echo "$2" >"$OPENMETEO_DIR/answer" ;;
    asked) take "$OPENMETEO_DIR/asked" ;;
    esac
}
zone() {
    case $1 in
    changes) take "$OPENMETEO_DIR/changes" ;;
    slow) echo "$2" >"$OPENMETEO_DIR/delay" ;;
    esac
}

# The test's keyring: its files in the data folder and its sockets in the result folder, away from the
# session's own.
keyring_pid=""
prompter_pid=""
keyring() {
    case $1 in
    start)
        keyring stop
        mkdir -p "$T/run" && chmod 700 "$T/run"
        printf test | XDG_RUNTIME_DIR=$T/run XDG_DATA_HOME=$T/data gnome-keyring-daemon --unlock --foreground \
            --components=secrets --control-directory="$T/run/keyring" >"$T/keyring.out" 2>&1 &
        keyring_pid=$!
        for _ in $(seq 1 40); do
            busctl --user get-property org.freedesktop.secrets /org/freedesktop/secrets/collection/login \
                org.freedesktop.Secret.Collection Locked 2>/dev/null | grep -q false && return
            sleep 0.1
        done
        echo "the test's keyring did not start; see $T/keyring.out"
        return 1
        ;;
    stop)
        [ -n "$keyring_pid" ] || return 0
        kill "$keyring_pid" 2>/dev/null
        wait "$keyring_pid" 2>/dev/null
        keyring_pid=""
        ;;
    lock)
        busctl --user call org.freedesktop.secrets /org/freedesktop/secrets org.freedesktop.Secret.Service \
            Lock ao 1 /org/freedesktop/secrets/collection/login >/dev/null
        ;;
    refuse) echo "$2" >"$KEYRING_REFUSE" ;;
    prompter)
        /usr/libexec/gcr-prompter >"$T/prompter.out" 2>&1 &
        prompter_pid=$!
        for _ in $(seq 1 40); do
            busctl --user status org.gnome.keyring.SystemPrompter >/dev/null 2>&1 && return
            sleep 0.1
        done
        echo "the keyring's prompter did not start; see $T/prompter.out"
        return 1
        ;;
    answer)
        for ((i = 0; i < ${#2}; i++)); do prompt_key "${2:i:1}"; done
        prompt_key Return
        ;;
    cancel) prompt_key Escape ;;
    esac
}
# A key for the prompt, through Hyprland: GTK does not get wtype's Return and Escape.
prompt_key() {
    hyprctl dispatch "hl.dsp.send_shortcut({ mods = \"\", key = \"$1\", window = \"class:^gcr-prompter\$\" })" >/dev/null
}

# The nested window opens on workspace 10 of the running session without taking the view or the focus, so a
# test does not get in the way of work there; the rule is turned off when the test ends.
instances() { hyprctl instances -j | python3 -I -c 'import json, sys; [print(i["instance"], i["wl_socket"]) for i in json.load(sys.stdin)]'; }
# The running session by its Wayland socket: HYPRLAND_INSTANCE_SIGNATURE may be left from an earlier login,
# as in a terminal that outlived it, and the rule would then go nowhere and the window show on screen.
outer=$(instances | awk -v socket="${WAYLAND_DISPLAY:-}" '$2 == socket { print $1; exit }')
[ -n "$outer" ] || { echo "no running Hyprland on WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-}"; exit 1; }
export HYPRLAND_INSTANCE_SIGNATURE=$outer
hyprctl eval 'HyprDoraNestedTest = hl.window_rule({ name = "hyprdora-nested-test", match = { class = "^(aquamarine)$" }, workspace = "10 silent" })' >/dev/null
trap '[ -z "$openmeteo_pid" ] || kill "$openmeteo_pid" 2>/dev/null; [ -z "$prompter_pid" ] || kill "$prompter_pid" 2>/dev/null; keyring stop; HYPRLAND_INSTANCE_SIGNATURE=$outer hyprctl eval "HyprDoraNestedTest:set_enabled(false)" >/dev/null 2>&1' EXIT

if [ -n "${KEYRING:-}" ]; then
    keyring start || exit 1
    export KEYRING_REFUSE=$T/keyring-refuse
fi
export NESTED_RESTARTED=$T/restarted PATH=$R/tools/test-bin:$PATH
[ -z "${SCREENS:-}" ] || PATH=$R/tools/test-screens:$PATH
restarted() { if rm "$NESTED_RESTARTED" 2>/dev/null; then echo yes; else echo no; fi; }

before=$(instances)
cd "$R" || exit 1
# Hyprland by itself imports its environment into systemd at start and stops graphical-session.target at
# exit, which ended the real session's shell and portals; the variables turn both off.
HYPRLAND_NO_SD_VARS=1 HYPRLAND_NO_SD_TARGET=1 HYPRLAND_NO_SD_NOTIFY=1 \
    XDG_CONFIG_HOME=$T/config XDG_STATE_HOME=$T/state XDG_DATA_HOME=$T/data HYPRDORA_SHELL=$SH timeout "${TIMEOUT:-120}" Hyprland --config "$R/hypr/init.lua" >"$T/hyprland.out" 2>&1 &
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

kill -0 "$TPID" 2>/dev/null || echo "the nested Hyprland ended before the test did, after ${TIMEOUT:-120} s at most; see TIMEOUT"

XDG_CONFIG_HOME=$T/config qs -p "$SH" log 2>/dev/null | grep -E 'ERROR|TypeError|ReferenceError' | head -5
hyprctl dispatch 'hl.dsp.exit()' >/dev/null 2>&1
