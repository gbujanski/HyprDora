# shellcheck shell=bash
# with: OPENMETEO=1
# with: SETTINGS=tests/integration/weather.json
# The weather of the chosen place: kept over a restart and a failed download until it is too old, and never
# another place's.

weather() { q weather describe | jq -c "$1"; }
state() { weather '[.available, .current.temp, .error]'; }
# The requests since the last time: the answer given and the place.
asked() { openmeteo asked | sed 's/&current=.*//'; }
# Checks that there are no notes. They are read once: reading empties them, so a second try would always pass.
nothing() {
    local what=$1 got
    shift
    got=$("$@")
    is "$what" "" printf %s "$got"
}
# Changes the settings, as a save from the settings menu does.
settings() {
    jq "$1" "$T/config/hyprdora/settings.json" >"$T/settings.new"
    cp "$T/settings.new" "$T/config/hyprdora/settings.json"
}
# Makes the saved weather older by some hours.
age() {
    local saved
    saved=$(find "$T/cache" -name weather.json)
    jq --argjson hours "$1" '.fetchedAt -= $hours * 3600000' "$saved" >"$T/weather.new"
    cp "$T/weather.new" "$saved"
}

is "the weather comes by itself" '[true,20,""]' state
is "it is asked for the chosen place" "Asia/Tokyo: latitude=10.5&longitude=20.25" asked
is "the days come with it" '[{"date":"2026-01-01","code":0,"max":22,"min":12,"precipitation":0}]' weather .daily
is "so do sunrise and sunset" '["07:00","16:00"]' weather '[.sunrise, .sunset]'

relaunch
is "it is there after a restart" '[true,20,""]' state
q panel open calendar
sleep 1
nothing "still fresh, it is not asked for again" asked
q panel close

openmeteo answer 503
q weather refresh
is "a failed download keeps the last weather" '[true,20,"Weather server error (503)"]' state
openmeteo answer "text nonsense"
q weather refresh
is "so does an answer that is no forecast" '[true,20,"Weather server error (200)"]' state
openmeteo answer Asia/Tokyo
q weather refresh
is "the next download clears the error" '[true,20,""]' state

openmeteo answer 503
age 1
relaunch
is "an hour old, it stays without a new one" '[true,20,"Weather server error (503)"]' state
age 3
relaunch
is "four hours old, it goes" '[false,null,"Weather server error (503)"]' state

openmeteo answer hang
q weather refresh
is "a download waits for its answer" true weather .loading
openmeteo asked >/dev/null
openmeteo answer Europe/Paris
settings '.weather = {place: "Elsewhere", latitude: 30.5, longitude: 40.25}'
is "a new place does not wait for the old one's" '[true,20,""]' state
is "the new place is asked for" "Europe/Paris: latitude=30.5&longitude=40.25" asked

openmeteo answer 503
settings '.weather = {place: "Testville", latitude: 10.5, longitude: 20.25}'
is "another place's weather is not shown" '[false,null,"Weather server error (503)"]' state
settings 'del(.weather)'
is "without a place there is no error" '[false,null,""]' state
openmeteo asked >/dev/null
q weather refresh
sleep 1
nothing "nor a download" asked
