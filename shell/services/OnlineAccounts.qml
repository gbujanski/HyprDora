pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// Online accounts, added only through the provider's own sign-in in the browser (Nextcloud Login Flow v2,
// OAuth for others later), so the shell never sees the account password. A provider issues a separate app
// password, kept in the keyring; settings.json keeps only the provider, server and login.
Singleton {
    id: root

    readonly property var providers: [
        {
            value: "nextcloud",
            label: "Nextcloud",
            fields: [
                {
                    key: "server",
                    label: I18n.t("accounts.server"),
                    placeholder: "https://cloud.example.com"
                }
            ]
        }
    ]

    readonly property var saved: Array.isArray(Settings.overrides.accounts) ? Settings.overrides.accounts : []
    // [{ provider, server, login }]; https only, as the app password goes with every request.
    readonly property var accounts: saved.filter(a => isHttps(a?.server))
    // Servers of the accounts left out for that, which only editing settings.json by hand brings.
    readonly property string refused: saved.filter(a => typeof a?.server === "string" && !isHttps(a.server)).map(a => a.server).join(", ")
    // Providers without an account, one left out included. One account each: signing in again would leave the first
    // app password valid on the server, with nothing left here to revoke it.
    readonly property var available: providers.filter(p => !saved.some(a => a?.provider === p.value))

    // "" when idle, "starting" while asking the server, "waiting" while the browser sign-in is open, "saving" once
    // the app password is here.
    property string state: ""
    property string error: ""
    property var flow: null
    readonly property alias removing: remover.running

    // Revokes the app password it signs in with, as given in its configuration on standard input, and prints the
    // status. Only the server's own yes, 2xx, counts: a redirect or a proxy's refusal says nothing of the password.
    readonly property var revokeCommand: ["curl", "-sS", "--max-time", "10", "-X", "DELETE", "-H", "OCS-APIRequest: true", "-A", "HyprDora", "-o", "/dev/null", "-w", "%{http_code}", "--config", "-"]
    readonly property string revokePath: "/ocs/v2.php/core/apppassword"

    // At the shell's start the texts load after the settings: English first, then the language's own.
    readonly property string toAnnounce: I18n.english === null ? "" : refused
    onToAnnounceChanged: Qt.callLater(announceRefused)

    /** Tells in a notification which accounts are left out. */
    function announceRefused() {
        if (toAnnounce !== "")
            Quickshell.execDetached(["notify-send", `--app-name=${I18n.t("accounts.title")}`, ...Notifications.glyphArgs(Icons.alert, "warning"), "--", I18n.t("accounts.refusedTitle"), I18n.t("accounts.refusedBody", {
                    server: toAnnounce
                })]);
    }

    /**
     * Tells whether a server's address is an https one.
     * @param {var} server  address
     * @returns {bool}
     */
    function isHttps(server) {
        return typeof server === "string" && /^https:\/\//i.test(server);
    }

    /**
     * Keyring key of an account.
     * @param {object} account  { provider, server, login }
     * @returns {string}
     */
    function id(account) {
        return `${account.provider}:${account.login}@${account.server}`;
    }

    /**
     * Starts adding an account: the provider's sign-in opens in the browser.
     * @param {string} provider  provider value, one of available
     * @param {object} values  field values by key
     */
    function add(provider, values) {
        if (state !== "" || !available.some(p => p.value === provider))
            return;
        error = "";
        let server = (values.server ?? "").trim().replace(/\/+$/, "");
        if (server === "") {
            error = I18n.t("accounts.error.server");
            return;
        }
        if (!/^[a-z]+:\/\//i.test(server))
            server = `https://${server}`;
        // The app password goes to the server with every calendar sync, so never as plain text.
        if (!/^https:\/\/[^\s"\\/]+(\/[^\s"\\]*)?$/i.test(server)) {
            error = I18n.t("accounts.error.https");
            return;
        }
        state = "starting";
        flow = {
            provider: provider,
            server: server
        };
        starter.command = ["curl", "-sS", "--fail", "--max-time", "15", "-X", "POST", "-A", "HyprDora", `${server}/index.php/login/v2`];
        starter.running = true;
    }

    /** Stops waiting for the browser sign-in; an app password already here is still saved or revoked. */
    function cancel() {
        if (state === "saving")
            return;
        pollTimer.stop();
        poller.running = false;
        state = "";
        flow = null;
    }

    /**
     * Signs an account out: the app password is revoked on the server and removed from the keyring. While the
     * keyring keeps it, the account stays, to try again.
     * @param {object} account  account from accounts
     */
    function remove(account) {
        if (removing)
            return;
        remover.account = account;
        remover.running = true;
    }

    /**
     * Writes text to a process's input and closes it, so secrets never appear in its arguments.
     * @param {Process} process  started process
     * @param {string} text  input
     */
    function feed(process, text) {
        process.write(text);
        process.stdinEnabled = false;
    }

    /**
     * Quotes a value for a curl config file.
     * @param {string} text  value
     * @returns {string}
     */
    function curlQuoted(text) {
        return `"${String(text).replace(/[\\"]/g, c => `\\${c}`).replace(/\n/g, "\\n").replace(/\r/g, "\\r").replace(/\t/g, "\\t")}"`;
    }

    /**
     * Tells whether an address the server sent leads back to it over https, so a server cannot send the
     * browser, or the sign-in token, anywhere else.
     * @param {string} url  address from the server
     * @returns {bool}
     */
    function onServer(url) {
        return typeof url === "string" && url.startsWith(`${flow.server}/`) && !/[\s"\\]/.test(url);
    }

    // Step 1: the server returns a sign-in address for the browser and a token to poll with.
    Process {
        id: starter

        stdout: StdioCollector {
            id: starterOutput
        }

        onExited: exitCode => {
            if (root.state !== "starting")
                return;
            let reply = null;
            try {
                reply = JSON.parse(starterOutput.text);
            } catch (e) {}
            if (exitCode !== 0 || !root.onServer(reply?.login) || !root.onServer(reply?.poll?.endpoint) || typeof reply.poll.token !== "string") {
                root.error = I18n.t("accounts.error.unreachable");
                root.state = "";
                return;
            }
            root.flow = Object.assign({}, root.flow, {
                token: reply.poll.token,
                endpoint: reply.poll.endpoint,
                deadline: Date.now() + 20 * 60 * 1000
            });
            root.state = "waiting";
            Quickshell.execDetached(["xdg-open", reply.login]);
            pollTimer.start();
        }
    }

    // Step 2: until the sign-in is approved, the poll answers 404.
    Timer {
        id: pollTimer
        interval: 2000
        repeat: true
        onTriggered: {
            if (Date.now() > root.flow.deadline) {
                root.cancel();
                root.error = I18n.t("accounts.error.timeout");
                return;
            }
            if (!poller.running) {
                poller.stdinEnabled = true;
                poller.running = true;
            }
        }
    }

    Process {
        id: poller

        command: ["curl", "-sS", "--fail", "--max-time", "10", "-A", "HyprDora", "--config", "-"]

        // The token goes through the input, like the passwords.
        onStarted: root.feed(poller, `url = ${root.curlQuoted(root.flow.endpoint)}\ndata = ${root.curlQuoted(`token=${root.flow.token}`)}\n`)

        stdout: StdioCollector {
            id: pollOutput
        }

        onExited: exitCode => {
            if (exitCode !== 0 || root.state !== "waiting")
                return;
            let reply = null;
            try {
                reply = JSON.parse(pollOutput.text);
            } catch (e) {}
            if (!reply?.appPassword)
                return;
            pollTimer.stop();
            // The server typed is kept, not the one the reply names, and a login has no control characters, as
            // it ends up in curl's configuration when signing out.
            if (typeof reply.loginName !== "string" || !/^[^\x00-\x1f\x7f]+$/.test(reply.loginName) || typeof reply.appPassword !== "string") {
                root.error = I18n.t("accounts.error.unreachable");
                root.state = "";
                root.flow = null;
                return;
            }
            const account = {
                provider: root.flow.provider,
                server: root.flow.server,
                login: reply.loginName
            };
            root.state = "saving";
            saver.account = account;
            saver.secret = reply.appPassword;
            // With an end, so an unlock prompt no one answers does not keep the sign-in open.
            saver.command = ["timeout", "120", "secret-tool", "store", `--label=HyprDora: ${account.provider} ${account.login}`, "application", "hyprdora", "account", root.id(account)];
            saver.stdinEnabled = true;
            saver.running = true;
        }
    }

    // Step 3: the app password goes to the keyring, the rest to settings.json.
    Process {
        id: saver

        property var account: null
        // Held until the keyring has it, as only the password itself can revoke it.
        property string secret: ""

        onStarted: root.feed(saver, secret)

        onExited: exitCode => {
            if (exitCode !== 0) {
                revoker.stdinEnabled = true;
                revoker.running = true;
                return;
            }
            secret = "";
            Settings.set("accounts", [...root.saved, account]);
            root.state = "";
            root.flow = null;
        }
    }

    // An app password the keyring did not take is revoked, as nothing here could use it or revoke it later.
    Process {
        id: revoker

        command: root.revokeCommand

        onStarted: {
            root.feed(revoker, `url = ${root.curlQuoted(saver.account.server + root.revokePath)}\nuser = ${root.curlQuoted(`${saver.account.login}:${saver.secret}`)}\n`);
            saver.secret = "";
        }

        stdout: StdioCollector {
            id: revokerOutput
        }

        onExited: {
            const revoked = /^2\d\d$/.test(revokerOutput.text);
            root.error = revoked ? I18n.t("accounts.error.keyring") : I18n.t("accounts.error.keyringNotRevoked", {
                server: saver.account.server
            });
            // The settings may be closed by now, as the sign-in ended in the browser.
            if (!revoked)
                Quickshell.execDetached(["notify-send", `--app-name=${I18n.t("accounts.title")}`, ...Notifications.glyphArgs(Icons.alert, "warning"), "--", I18n.t("accounts.notAddedTitle"), root.error]);
            root.state = "";
            root.flow = null;
        }
    }

    // Signing out. Exits with 0 when the app password no longer works, 1 when it may still work but is not on
    // this computer any more, and 2 when the keyring did not give it or did not remove it.
    Process {
        id: remover

        property var account: null

        command: ["sh", "-c", `
            # Backslashes and quotes are escaped and line breaks dropped, so no value can add an option.
            quoted() { printf '%s' "$1" | sed -e 's/[\\\\"]/\\\\&/g' | tr -d '\\n\\r'; }
            id=$1 url=$2 login=$3
            shift 3
            if ! secret=$(secret-tool lookup application hyprdora account "$id") || [ -z "$secret" ]; then
                # The lookup fails alike without the item and with its unlocking cancelled; the search also finds
                # the items of a locked keyring, without unlocking it.
                found=$(secret-tool search application hyprdora account "$id" 2>/dev/null) && [ -z "$found" ] && exit 1
                exit 2
            fi
            status=$(printf 'url = "%s"\\nuser = "%s:%s"\\n' "$(quoted "$url")" "$(quoted "$login")" "$(quoted "$secret")" | "$@")
            secret-tool clear application hyprdora account "$id" || exit 2
            case $status in
            2??) exit 0 ;;
            *) exit 1 ;;
            esac`, "hyprdora-accounts", root.id(account ?? {}), (account?.server ?? "") + root.revokePath, account?.login ?? "", ...root.revokeCommand]

        onExited: exitCode => {
            const kept = exitCode !== 0 && exitCode !== 1;
            if (!kept)
                Settings.set("accounts", root.saved.filter(a => root.id(a ?? {}) !== root.id(account)));
            if (exitCode !== 0)
                Quickshell.execDetached(["notify-send", `--app-name=${I18n.t("accounts.title")}`, ...Notifications.glyphArgs(Icons.alert, "warning"), "--", I18n.t(kept ? "accounts.keptTitle" : "accounts.revokeFailedTitle"), I18n.t(kept ? "accounts.keptBody" : "accounts.revokeFailedBody", {
                        server: account.server
                    })]);
        }
    }

    IpcHandler {
        target: "accounts"

        function describe(): string {
            return JSON.stringify({
                accounts: root.accounts,
                available: root.available.map(p => p.value),
                state: root.state,
                error: root.error
            });
        }
        function add(provider: string, server: string): void {
            root.add(provider, {
                server: server
            });
        }
    }
}
