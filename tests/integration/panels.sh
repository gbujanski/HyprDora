# shellcheck shell=bash
# One panel is open at a time: opening another closes it, and Escape closes each or first goes a step back in it.

# The panels whose windows are on the screen, one a line, whatever the shell says is open.
windows() {
    hyprctl layers -j | jq -r --arg names "$panels" '
        [.[].levels[][].namespace | ltrimstr("hyprdora-")] | map(select(IN($names | split(" ")[]))) | sort | .[]'
}

panels="actioncenter battery bluetooth calendar cheatsheet displays drives emoji launcher media notifications"
panels+=" overview sound updates vpn wifi wired"

# The welcome screen of a new account would take the keys.
W -k Escape
is "no panel is open at first" "" windows

for name in $panels; do
    q panel open "$name"
    is "the panel $name opens" "$name" q panel current
    is "$name alone is on the screen" "$name" windows
done
for name in $panels; do
    q panel open "$name"
    is "the panel $name opens again" "$name" windows
    W -k Escape
    is "Escape closes $name" "" q panel current
    is "$name leaves the screen" "" windows
done

for page in wifi bluetooth vpn power; do
    q panel page "$page"
    is "the action center opens on $page" "$page" q panel actionCenterPage
    is "$page is on the screen" actioncenter windows
    W -k Escape
    is "Escape goes back from $page" main q panel actionCenterPage
    W -k Escape
    is "Escape then closes the action center" "" q panel current
done

q panel calendar tasks
is "the calendar opens on a tab" calendar windows
q panel calendar notes
is "another tab keeps it open" calendar q panel current
q panel calendar notes
is "the same tab again closes it" "" windows

q panel toggle sound
is "a panel toggled opens" sound windows
q panel toggle battery
is "another toggled takes its place" battery windows
q panel toggle battery
is "toggled again it closes" "" windows
