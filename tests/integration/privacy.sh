# shellcheck shell=bash
# with: HOOKS=settings launcher
# with: SETTINGS=tests/integration/settings.json
# The privacy settings: the location is turned on there alone, and what uses it keeps its own setting while it is
# off; the applications' permissions are a page of theirs; and the list of recent files goes once it is off.

# A flatpak of the test's own: two applications that asked for the location, and one that did not.
mkdir "$T/bin"
printf 'EXACT,5' >"$T/maps"
cat >"$T/bin/flatpak" <<STAND_IN
#!/bin/bash
case "\$1 \$2" in
"list --app") printf 'org.test.Maps\tTest maps\norg.test.Quiet\tTest quiet\norg.test.Sky\tTest sky\n' ;;
"permissions location") printf 'location\tlocation\torg.test.Maps\t%s\nlocation\tlocation\torg.test.Sky\tNONE,5\n' "\$(cat "$T/maps")" ;;
"permission-set location") [ "\$4" != org.test.Maps ] || printf '%s,%s' "\$5" "\$6" >"$T/maps" ;;
esac
STAND_IN
# What the portal is told of the location and the time zone, where a location that is on takes a second to arrive.
cat >"$T/bin/busctl" <<STAND_IN
#!/bin/bash
[ "\${6:-}" = Configure ] || exec "$R/tools/test-bin/busctl" "\$@"
[ "\$8" = false ] || sleep 1
echo "\$8 \$9" >>"$T/told"
STAND_IN
chmod +x "$T/bin/flatpak" "$T/bin/busctl"
relaunch "PATH=$T/bin:$PATH" GSETTINGS_BACKEND=keyfile

setting() { jq -c ".$1" "$T/config/hyprdora/settings.json"; }
row() { q settingsmenu settings | grep -F "$1"; }
users() { q settingsmenu settings | grep -E '^(Automatic time zone|Test )'; }
files() { q launchertest rows / | cut -d' ' -f1,2; }

q panel settings dateTime
is "with the location off, the time zone's switch is dimmed" "Automatic time zone: off paused" row "Automatic time zone"
q settingsmenu use "Automatic time zone"
is "it is turned on all the same" "Automatic time zone: on paused" row "Automatic time zone"
is "and saved" true setting automaticTimezone
is "the location stays off" null setting location
q settingsmenu use "Go to the location settings"
is "the link leads to the privacy settings" "privacy shown" q settingsmenu shown

is "the location is off there" "Location: off" row "Location:"
q settingsmenu use "What uses the location"
is "what uses it is dimmed, each with its own setting" "Automatic time zone: on paused
Test maps: on paused
Test sky: off paused" row paused
q settingsmenu use "Location"
is "the location is turned on" true setting location
is "and what uses it with it" "Automatic time zone: on
Test maps: on
Test sky: off" users
q settingsmenu use "Test maps"
is "an application is refused the location there" "Test maps: off" row "Test maps"
is "in the portal's store" "NONE,5" cat "$T/maps"
q settingsmenu use "Location"
is "the location is turned off" null setting location
is "the time zone keeps its setting" true setting automaticTimezone
q settingsmenu use "Location"
q settingsmenu use "Location"
sleep 2.5
is "on and off again at once, the portal is told last that it is off" "false false" tail -n 1 "$T/told"
q settingsmenu use "Automatic time zone"
is "which can be turned off there" "Automatic time zone: off paused" row "Automatic time zone"

q settingsmenu use "Notifications"
is "pop-ups on a shared screen are the one setting" false setting privateNotifications
q panel settings notifications
is "in the notifications' settings too" "Hide when screen sharing: off" row "Hide when"

q panel settings autostart
q settingsmenu use "App permissions"
is "the startup applications lead to the permissions" "App permissions
Test maps
Test quiet
Test sky" q settingsmenu settings
is "which are a page of the privacy settings" "privacy shown" q settingsmenu shown
q settingsmenu use "Test maps"
q settingsmenu use "Go to the location settings"
is "an application's location leads to the switch that is off" "Location: off" row "Location:"
q settingsmenu use "App permissions"
q settingsmenu press "Privacy"
is "a click on the category leaves the page" "Location: off" row "Location:"
q settingsmenu use "App permissions"
q panel settings privacy
is "opened anew, those show themselves" "Location: off" row "Location:"
W "app permissions"
W -k Return
is "the search finds the page" "Test quiet" row "Test quiet"

touch "$HOME/zqrecent.txt"
recent "$HOME/zqrecent.txt"
list() { find "$T/data" -name recently-used.xbel -printf '%f\n'; }
q panel settings privacy
is "the list of recent files is on" "Recently used files: on" row "Recently used"
q settingsmenu use "Recently used files"
is "a development shell shows it off" "Recently used files: off" row "Recently used"
sleep 1
is "but leaves the session's list alone" recently-used.xbel list
q settingsmenu use "Recently used files"
relaunch HYPRDORA_SHELL=
q panel launcher apps
sleep 1
is "a recent file is found" "file zqrecent.txt" files
q panel settings privacy
is "the list is on" "Recently used files: on" row "Recently used"
q settingsmenu use "Recently used files"
is "turned off, the list is removed" "" list
remembered() { XDG_CONFIG_HOME=$T/config GSETTINGS_BACKEND=keyfile gsettings get org.gnome.desktop.privacy remember-recent-files; }
is "and applications are told to keep none" false remembered
recent "$HOME/zqrecent.txt"
q panel launcher apps
sleep 1
is "one that does not listen shows nothing" "" files
relaunch
is "its list is removed at the next start" "" list
q panel settings privacy
is "the list is still off" "Recently used files: off" row "Recently used"
q settingsmenu use "Recently used files"
is "turned on again, applications are told so" true remembered
q panel launcher apps
sleep 1
is "and the old files stay forgotten" "" files
