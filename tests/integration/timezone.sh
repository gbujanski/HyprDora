# shellcheck shell=bash
# with: OPENMETEO=1
# with: SETTINGS=tests/integration/timezone.json
# The time zone follows the place the portal hands over: only to a real zone, only for the newest place, and not
# once it is turned off.

located() { q location located "$@"; }
# The requests since the last time: the answer given and the place.
asked() { openmeteo asked | sed 's/&timezone=.*//'; }
notices() { jq -c '[.[] | .summary | sub(" \\(.*"; "")]' "$T/state/hyprdora/notifications.json"; }
turn() {
    jq ".$1 = $2" "$T/config/hyprdora/settings.json" >"$T/settings.new"
    cp "$T/settings.new" "$T/config/hyprdora/settings.json"
}
automatic() { turn automaticTimezone "$1"; }

is "a place is taken" true located 35.6812 139.7671 50
is "its zone is asked for, to about a kilometre" "Asia/Tokyo: latitude=35.68&longitude=139.77" asked
is "the zone is set" Asia/Tokyo zone changes
is "a notification tells" '["Time zone changed to Asia / Tokyo"]' notices
is "a place that is none is refused" false located 91 0 50

located 35.7 139.8 50 >/dev/null
is "a place nearby is asked for too" "Asia/Tokyo: latitude=35.70&longitude=139.80" asked
sleep 1
nothing "the zone already set is not set again" zone changes
is "nor told of" '["Time zone changed to Asia / Tokyo"]' notices

for answer in GMT Etc/GMT+5 'text {"timezone": "--help"}'; do
    openmeteo answer "$answer"
    located 0 -30 50 >/dev/null
    is "$answer is asked for" "$answer: latitude=0.00&longitude=-30.00" asked
    sleep 1
    nothing "$answer is not set" zone changes
done

openmeteo answer 503
located 51.5 -0.12 50 >/dev/null
is "the server fails" "503: latitude=51.50&longitude=-0.12" asked
openmeteo answer Europe/London
is "the place is asked for again" "Europe/London: latitude=51.50&longitude=-0.12" asked
is "and its zone set" Europe/London zone changes

openmeteo answer hang
located 48.86 2.35 50 >/dev/null
is "the server does not answer" "hang: latitude=48.86&longitude=2.35" asked
openmeteo answer Europe/Paris
sleep 2
is "it is not waited for long" Europe/Paris zone changes
openmeteo asked >/dev/null

openmeteo answer "slow America/New_York"
located 40.71 -74 50 >/dev/null
is "a slow answer is on its way" "slow America/New_York: latitude=40.71&longitude=-74.00" asked
openmeteo answer Europe/Madrid
located 40.42 -3.7 50 >/dev/null
sleep 2
is "only the newest place's zone is set" Europe/Madrid zone changes
openmeteo asked >/dev/null

openmeteo answer "slow Asia/Tokyo"
located 35.68 139.77 50 >/dev/null
is "another is on its way" "slow Asia/Tokyo: latitude=35.68&longitude=139.77" asked
automatic false
is "turned off, a place is refused" false located 35.68 139.77 50
sleep 2
nothing "and the zone on its way is not set" zone changes

automatic true
openmeteo answer Australia/Sydney
zone slow 1.5
is "turned on again, a place is taken" true located -33.87 151.21 50
is "its zone is asked for" "Australia/Sydney: latitude=-33.87&longitude=151.21" asked
automatic false
is "turned off while the clock is read" false located -33.87 151.21 50
sleep 2
nothing "the zone found is not set either" zone changes

openmeteo asked >/dev/null
zone slow 0
automatic true
turn location false
is "with the location off, a place is refused" false located -33.87 151.21 50
sleep 1
nothing "and no zone asked for" openmeteo asked
nothing "nor set" zone changes
turn location true
is "the location on again, the time zone follows it by itself" true located -33.87 151.21 50
is "and is set" Australia/Sydney zone changes
