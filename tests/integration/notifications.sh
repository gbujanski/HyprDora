# shellcheck shell=bash
# with: SETTINGS=tests/integration/notifications.json
# What a notification gives away: an icon or a picture at an address in the network is never fetched nor kept in the
# history, one on this computer still shows, and the shell's IPC tells no titles or texts. Pop-ups are let into
# screenshots by its settings, as the test takes some.

url=http://127.0.0.1:8098
cat >"$T/server.py" <<'PYTHON'
import http.server, sys
class Server(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        with open(sys.argv[1], "a") as asked:
            print(self.path, file=asked)
        self.send_error(404)
    def log_message(self, *_):
        pass
http.server.HTTPServer(("127.0.0.1", 8098), Server).serve_forever()
PYTHON
touch "$T/asked"
python3 -I "$T/server.py" "$T/asked" &
server_pid=$!
asked() { take "$T/asked"; }

saved=$T/state/hyprdora/notifications.json
local_icon=$T/icon.svg
echo '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><rect width="8" height="8"/></svg>' >"$local_icon"

# A notification that stays, with an icon and, where one is given, a picture.
notify() {
    local title=$1 icon=$2 picture=(0)
    [ -z "${3:-}" ] || picture=(1 image-path s "$3")
    busctl --user call -- org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications \
        Notify 'susssasa{sv}i' "made-up app" 0 "$icon" "$title" "a private text" 0 "${picture[@]}" 0 >/dev/null
}
shown() { q notifications describe | jq '.popups | length'; }
archived() { q notifications describe | jq -c '[.history[].archived]'; }
icons() { q notifications describe | jq -c '[.history[].hasIcon]'; }
kept() { jq -c '[.[] | [.summary, .appIcon]]' "$saved"; }

is "the server answers" 404 curl -s -o /dev/null -w '%{http_code}' "$url/check"
is "and notes who asks" /check asked

notify icon "$url/icon.png"
is "a web address is kept without its icon" '[["icon",""]]' kept
is "it has no icon" "[false]" icons
notify picture "" "$url/picture.png"
is "nor is one a picture" "[false,false]" icons
notify capitals "HTTP://127.0.0.1:8098/capitals.png" "HTTP://127.0.0.1:8098/capitals.png"
is "nor in capitals" "[false,false,false]" icons
notify slash "http:/127.0.0.1:8098/slash.png" "http:/127.0.0.1:8098/slash.png"
notify host "file://127.0.0.1/icon.png"
is "nor a file of another computer" false eval "icons | jq '.[0]'"
is "they show" 4 shown
is "none of the addresses is kept" 0 eval "grep -c 8098 '$saved' || true"
# The shell's own notifications name a glyph in a hint, which any sender may set.
busctl --user call -- org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications \
    Notify 'susssasa{sv}i' "made-up app" 0 "" glyph "a private text" 0 \
    1 x-hyprdora-glyph s "<img src=\"$url/glyph.png\">" 0 >/dev/null
glyph() { jq -c '.[] | select(.summary == "glyph") | .glyph' "$saved"; }
is "markup in place of a glyph is not kept" '""' glyph
sleep 0.5
grim "$T/shots/toasts.png"
q panel open notifications
sleep 1
nothing "the server is asked for none, by a toast or the history" asked
q panel settings notifications
sleep 1
nothing "nor by the settings" asked
q panel close

q notifications clear
is "the history is empty" "[]" kept
notify path "$local_icon"
is "a file on this computer is an icon" "[true]" icons
notify file "file://$local_icon"
is "by its address too" "[true,true]" icons
notify picture "" "$local_icon"
is "and as a picture" "[true,true,true]" icons
notify address "" "file://$local_icon"
is "a picture's address too" "[true,true,true,true]" icons
is "the files are kept" "[[\"path\",\"$local_icon\"],[\"file\",\"file://$local_icon\"],[\"picture\",\"\"],[\"address\",\"\"]]" kept
sleep 0.5
grim "$T/shots/local.png"

q notifications clear
notify-send --hint="string:x-hyprdora-glyph:󰂚" glyph "a private text"
is "a real glyph is kept" "\"󰂚\"" glyph
q notifications clear
notify path "$local_icon"

texts() { q notifications describe | grep -cE "private text|picture|address" || true; }
is "the IPC tells no titles or texts" 0 texts

# Addresses an earlier version kept, put in place once no notification of this session is left to change the file.
jq -c --arg url "$url/old.png" 'map(.appIcon = $url | .glyph = "<img src=\"\($url)\">")' "$saved" >"$T/old.json"
relaunch
cp "$T/old.json" "$saved"
relaunch
is "the shell starts again" '[true]' archived
q panel open notifications
is "an address kept before is no icon either" "[false]" icons
sleep 1
nothing "and is not asked for" asked
is "nor are the texts of before told" 0 texts

kill "$server_pid"
