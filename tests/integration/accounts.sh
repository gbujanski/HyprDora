# shellcheck shell=bash
# with: KEYRING=1
# with: HOOKS=secrets
# with: SETTINGS=tests/integration/accounts.json
# A Nextcloud account signed in and out: one account for a provider, https only; the app password is revoked on the
# server when it leaves the keyring or never got there, one that may still work is never passed over in silence, and
# an account whose password the keyring keeps stays.

url=https://127.0.0.1:8099
item=(application hyprdora account "nextcloud:tester@$url")
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 -subj /CN=127.0.0.1 \
    -addext subjectAltName=IP:127.0.0.1 -keyout "$T/key.pem" -out "$T/certificate.pem" 2>/dev/null ||
    { echo "openssl made no certificate: run make deps-test"; exit 1; }
# The shell's curl reads its defaults from here, so it trusts the server.
echo "cacert = $T/certificate.pem" >"$T/config/curlrc"
# A server that signs in once the file approved is there, answers a revocation as told, and notes the revocations
# with the right password.
cat >"$T/server.py" <<'PYTHON'
import base64, http.server, json, pathlib, ssl, sys, time
folder = pathlib.Path(sys.argv[1])
url = sys.argv[2]
password = 'made "up" \\ pw'
class Server(http.server.BaseHTTPRequestHandler):
    def reply(self, status, body=b""):
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if self.path == "/index.php/login/v2":
            poll = {"token": "made-up-token", "endpoint": f"{url}/poll"}
            self.reply(200, json.dumps({"login": f"{url}/flow", "poll": poll}).encode())
        elif (folder / "approved").exists():
            self.reply(200, json.dumps({"loginName": "tester", "appPassword": password}).encode())
        else:
            self.reply(404)
    def do_DELETE(self):
        right = "Basic " + base64.b64encode(f"tester:{password}".encode()).decode()
        with (folder / "asked").open("a") as asked:
            print(self.path, "right" if self.headers.get("Authorization") == right else "wrong", file=asked)
        delay = folder / "delay"
        time.sleep(int(delay.read_text()) if delay.exists() else 0)
        self.reply(int((folder / "answer").read_text()))
    def log_message(self, *_):
        pass
server = http.server.HTTPServer(("127.0.0.1", 8099), Server)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(folder / "certificate.pem", folder / "key.pem")
server.socket = context.wrap_socket(server.socket, server_side=True)
server.serve_forever()
PYTHON
server() { echo "$1" >"$T/answer"; }
server 200
touch "$T/asked"
python3 -I "$T/server.py" "$T" "$url" &
server_pid=$!

accounts() { q accounts describe | jq '.accounts | length'; }
password() { secret-tool lookup "${item[@]}" || echo "(none)"; }
asked() { take "$T/asked"; }
said() { jq -r '.[].summary' "$T/state/hyprdora/notifications.json"; }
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

keyring start

# From here on without an account in the keyring.
echo '{"language": "en"}' >"$T/config/hyprdora/settings.json"
secret-tool clear "${item[@]}"
q notifications clear
server 200
available() { q accounts describe | jq -r '.available[]'; }
state() { q accounts describe | jq -r '.state'; }
problem() { q accounts describe | jq -r '.error'; }
is "without an account, one can be added" nextcloud available
opened >/dev/null

keyring refuse note
q accounts add nextcloud "$url"
is "the browser opens the sign-in" "open $url/flow" opened
touch "$T/approved"
is "with the password not taken by the keyring, it is said" "The keyring did not accept the password." problem
is "the password is revoked" "$revoke" asked
is "the sign-in ends" "" state
is "without an account" 0 accounts

server 503
keyring refuse note
q accounts add nextcloud "$url"
is "with the server failing too, it is said that it may still work" "The keyring did not accept the password, and HyprDora's access to $url may still work. Remove it in the server's security settings." problem
is "a notification says so too" "Account not added" said
is "the server was asked" "$revoke" asked
is "still without an account" 0 accounts
opened >/dev/null

q accounts add nextcloud "$url"
is "signing in again works" 1 accounts
is "the password is in the keyring" 'made "up" \ pw' password
is "with the account there, no other can be added" "" available
is "the browser opened once" "open $url/flow" opened
nothing "a password that is kept is not revoked" asked
q accounts add nextcloud "$url"
is "adding one all the same starts nothing" "" state
sleep 1
nothing "and opens no browser" opened

plain() { echo '{"language": "en", "accounts": [{"provider": "nextcloud", "server": "http://127.0.0.1:8099", "login": "tester"}]}' >"$T/config/hyprdora/settings.json"; }
q notifications clear
plain
is "an account over http is left out" 0 accounts
is "and it is said" "Account left out" said
is "no other can be added, which would leave its password valid" "" available
q notifications clear
relaunch
is "the shell's next start leaves it out too" 0 accounts
is "and says so" "Account left out" said

sed -i 's|http://|https://|' "$T/config/hyprdora/settings.json"
is "with the address corrected, it is back" 1 accounts
is "with its password" 'made "up" \ pw' password

kill "$server_pid"
