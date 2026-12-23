#!/bin/bash
# Runs a test in a nested Hyprland with the shell from the repository, then closes it.
# Usage: [SETTINGS=file] [EMPTY_CONFIG=1] tools/nested-test.sh NAME BODY_FILE [SHELL_DIR]
#   NAME          results go to build/test/NAME: config/, shots/, hyprland.out
#   BODY_FILE     a bash file sourced once the shell answers; it can use
#                   q ARGS     the nested shell's IPC, as in `q panel open sound`
#                   W ARGS     wtype, to type or press keys, as in `W -k Escape`
#                   is WHAT EXPECTED COMMAND…  a check: COMMAND succeeds and prints EXPECTED, now or within 5 s, as
#                              in `is "Escape closes it" "" q panel current`; otherwise it says what it got
#                   nothing WHAT COMMAND…  a check that COMMAND prints nothing, read once, for notes emptied as
#                              they are read (`opened`, `power`, `openmeteo asked`), where `is` would read them
#                              again and find them empty: `sleep 1; nothing "no restart" power`
#                   relaunch [NAME=VALUE…]  ends the shell and starts it again, with what it saved, and with these
#                              in its environment, such as a PATH with a stand-in of the test's own first
#                   T R SH     the result folder, the repository, the shell folder
#                   TPID       the nested Hyprland's process
#                 screenshots: `grim "$T/shots/name.png"`, run inside the body
#                 what it always needs of the variables below stands in it, each on a line of its own, files from
#                 the repository's folder: `# with: HOOKS=notes restart`
#   SHELL_DIR     another copy of the shell, the repository's by default
#   SETTINGS      a settings.json to start with, such as ~/.config/hyprdora/settings.json
#   STATE         a state folder to start with, such as an earlier test's build/test/NAME/state
#   DATA          a data folder to start with, such as an earlier test's build/test/NAME/data
#   EMPTY_CONFIG  start without the config folders, as on a new account
#   KEYRING       a gnome-keyring of its own, empty and unlocked, its password "test"; in the body `keyring lock`, `keyring stop` and `keyring start`, which
#                 also unlocks it again. No prompt can show, so an unlock the shell asks for fails, until
#                 `keyring prompter` lets the real one show in the nested session; then `keyring answer TEXT`
#                 types a password of small letters and digits into it, wherever the keyboard is, and `keyring cancel` closes it
#                 `keyring refuse draft|note|lookup` fails the next write of a note's draft or text, or the
#                 next read, after a second, as a prompt cancelled (tools/test-bin/secret-tool).
#                 For anything that reads or writes the keyring, and for what is on the screen while it asks: a panel
#                 can cover the prompt or take its keys, which `hyprctl -j activewindow` shows
#   HOOKS         names in tools/test-hooks, such as notes or "notes restart": the shell runs from a copy in build/test/NAME/shell
#                 with IPC of its own for the test, to drive what has no IPC and cannot be clicked. Each file
#                 there, PATH.qml.in, goes into the copy's PATH.qml before its last brace, its imports on top. Another
#                 part of the shell gets a folder of its own; no function is named show, which `qs ipc` takes for its own.
#                 With notes, `q notes make TEXT true` (true for a secret one, with KEYRING), `q notes list` and
#                 `q notes held`; with the notes open (`q panel calendar notes`) `q notesview open ID`, `unveil`,
#                 `type TEXT`, `copy`, `hide`, `save` and `state`
#                 With restart, `q restarttest ask` asks for the shell's own restart, and `restarted` in the
#                 body says yes or no, then forgets it; the real service is never restarted
#                 (tools/test-bin/systemctl)
#                 With launcher, a home folder of its own, $T/home, empty, for the files the launcher finds, made in
#                 the body with `touch "$HOME/name"`; `recent PATH` adds a file to the recently used ones.
#                 `q launchertest rows TEXT` prints the rows for a text, `q launchertest files` how many files were
#                 found, `q launchertest drop` and `load` forget them and list them again; with the launcher open
#                 `q launcherlist selected` says which row Enter would run
#                 With settings, the settings menu open, `q settingsmenu names` lists the categories and
#                 `q settingsmenu shown` says which one's settings are on the screen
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
#                 It needs SETTINGS with {"location": true, "automaticTimezone": true}, or a weather place
#   SCREENS       screens and a light sensor of the test's own (tools/test-screens), for the brightness, dimming
#                 when idle and the automatic brightness, which then run as in a real session; locking and
#                 suspending are still only logged. The laptop's screen is a backlight at half. In the body
#                   screen plug NAME [LEVEL]  connects a monitor, such as DP-7, each with a number of its own,
#                                             with its brightness, 0 to 100; without LEVEL as it was
#                   screen unplug NAME        disconnects it; plug eDP-1 for the automatic brightness
#                   screen deaf NAME          it stays connected but stops answering, until plugged
#                   screen level NAME         prints the brightness the monitor has
#                   light LUX                 changes the light, 300 at first; the level moves 2 s later
#                 What the shell makes of it: `q brightness describe`, `q idle describe`.
#                 It needs SETTINGS for a short time before dimming: {"idle": {"dim": 3, "ac": {"dim": 3}}};
#                 `W -k Shift_L` brings the user back
#   UPOWER        a laptop's battery of the test's own (tools/test-upower.py): UPower on the test's system bus,
#                 at 85% and charging, with a charge limit at 50 and 90 that is off. In the body
#                   battery state STATE         charging, discharging, full or pending
#                   battery level PERCENT       the charge, such as 90
#                   battery mains true|false    mains power plugged in or out
#                   battery limit [true|false]  whether the charge limit is on; with a value, turns it on or off
#                                               as another program would, which the shell reads when its panel opens
#                 What the shell makes of it: `q power describe`. Without UPOWER it finds no battery
#   LAYOUT        the display layout can be changed: the shell does not count the nested session's own window,
#                 WAYLAND-1, as a monitor, and HYPRDORA-TEST is not put back at every reload. A laptop's screen
#                 is `hyprctl output create headless eDP-1` in the body, its lid `q displays lid true`; the
#                 result is in `q displays describe`
#   TIMEOUT       seconds until the nested Hyprland is ended, 120 at first; a test that runs into it says so
#   In the body, `power` prints the restarts, power offs and suspends the shell asked for since the last time, one
#   a line: tools/test-bin/systemctl notes them and does nothing. `opened` prints, the same way, the files and
#   addresses the shell would open ("open PATH") or show in their folder ("show URI"), which tools/test-bin/xdg-open
#   and busctl only note. Text copied in the test goes into a clipboard history of
#   its own, as in a real session, which the shell and the body's cliphist read.
# It exits with 1 when a check failed, the shell logged an error, the body has a command that does not exist or
# ended early, or anything did not start; its last line says how many checks were made. Tests that are kept are in
# tests/integration, run by tools/run-tests.py.
# Everything, the body too, runs in a sandbox (bwrap) the computer cannot be reached from: no system bus, so no
# logind, NetworkManager, BlueZ or UDisks; none of the session's sockets, so not its Hyprland, shell, sound,
# keyring or D-Bus; no processes but the test's own, no network, no devices but the graphics card, and every file
# read-only but the result folder and a /tmp of its own. The folder of BODY_FILE can be read there. The session and
# system buses are the test's own and empty, the nested shell the notification server. What needs sound, a network or
# a device is tried in a test machine instead (tools/vm.sh).
# The nested window opens on workspace 10, out of sight, by a window rule that lasts as long as the test; it draws on a
# headless output, HYPRDORA-TEST, 1440x900, which screenshots show.
set -u
[ -n "${1:-}" ] && [ -f "${2:-}" ] || { sed -n '3,4p' "$0"; exit 2; }
[[ "$1" =~ ^[A-Za-z0-9_-][A-Za-z0-9._-]*$ ]] || { echo "NAME takes letters, digits and . _ -" >&2; exit 2; }
R=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=tools/confine.sh
. "$R/tools/confine.sh"
BODY_FILE=$(realpath "$2")
SH=$(realpath "${3:-$R/shell}")
T=$R/build/test/$1
RUNTIME=/run/user/$(id -u)

# Stops when a path the test is given or its result folder leads elsewhere, or no longer where it did at first.
need_paths() {
    local name
    need_ours "$BODY_FILE" "$SH"
    for name in "$BODY_FILE" "$SH"; do
        [ "$(realpath -e -- "$name")" = "$name" ] || { echo "$name leads elsewhere by now" >&2; exit 2; }
    done
    need_no_link "build/test/${T##*/}"
    for name in SETTINGS STATE DATA; do
        [ -z "${!name:-}" ] || need_ours "${!name}"
    done
}

# The computer's side: the result folder, what the test starts with, the window rule, then the sandbox.
outside() {
    # First of all, as bash prints the lines it cannot read.
    need_paths
    bash -n "$BODY_FILE" || exit 1
    local line name hidden
    while IFS= read -r line; do
        case $line in
        SETTINGS=* | STATE=* | DATA=*) export "${line%%=*}=$R/${line#*=}" ;;
        EMPTY_CONFIG=* | KEYRING=* | HOOKS=* | OPENMETEO=* | SCREENS=* | UPOWER=* | LAYOUT=* | TIMEOUT=*) export "${line?}" ;;
        *) echo "$BODY_FILE: no variable for \"with: $line\"" >&2; exit 1 ;;
        esac
    done < <(sed -n 's/^# with: //p' "$BODY_FILE")
    need_numbers TIMEOUT
    need_paths
    command -v bwrap >/dev/null || { echo "bwrap is missing: run make deps-test" >&2; exit 1; }
    # One test at a time: they share the window rule below, and the first to end would turn it off for the others,
    # whose windows would then show on the screen. Held until this script ends.
    local lock
    exec {lock}>"$RUNTIME/hyprdora-nested-test.lock" || exit 1
    flock -n "$lock" || { echo "waiting for another nested test to end" >&2; flock "$lock"; }
    # Again, as they may have changed during the wait.
    need_paths
    rm -rf "$T"
    mkdir -p "$T/config/hypr" "$T/config/hyprdora" "$T/shots" "$T/cache"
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
    if [ "$SH" != "$R/shell" ]; then cp -r "$SH" "$T/shell"; fi

    # Where make deps-test has not installed wtype, it is unpacked into build/.
    if ! command -v wtype >/dev/null && [ ! -x "$R/build/wtype/usr/bin/wtype" ]; then
        # In a new folder, where no link or other package waits.
        need_no_link build/wtype/usr/bin/wtype
        (unpacked=$(mktemp -d) && trap 'rm -rf "$unpacked"' EXIT && cd "$unpacked" && dnf -q download wtype >/dev/null 2>&1 &&
            rpm2cpio wtype-*.rpm | cpio -idm --quiet --no-absolute-filenames && install -D usr/bin/wtype "$R/build/wtype/usr/bin/wtype")
        [ -x "$R/build/wtype/usr/bin/wtype" ] || { echo "wtype is missing: run make deps-test" >&2; exit 1; }
    fi

    # The nested window opens on workspace 10 of the running session without taking the view or the focus, so a
    # test does not get in the way of work there; the rule is turned off when the test ends.
    # The running session by its Wayland socket: HYPRLAND_INSTANCE_SIGNATURE may be left from an earlier login,
    # as in a terminal that outlived it, and the rule would then go nowhere and the window show on screen.
    outer=$(instances | awk -v socket="${WAYLAND_DISPLAY:-}" '$2 == socket { print $1; exit }')
    [ -n "$outer" ] || { echo "no running Hyprland on WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-}"; exit 1; }
    export HYPRLAND_INSTANCE_SIGNATURE=$outer
    hyprctl eval 'HyprDoraNestedTest = hl.window_rule({ name = "hyprdora-nested-test", match = { class = "^(aquamarine)$" }, workspace = "10 silent" })' >/dev/null
    trap 'hyprctl eval "HyprDoraNestedTest:set_enabled(false)" >/dev/null 2>&1' EXIT

    local args=(--ro-bind / / --dev /dev --proc /proc --tmpfs /tmp --tmpfs /run
        --ro-bind-try /run/udev /run/udev --perms 0700 --dir "$RUNTIME"
        --unshare-pid --unshare-net --unshare-ipc --die-with-parent --new-session --clearenv)
    hide_home
    args+=("${hidden[@]}")
    # The graphics card for drawing alone, not the screens; without one, the virtual screen, which no one sees.
    local screen
    if screen=$(virtual_screen); then
        args+=(--dev-bind "$screen" "$screen")
    else
        for name in /dev/dri/renderD*; do args+=(--dev-bind "$name" "$name"); done
    fi
    # Only what a test needs to know, so no variable leads to the session.
    for name in HOME USER LOGNAME LANG LC_ALL LC_TIME PATH TIMEOUT HOOKS KEYRING OPENMETEO SCREENS UPOWER LAYOUT; do
        [ -z "${!name:-}" ] || args+=(--setenv "$name" "${!name}")
    done
    args+=(--setenv XDG_RUNTIME_DIR "$RUNTIME" --setenv XDG_SESSION_TYPE wayland --setenv XDG_CURRENT_DESKTOP Hyprland
        --setenv NESTED_SANDBOX 1)
    # A body in /tmp itself goes in alone, as the rest of /tmp is the session's.
    case $BODY_FILE in
    /tmp/*/*) args+=(--ro-bind "$(dirname "$BODY_FILE")" "$(dirname "$BODY_FILE")") ;;
    /tmp/*) args+=(--ro-bind "$BODY_FILE" "$BODY_FILE") ;;
    esac
    # Sockets can be connected to even where files are read-only: those of test machines.
    [ ! -d "$R/build/vm" ] || args+=(--tmpfs "$R/build/vm")
    args+=(--bind "$T" "$T")
    [ ! -d "$T/shell" ] || SH=$T/shell
    # Hyprland needs a window to run in. It gets one open connection to the session rather than its socket,
    # which nothing in the sandbox could then connect to again. A body that hangs is ended a little after Hyprland.
    # In the foreground, so Ctrl+C reaches it.
    timeout --foreground $((${TIMEOUT:-120} + 30)) python3 -I - "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" bwrap "${args[@]}" -- "$R/tools/nested-test.sh" "${T##*/}" "$BODY_FILE" "$SH" <<'PY'
import os, socket, sys
window = socket.socket(socket.AF_UNIX)
window.connect(sys.argv[1])
os.set_inheritable(window.fileno(), True)
# Nothing else the caller has open goes along.
os.closerange(3, window.fileno())
os.closerange(window.fileno() + 1, 65536)
os.dup2(os.open(os.devnull, os.O_RDONLY), 0)
os.execvp(sys.argv[2], [*sys.argv[2:-4], "/usr/bin/env", f"NESTED_WINDOW={window.fileno()}", *sys.argv[-4:]])
PY
    local status=$?
    [ "$status" -ne 124 ] || echo "the test hung and was ended; see TIMEOUT"
    return "$status"
}
instances() { hyprctl instances -j | python3 -I -c 'import json, sys; [print(i["instance"], i["wl_socket"]) for i in json.load(sys.stdin)]'; }

if [ -z "${NESTED_SANDBOX:-}" ]; then
    outside
    exit
fi
# Not taken on trust: started with the variable set by hand, it would run on the computer itself.
if [ -e /run/systemd/system ] || [ -e /run/dbus/system_bus_socket ] || [ -w "$R/tools" ]; then
    echo "not in the test's sandbox" >&2
    exit 1
fi
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
    DBUS_SYSTEM_BUS_ADDRESS=$(dbus-daemon --config-file="$R/tools/test-bus.conf" --fork --print-address) || exit 1
    export DBUS_SYSTEM_BUS_ADDRESS
    exec dbus-run-session --config-file="$R/tools/test-bus.conf" -- "$0" "$@"
fi

# The shell's copy in the result folder, which a test can change.
own_shell() {
    [ "$SH" = "$T/shell" ] || cp -r "$SH" "$T/shell"
    SH=$T/shell
}

if [ -n "${HOOKS:-}" ]; then
    own_shell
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

# The launcher's files come from a home folder of the test's own.
if [[ " ${HOOKS:-} " == *" launcher "* ]]; then
    export HOME=$T/home
    mkdir -p "$HOME"
fi
recent() {
    local list=$T/data/recently-used.xbel uri mime
    # The path quoted as a URI, and the type by its name, as the files a test makes are empty.
    read -r uri mime < <(python3 -I -c 'import mimetypes, sys, urllib.parse
print(urllib.parse.quote(sys.argv[1]), mimetypes.guess_type(sys.argv[1])[0] or "application/octet-stream")' "$1")
    [ -s "$list" ] || printf '<?xml version="1.0" encoding="UTF-8"?>\n<xbel version="1.0" xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">\n</xbel>\n' >"$list"
    sed -i "\#</xbel>#i <bookmark href=\"file://$uri\" added=\"$(date -u +%FT%TZ)\" modified=\"$(date -u +%FT%TZ)\" visited=\"$(date -u +%FT%TZ)\"><info><metadata owner=\"http://freedesktop.org\"><mime:mime-type type=\"$mime\"/></metadata></info></bookmark>" "$list"
}

# Changes a line of the shell's copy for the test: FILE PATTERN TEXT, for sed. Each has to find its line, or the
# test would reach the real thing.
replace() {
    own_shell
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
    # The server is in the sandbox, where the shell finds no network.
    replace services/Network.qml 'property bool online: .*' 'property bool online: true'
fi
upower_pid=""
if [ -n "${UPOWER:-}" ]; then
    python3 -I "$R/tools/test-upower.py" >"$T/upower.out" 2>&1 &
    upower_pid=$!
    for _ in $(seq 1 40); do
        grep -q ready "$T/upower.out" && break
        sleep 0.1
    done
    grep -q ready "$T/upower.out" || { echo "the test's UPower did not start:"; cat "$T/upower.out"; exit 1; }
fi
battery() {
    local test=(busctl call org.freedesktop.UPower /org/freedesktop/UPower/devices/battery_BAT0 org.hyprdora.Test)
    case $1 in
    state)
        local -A states=([charging]=1 [discharging]=2 [full]=4 [pending]=5)
        "${test[@]}" Set sv State u "${states[$2]}"
        ;;
    level) "${test[@]}" Set sv Percentage d "$2" ;;
    mains) "${test[@]}" Mains b "$2" ;;
    limit)
        [ -z "${2:-}" ] || { busctl call org.freedesktop.UPower /org/freedesktop/UPower/devices/battery_BAT0 org.freedesktop.UPower.Device EnableChargeThreshold b "$2"; return; }
        busctl get-property org.freedesktop.UPower /org/freedesktop/UPower/devices/battery_BAT0 org.freedesktop.UPower.Device ChargeThresholdEnabled ;;
    esac
}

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

finished=""
ending() {
    local status=$?
    [ -z "$openmeteo_pid" ] || kill "$openmeteo_pid" 2>/dev/null
    [ -z "$upower_pid" ] || kill "$upower_pid" 2>/dev/null
    [ -z "$prompter_pid" ] || kill "$prompter_pid" 2>/dev/null
    keyring stop
    # An exit in the body is not a test that passed.
    if [ -z "$finished" ] && [ "$status" -eq 0 ]; then
        echo "the body ended before its last line"
        status=1
    fi
    exit "$status"
}
trap ending EXIT

if [ -n "${KEYRING:-}" ]; then
    keyring start || exit 1
    export KEYRING_REFUSE=$T/keyring-refuse
fi
export NESTED_RESTARTED=$T/restarted NESTED_POWER=$T/power NESTED_OPENED=$T/opened PATH=$R/tools/test-bin:$PATH
# The clipboard history the session's cliphist keeps, as hypr/env.lua sets it.
export CLIPHIST_DB_PATH=$XDG_RUNTIME_DIR/cliphist/db
[ -z "${SCREENS:-}" ] || PATH=$R/tools/test-screens:$PATH
restarted() { if rm "$NESTED_RESTARTED" 2>/dev/null; then echo yes; else echo no; fi; }

touch "$NESTED_POWER" "$NESTED_OPENED"
power() { take "$NESTED_POWER"; }
opened() { take "$NESTED_OPENED"; }

cd "$R" || exit 1
WAYLAND_SOCKET=$NESTED_WINDOW HYPRLAND_NO_SD_VARS=1 HYPRLAND_NO_SD_TARGET=1 HYPRLAND_NO_SD_NOTIFY=1 \
    XDG_CONFIG_HOME=$T/config XDG_STATE_HOME=$T/state XDG_DATA_HOME=$T/data XDG_CACHE_HOME=$T/cache HYPRDORA_SHELL=$SH timeout "${TIMEOUT:-120}" Hyprland --config "$R/hypr/init.lua" >"$T/hyprland.out" 2>&1 &
# shellcheck disable=SC2034 # used by test bodies
TPID=$!
exec {NESTED_WINDOW}>&-
nested=""
for _ in $(seq 1 40); do
    nested=$(instances 2>/dev/null | head -1)
    [ -n "$nested" ] && break
    sleep 0.25
done
[ -n "$nested" ] || { echo "the nested Hyprland did not start; see $T/hyprland.out"; exit 1; }
read -r sig socket <<<"$nested"
export HYPRLAND_INSTANCE_SIGNATURE=$sig WAYLAND_DISPLAY=$socket
hyprctl output create headless HYPRDORA-TEST >/dev/null
hyprctl dispatch 'hl.dsp.focus({ workspace = 1 })' >/dev/null
# As in a real session; hypr/autostart.lua leaves it out of a nested one, as make dev's would write to the real history.
wl-paste --type text --watch cliphist store >>"$T/hyprland.out" 2>&1 &

# The shell's IPC. A call it could not make, which qs prints but counts as a success, fails.
q() {
    local answer status
    answer=$(XDG_CONFIG_HOME=$T/config qs -p "$SH" ipc call "$@")
    status=$?
    [ -z "$answer" ] || printf '%s\n' "$answer"
    case $answer in
    "Target not found." | "Function not found." | "Too few arguments provided"* | "Too many arguments provided"*) return 1 ;;
    esac
    return "$status"
}
shell_answers() {
    for _ in $(seq 1 40); do
        q panel current >/dev/null 2>&1 && sleep 1 && return
        sleep 0.25
    done
    echo "the shell did not answer; see $T/hyprland.out"
    return 1
}
# Fails the test for errors in the running shell's log. There is no sound and no network in the sandbox, which it reports.
shell_errors() {
    local errors
    errors=$(XDG_CONFIG_HOME=$T/config qs -p "$SH" log 2>/dev/null | grep -E 'ERROR|TypeError|ReferenceError' |
        grep -vE 'quickshell\.(service\.pipewire|network)' | head -5)
    [ -z "$errors" ] || failed "the shell's log has errors:
$errors"
}
relaunch() {
    local pid environment
    pid=$(XDG_CONFIG_HOME=$T/config qs -p "$SH" list | sed -n 's/^ *Process ID: //p')
    [[ "$pid" =~ ^[0-9]+$ ]] || { echo "not one shell to end: \"$pid\""; exit 1; }
    # Each start has a log of its own.
    shell_errors
    # As Hyprland gave it to the shell.
    mapfile -d '' environment <"/proc/$pid/environ"
    kill "$pid"
    for _ in $(seq 1 40); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.25
    done
    ! kill -0 "$pid" 2>/dev/null || { echo "the shell did not end"; exit 1; }
    env -i "${environment[@]}" "$@" "$R/configs/systemd/shell-start.sh" -p "$SH" >>"$T/hyprland.out" 2>&1 &
    shell_answers || exit 1
}
shell_answers || exit 1

W() { if command -v wtype >/dev/null; then command wtype "$@"; else "$R/build/wtype/usr/bin/wtype" "$@"; fi; }

# Kept in files, as a check or a missing command may be in a subshell.
: >"$T/checks"
: >"$T/failed"
failed() { echo "FAIL $1" | tee -a "$T/failed"; }
is() {
    local what=$1 expected=$2 got status deadline=$((SECONDS + 5))
    shift 2
    echo "$what" >>"$T/checks"
    while true; do
        got=$("$@" 2>&1)
        status=$?
        [ "$status" -eq 0 ] && [ "$got" = "$expected" ] && return
        [ "$SECONDS" -lt "$deadline" ] || break
        sleep 0.1
    done
    failed "$what: expected \"$expected\", got \"$got\"$([ "$status" -eq 0 ] || echo ", exit status $status")"
    return 1
}
nothing() {
    local what=$1 got status
    shift
    got=$("$@" 2>&1)
    status=$?
    if [ "$status" -ne 0 ]; then
        echo "$what" >>"$T/checks"
        failed "$what: got \"$got\", exit status $status"
        return 1
    fi
    is "$what" "" printf %s "$got"
}
command_not_found_handle() {
    failed "no command $1" >&2
    return 127
}

# shellcheck source=/dev/null
. "$BODY_FILE"
finished=1

kill -0 "$TPID" 2>/dev/null || failed "the nested Hyprland ended before the test did, after ${TIMEOUT:-120} s at most; see TIMEOUT"

shell_errors
hyprctl dispatch 'hl.dsp.exit()' >/dev/null 2>&1
echo "$(wc -l <"$T/checks") checks"
[ ! -s "$T/failed" ]
