# shellcheck shell=bash
# with: UPOWER=1
# with: SETTINGS=tests/integration/battery.json
# The battery's state, its charge limit, and its warnings: one for each level, until the battery has charged.

power() { q power describe | jq -r ".$1"; }
warned() { q batterywarning describe | jq .warned; }
history() { q notifications describe | jq ".history | length"; }
popups() { q notifications describe | jq -c .popups; }
# The level warned of and how many warnings are on the screen, once they are the ones the shell means to close.
warnings() {
    [ "$(popups)" = "$(q batterywarning describe | jq -c .shown)" ] && echo "$(warned) $(popups | jq length)"
}
panel_windows() { hyprctl layers | grep -c hyprdora-battery || true; }
unplug() { battery mains false && battery state discharging; }
plug() { battery mains true && battery state charging; }

is "the battery is found" 0.85 power level
is "it charges" "Charging" power state
battery state full
is "it is full" "Fully charged" power state

q panel open battery
is "the limit is off" false power chargeLimit.enabled
q panel close
# It reads the limit when it is made, which a panel still fading out is not.
is "the panel is gone" 0 panel_windows
battery limit true
q panel open battery
is "a limit another program turned on is seen when the panel opens" true power chargeLimit.enabled
q panel close
is "a battery full at the limit is held by it" "Charging paused · limit 90%" power state
battery state pending
is "so is one that waits" "Charging paused · limit 90%" power state
battery level 40
is "below the limit's start it charges" "Charging" power state

battery level 30
unplug
is "on battery it discharges" "Discharging" power state
is "with enough left there is no warning" "0 0" warnings
battery level 20
is "a low battery is warned of" "1 1" warnings
low=$(popups)
battery level 21
battery level 19
sleep 1
is "around the level there is no other warning" "$low" popups
battery level 5
is "a nearly empty battery is noticed" 2 warned
# A known fault, in the roadmap: the warning is to take the place of the low one, which is "2 1" from warnings.
is "known fault: its warning leaves the screen" "[]" popups
plug
is "plugged in, the warning goes" "2 0" warnings
unplug
sleep 1
is "plugged in for a moment, it is not warned of again" "2 0" warnings
plug
battery level 50
is "charged, the warnings start over" 0 warned
unplug
q notifications setDnd true
battery level 15
is "a low battery is warned of again, in do not disturb too" "1 1" warnings
is "warnings are not kept in the history" 0 history
