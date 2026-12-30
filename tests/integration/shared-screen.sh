# shellcheck shell=bash
# What others see of a notification's pop-up while the screen is shared: a black box on a shared monitor, nothing at
# all on a shared workspace, also while the pop-up comes and goes; and the pop-up itself once the setting is off.

# The part of the screen where pop-ups show, at the top right, under Hyprland's own message about how it was started.
region=(1080 68 320 110)

# Puts into $seen what captures of a monitor or a workspace had there from before a pop-up came until after it went.
# Not run by `is`, which would try again after a pop-up seen for a moment.
capture() {
    local out=$T/captured
    rm -f "$out"
    python3 -I "$R/tests/integration/shared-screen.py" "$1" 3 "${region[@]}" >"$out" 2>>"$T/frames" &
    local capture=$!
    for _ in $(seq 50); do
        grep -q ready "$out" 2>/dev/null && break
        sleep 0.1
    done
    notify-send --expire-time=1500 "a private title" "a private text"
    # A second one makes their window larger, and smaller again.
    sleep 0.6
    notify-send --expire-time=1500 "another title" "another private text"
    wait "$capture"
    seen=$(tail -n +2 "$out")
}
layers() { hyprctl -j layers | jq -r '[.. | .namespace? // empty | select(startswith("hyprdora-notifications"))] | join(" ")'; }

capture output
is "a shared monitor has a black box in its place" "black same" echo "$seen"
capture workspace
is "a shared workspace has nothing" "same" echo "$seen"

jq '.privateNotifications = false' "$T/config/hyprdora/settings.json" >"$T/settings.json"
cp "$T/settings.json" "$T/config/hyprdora/settings.json"
sleep 1
notify-send --expire-time=1500 "a title" "a text"
is "with the setting off the pop-up is not private" hyprdora-notifications layers
is "and goes" "" layers
capture output
is "a shared monitor shows it" "same seen" echo "$seen"
capture workspace
is "and so does a shared workspace" "same seen" echo "$seen"
