# shellcheck shell=bash
# with: SETTINGS=tests/integration/restart.json
# What is chosen stays after the shell ends and starts again, and the rest keeps its default.

# The settings saved, without the note at the top.
saved() { jq -cS 'del(."//")' "$T/config/hyprdora/settings.json"; }
input() { q input describe | jq -c "$1"; }
zoom() { hyprctl -j getoption cursor:zoom_factor | jq ".float | round"; }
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

relaunch
is "the touchpad is still off" false input .touchpadOn
is "the pointer's speed stays" 0.5 input .pointerSpeed
is "a setting not chosen keeps its default" true input .tapToClick
is "the magnifier stays" 3 zoom
is "do not disturb stays on" true silent
is "the start changes nothing in the file" "$chosen" saved

q input setTouchpad true
q accessibility toggleMagnifier
q notifications setDnd false
is "a setting back at its default leaves the file" '{"magnifierFactor":3,"pointerSpeed":0.5}' saved

relaunch
is "the touchpad is on again" true input .touchpadOn
is "the magnifier is off" 1 zoom
is "do not disturb is off" false silent
