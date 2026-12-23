#!/bin/bash
# Runs a command in a Hyprland session of its own on a machine without a graphics card, a screen or a login, for
# tools/nested-test.sh to open its window in: in CI, or in a test machine without its card.
# Usage: tools/headless-session.sh COMMAND [ARGS]
#   Run as root, in the repository. COMMAND runs as the repository's owner, who gets an account where there is none, as in
#   a container; its exit code is this script's. Hyprland's output goes to build/test/headless-session.out.
# It draws on the kernel's virtual screen, loaded before (modprobe vkms), and refuses a computer with a graphics card, so
# it cannot take over the screen someone works at.
set -u
[ -n "${1:-}" ] || { sed -n '4p' "$0"; exit 2; }
[ "$(id -u)" = 0 ] || { echo "run it as root" >&2; exit 2; }
R=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=tools/confine.sh
. "$R/tools/confine.sh"
SCREEN=$(virtual_screen) || { echo "no virtual screen, or a graphics card beside it: see modprobe vkms" >&2; exit 1; }
for name in seatd Hyprland wtype; do
    command -v "$name" >/dev/null || { echo "$name is missing: run make deps-nested" >&2; exit 1; }
done

owner=$(stat -c %u "$R")
[ "$owner" != 0 ] || { echo "the repository belongs to root, as whom Hyprland does not run" >&2; exit 1; }
getent passwd "$owner" >/dev/null || useradd -m -u "$owner" tester || exit 1
IFS=: read -r user _ _ group _ home _ < <(getent passwd "$owner")
runtime=/run/user/$owner
install -d -m 700 -o "$owner" -g "$group" "$runtime"
chown "$owner" "$SCREEN"
# As the owner, with nothing of root's environment.
as_owner=(setpriv --reuid "$owner" --regid "$group" --init-groups env -i HOME="$home" USER="$user" LOGNAME="$user"
    PATH=/usr/local/bin:/usr/bin LANG="${LANG:-C.UTF-8}" XDG_RUNTIME_DIR="$runtime")
"${as_owner[@]}" mkdir -p "$R/build/test" || exit 1

started=()
# One after the other, the last started first, as Hyprland needs seatd to end; one that takes over 5 s is cut off.
ending() {
    local pid
    for pid in "${started[@]}"; do
        kill "$pid" 2>/dev/null
        for _ in $(seq 1 20); do kill -0 "$pid" 2>/dev/null || break; sleep 0.25; done
        kill -9 "$pid" 2>/dev/null
    done
    wait
}
trap ending EXIT
# Not bound to a console, which a container has none of.
SEATD_VTBOUND=0 seatd -l error -u "$user" &
started+=($!)
for _ in $(seq 1 40); do [ -S /run/seatd.sock ] && break; sleep 0.25; done
# shellcheck disable=SC2016
"${as_owner[@]}" LIBSEAT_BACKEND=seatd bash -c 'exec Hyprland --config "$1" >"$2" 2>&1' session \
    "$R/tools/headless-session.lua" "$R/build/test/headless-session.out" </dev/null &
session=$!
started=("$session" "${started[@]}")
socket=""
for _ in $(seq 1 80); do
    socket=$("${as_owner[@]}" hyprctl instances -j 2>/dev/null | python3 -I -c 'import json, sys; print(json.load(sys.stdin)[0]["wl_socket"])' 2>/dev/null)
    [ -z "$socket" ] || break
    kill -0 "$session" 2>/dev/null || break
    sleep 0.25
done
# Read as the owner, who could have put a link to a file of root's there.
[ -n "$socket" ] || { echo "Hyprland did not start:" >&2; "${as_owner[@]}" tail -20 "$R/build/test/headless-session.out" >&2; exit 1; }
# A keyboard for as long as the session, an hour at most, as a container sees none. Without one, the nested session's
# comes only with each key a test types, too late for the shell to take that key.
"${as_owner[@]}" WAYLAND_DISPLAY="$socket" wtype -s 3600000 &
started=($! "${started[@]}")
cd "$R" || exit 1
"${as_owner[@]}" WAYLAND_DISPLAY="$socket" "$@"
