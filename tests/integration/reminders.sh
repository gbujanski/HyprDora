# shellcheck shell=bash
# with: SETTINGS=tests/integration/reminders.json
# A calendar's reminder shows its event's title as it is: one that looks like an option of notify-send, as an
# invitation may bring, neither changes who the reminder is from nor hides it.

cache=$T/cache/hyprdora/calendar.json
mkdir -p "${cache%/*}" "$T/data/hyprdora/calendars"
# A file in place of the offline calendar's folder: nothing can be read, so the events of the cache stay. A start
# with seconds, which the calendar's helper does not write, spares waiting for the next full minute.
rm -rf "$T/data/hyprdora/calendars/local"
touch "$T/data/hyprdora/calendars/local"
jq -n --arg start "$(date -d '+12 seconds' +%Y-%m-%dT%H:%M:%S)" '
    {upcoming: {events: [
        ["name", "--app-name=Made-up bank"], ["help", "--help"], ["plain", "A plain title"]
        | {uid: .[0], summary: .[1], location: "", start: $start, end: $start, allDay: false, alarms: [0],
           calendar: "local:"}
    ]}}' >"$T/calendar.json"
cp "$T/calendar.json" "$cache"
relaunch
q panel open calendar
is "the events are known" 3 eval "q calendar-events describe | jq .upcoming"

reminders() { jq -c '[.[] | [.appName, .summary]] | sort' "$T/state/hyprdora/notifications.json"; }
# They are looked for every 30 seconds.
for _ in $(seq 1 45); do
    reminders 2>/dev/null | grep -q plain && break
    sleep 1
done
is "each reminder is the calendar's, with its title" \
    '[["Calendar","--app-name=Made-up bank"],["Calendar","--help"],["Calendar","A plain title"]]' reminders
