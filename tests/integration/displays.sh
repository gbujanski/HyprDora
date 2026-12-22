# shellcheck shell=bash
# with: LAYOUT=1
# The display modes, their confirmation, what is saved, and the laptop's lid, with a laptop's screen and a monitor.

laptop=eDP-1
monitor=HYPRDORA-TEST
# Where Hyprland has the two screens, whatever the shell says.
screens() {
    hyprctl -j monitors all | jq -r --arg laptop "$laptop" --arg monitor "$monitor" '
        def place(name): map(select(.name == name))[0]
            | if . == null then "gone" elif .disabled then "off" elif .mirrorOf != "none" then "mirror"
              else "\(.x)x\(.y)" end;
        "laptop \(place($laptop)), monitor \(place($monitor))"'
}
# The same from the monitor rules it reads.
layout() {
    local rules name rule place places=()
    rules=$(cat)
    for name in "$laptop" "$monitor"; do
        rule=$(grep "output = \"$name\"" <<<"$rules")
        case $rule in
        "") place=gone ;;
        *"disabled = true"*) place=off ;;
        *'mirror = "'[!\"]*) place=mirror ;;
        *) place=$(sed -E 's/.*position = "([^"]*)".*/\1/' <<<"$rule") ;;
        esac
        places+=("$place")
    done
    echo "laptop ${places[0]}, monitor ${places[1]}"
}
# What the next session starts with.
saved() { layout <"$T/config/hypr/monitors.lua"; }
describe() { q displays describe | jq -r "$1"; }
# The screens once nothing waits and the shell has read them as they are: a change made before would start from the old
# ones.
settled() { [ "$(describe .pending)" = false ] && [ "$(describe '.rules[]' | layout)" = "$(screens)" ] && screens; }

hyprctl output create headless "$laptop" >/dev/null
is "a screen connected is beside the monitor" "laptop 1440x0, monitor 0x0" settled
is "the monitor is the main screen" "$monitor" describe .mainScreen

q displays preset internal
is "the laptop's screen alone" "laptop 0x0, monitor off" screens
is "it waits to be confirmed" true describe .pending
is "nothing is saved before that" "laptop gone, monitor 0x0" saved
q displays keep
is "kept, it is saved" "laptop 0x0, monitor off" saved
is "and stays" "laptop 0x0, monitor off" settled

q displays preset extend
is "extended, the monitor is beside the laptop" "laptop 0x0, monitor 960x0" screens
sleep 1
W -k Return
is "Enter keeps it" "laptop 0x0, monitor 960x0" saved
is "and it stays too" "laptop 0x0, monitor 960x0" settled

q displays preset mirror
is "the monitor mirrors the laptop" "laptop 0x0, monitor mirror" screens
sleep 1
W -k Escape
is "Escape brings the layout back" "laptop 0x0, monitor 960x0" settled

q displays preset external
is "the monitor alone" "laptop off, monitor 0x0" screens
q displays keep
is "kept, it stays" "laptop off, monitor 0x0" settled
is "but the next session starts with the laptop's screen" "laptop 0x0, monitor 960x0" saved
hyprctl reload >/dev/null
is "a reload of the configuration leaves the laptop's screen off" "laptop off, monitor 960x0" settled
hyprctl output remove "$monitor" >/dev/null
is "without the monitor the laptop's screen is on" "laptop 0x0, monitor gone" settled
hyprctl output create headless "$monitor" >/dev/null
is "with it again, off" "laptop off, monitor 960x0" settled
q displays preset extend
is "extending brings back the arrangement" "laptop 0x0, monitor 960x0" screens
q displays keep
is "which stays" "laptop 0x0, monitor 960x0" settled

q displays lid true
is "the lid closed turns the laptop's screen off" "laptop off, monitor 960x0" settled
hyprctl output remove "$monitor" >/dev/null
is "unless it is the only screen" "laptop 0x0, monitor gone" settled
hyprctl output create headless "$monitor" >/dev/null
is "the monitor back turns it off again" "laptop off, monitor 960x0" settled
q displays lid false
is "the lid opened turns it on" "laptop 0x0, monitor 960x0" settled

q displays setScale "$monitor" 1.5
q displays place "$monitor" 0 -700
is "an arrangement is not applied while it is made" "laptop 0x0, monitor 960x0" screens
q displays apply
is "applied, the monitor is above the laptop" "laptop 0x600, monitor 0x0" screens
is "it waits as well" true describe .pending
# Nobody confirms, as when the new layout cannot be seen; it goes back after 15 s.
sleep 13
is "not confirmed, the layout from before is back" "laptop 0x0, monitor 960x0" settled
is "and is the one saved" "laptop 0x0, monitor 960x0" saved
