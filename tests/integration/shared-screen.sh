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

# Hyprland's message is part of the picture too, and on a slow computer it still moves when the first capture starts.
hyprctl dismissnotify >/dev/null
sleep 1

# On a slow computer Hyprland can take the box away a frame before the closed window, so the window has to be empty by
# then: it is there for a moment after its last pop-up.
popups() { q notifications describe | jq '.popups | length'; }
notify-send --expire-time=1000 "a private title" "a private text"
is "a pop-up shows" 1 popups
for _ in $(seq 100); do
    [ "$(popups)" != 0 ] || break
    sleep 0.05
done
left=$(layers)
is "its window stays after it, empty" hyprdora-notifications-private echo "$left"
is "and closes" "" layers

capture output
is "a shared monitor has a black box in its place" "black same" echo "$seen"
[ "$seen" = "black same" ] || cat "$T/frames"
capture workspace
is "a shared workspace has nothing" "same" echo "$seen"
[ "$seen" = same ] || cat "$T/frames"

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
