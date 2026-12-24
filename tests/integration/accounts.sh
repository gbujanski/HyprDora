# shellcheck shell=bash
# with: KEYRING=1
# with: HOOKS=secrets
# with: SETTINGS=tests/integration/accounts.json
# Signing out of a Nextcloud account: the app password is revoked on the server and leaves the keyring, a password
# that may still work is never passed over in silence, and an account whose password the keyring keeps stays.

item=(application hyprdora account nextcloud:tester@http://127.0.0.1:8099)
# A server that answers as told, and notes the requests with the right password.
cat >"$T/server.py" <<'PYTHON'
import base64, http.server, pathlib, sys, time
folder = pathlib.Path(sys.argv[1])
class Server(http.server.BaseHTTPRequestHandler):
    def do_DELETE(self):
        right = "Basic " + base64.b64encode(b'tester:made "up" \\ pw').decode()
        with (folder / "asked").open("a") as asked:
            print(self.path, "right" if self.headers.get("Authorization") == right else "wrong", file=asked)
        delay = folder / "delay"
        time.sleep(int(delay.read_text()) if delay.exists() else 0)
        self.send_response(int((folder / "answer").read_text()))
        self.send_header("Content-Length", "0")
        self.end_headers()
    def log_message(self, *_):
        pass
http.server.HTTPServer(("127.0.0.1", 8099), Server).serve_forever()
PYTHON
server() { echo "$1" >"$T/answer"; }
server 200
touch "$T/asked"
python3 -I "$T/server.py" "$T" &
server_pid=$!

accounts() { q accounts describe | jq '.accounts | length'; }
password() { secret-tool lookup "${item[@]}" || echo "(none)"; }
asked() { take "$T/asked"; }
said() { q notifications describe | jq -r '.history[].summary'; }
# Signed in again, with nothing said yet.
again() {
    server "$1"
    printf 'made "up" \\ pw' | secret-tool store --label=test "${item[@]}"
    q notifications clear
    : >"$T/asked"
    cp "$R/tests/integration/accounts.json" "$T/config/hyprdora/settings.json"
    is "signed in" 1 accounts
}
revoke="/ocs/v2.php/core/apppassword right"

q panel settings accounts
again 200
q testaccounts remove
is "signed out, the account goes" 0 accounts
is "its password is revoked" "$revoke" asked
is "and leaves the keyring" "(none)" password
nothing "without a word" said

again 503
q testaccounts remove
is "with the server failing, the account goes" 0 accounts
is "the password leaves the keyring" "(none)" password
is "and it is said that it may still work" "Signed out on this computer only" said

again 200
secret-tool clear "${item[@]}"
q testaccounts remove
is "with the password gone from the keyring, the account goes" 0 accounts
is "and it is said that it may still work" "Signed out on this computer only" said

again 200
keyring refuse lookup
q testaccounts remove
is "with the keyring's unlocking cancelled, it is said" "Not signed out" said
is "the account stays" 1 accounts
nothing "the server is not asked" asked
q testaccounts remove
is "the next time it goes" 0 accounts
is "with its password revoked" "$revoke" asked

again 200
keyring refuse clear
q testaccounts remove
is "with the password not removed, it is said" "Not signed out" said
is "the account stays" 1 accounts
is "the password was revoked" "$revoke" asked
q testaccounts remove
is "the next time the account goes" 0 accounts
is "the password leaves the keyring" "(none)" password

for status in 302 401; do
    again "$status"
    q testaccounts remove
    is "with the answer $status, the account goes" 0 accounts
    is "and it is said that the password may still work" "Signed out on this computer only" said
done

again 200
# The keyring locks while the server answers; its prompt is cancelled, should the removal ask.
echo 3 >"$T/delay"
keyring prompter
q testaccounts remove
is "the server is asked" "$revoke" asked
keyring lock
sleep 4
keyring cancel
is "with the keyring locked meanwhile, it is said" "Not signed out" said
is "the account stays" 1 accounts
rm "$T/delay"
keyring stop
keyring start

again 200
keyring stop
q testaccounts remove
is "without a keyring, it is said" "Not signed out" said
is "the account stays" 1 accounts

kill "$server_pid"
