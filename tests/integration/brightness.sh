# shellcheck shell=bash
# with: SCREENS=1
# with: SETTINGS=tests/integration/brightness.json
# The brightness follows the light and learns from the user, the keys change the screen in use, and the screens dim
# while the user is away and come back as they were.

backlight() { cat "$SCREENS_DIR/backlight"; }
focus() { hyprctl dispatch "hl.dsp.focus({ monitor = \"$1\" })" >/dev/null; }
focused() { hyprctl -j monitors | jq -r '.[] | select(.focused).name'; }
connected() { q brightness describe | jq -r '.externals | map(.connector) | join(" ")'; }
dimmed() { q idle describe | jq .dim.idle; }

# Nothing dims meanwhile, though no key is pressed for longer than the time to dim.
q idle setPaused true
screen plug eDP-1
screen plug DP-7 80
is "the monitor is found" DP-7 connected
# The light has to last for 2 s, and a darker screen takes 3 more.
sleep 2
is "the screen goes to the level for the light" 402 backlight
light 5
sleep 2
is "a darker room makes it darker" 45 backlight

focus DP-7
is "the monitor is in use" DP-7 focused
q brightness step 0.05
is "the key changes the monitor in use" 85 screen level DP-7
is "and not the laptop's screen" 45 backlight
focus eDP-1
is "the laptop's screen is in use" eDP-1 focused
q brightness step 0.05
q brightness step 0.05
is "the key changes the laptop's screen" 65 backlight
is "and not the monitor" 85 screen level DP-7

light 300
sleep 2
is "a lighter room makes it lighter" 402 backlight
light 5
sleep 2
is "the dark room has the level the user chose" 65 backlight

is "nothing dimmed" false dimmed
q idle setPaused false
is "away, the user is noticed" true dimmed
is "the laptop's screen dims" 35 backlight
is "the monitor dims" 10 screen level DP-7
W -k Shift_L
is "back, the laptop's screen is as it was" 65 backlight
is "and so is the monitor" 85 screen level DP-7

is "away again" true dimmed
is "the monitor dims again" 10 screen level DP-7
screen unplug DP-7
light 300
is "the monitor is gone" "" connected
W -k Shift_L
is "back, the laptop's screen is right for the light by now" 402 backlight
q idle setPaused true
screen plug DP-7
is "the monitor connected again" DP-7 connected
is "has its level from before it dimmed" 85 screen level DP-7
