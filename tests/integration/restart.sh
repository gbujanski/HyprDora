# shellcheck shell=bash
# with: SETTINGS=tests/integration/restart.json
# What is chosen stays after the shell ends and starts again, and the rest keeps its default.

# The settings saved, without the note at the top.
saved() { jq -cS 'del(."//")' "$T/config/hyprdora/settings.json"; }
input() { q input describe | jq -c "$1"; }
zoom() { hyprctl -j getoption cursor:zoom_factor | jq ".float | round"; }
# The factors the shell gave Hyprland since the last time, in the order Hyprland took them.
zooms() { paste -sd " " "$T/zooms"; }
silent() { q notifications describe | jq .dnd; }

is "a setting from the file applies" 0.5 input .pointerSpeed
is "the touchpad is on by default" true input .touchpadOn

q input setTouchpad false
q accessibility toggleMagnifier
q accessibility stepMagnifier 1
q notifications setDnd true
chosen='{"magnifier":true,"magnifierFactor":3,"pointerSpeed":0.5,"touchpadEnabled":false}'
is "only what was chosen is saved" "$chosen" saved
is "do not disturb is saved" true jq .on "$T/state/hyprdora/dnd.json"

# From here on Hyprland takes a factor of 2 late, so one sent beside it or after it would be overwritten.
mkdir "$T/bin"
cat >"$T/bin/hyprctl" <<'HYPRCTL'
#!/bin/bash
[[ "$*" =~ ^eval.*zoom_factor\ =\ ([0-9.]+) ]] || exec /usr/bin/hyprctl "$@"
[ "${BASH_REMATCH[1]}" != 2 ] || sleep 0.5
/usr/bin/hyprctl "$@"
echo "${BASH_REMATCH[1]}" >>"$NESTED_ZOOMS"
HYPRCTL
chmod +x "$T/bin/hyprctl"
: >"$T/zooms"

relaunch "PATH=$T/bin:$PATH" "NESTED_ZOOMS=$T/zooms"
is "the touchpad is still off" false input .touchpadOn
is "the pointer's speed stays" 0.5 input .pointerSpeed
is "a setting not chosen keeps its default" true input .tapToClick
is "the magnifier stays" 3 zoom
is "the start gives Hyprland only the factor chosen" 3 zooms
is "do not disturb stays on" true silent
is "the start changes nothing in the file" "$chosen" saved

: >"$T/zooms"
q accessibility stepMagnifier -1
q accessibility stepMagnifier 1
is "of two quick steps the last one stays" "2 3" zooms
is "the magnifier is back at its factor" 3 zoom

q input setTouchpad true
q accessibility toggleMagnifier
q notifications setDnd false
is "a setting back at its default leaves the file" '{"magnifierFactor":3,"pointerSpeed":0.5}' saved

relaunch
is "the touchpad is on again" true input .touchpadOn
is "the magnifier is off" 1 zoom
is "do not disturb is off" false silent
