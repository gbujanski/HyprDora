#!/usr/bin/python3 -I
"""Tests that no password or key given to the shell stays where it does not belong: each is made up, used as a whole
system uses it, and then looked for in the journal and in files.

Usage: tools/test-secrets.py, after make rpm, with the enc machine of tools/vm.sh installed and off and one password
       at start turned on in it, which logs in by itself; about 7 minutes, most of it installing.
       The machine gets that package, the newest kernel, which virtual Wi-Fi cards need, and openssl from Fedora, and
       its shell the hooks in tools/test-hooks/secrets; it is copied before and put back after.

What it gives the shell, in order:
    asked         a wrong password at the lock screen, sudo and the administrator prompt, which each refuse
    a drive       a removable encrypted one, a wrong password and the right one, which mounts it
    Wi-Fi         a network of a second card, a wrong password and the right one, typed on the Wi-Fi page
    the hotspot   the password drawn for a new one, then one of the user's own, each with its QR code on the page
    a VPN         a WireGuard file with a broken private key, refused, and a good one with a preshared key, connected
    Nextcloud     the sign-in's token and the app password from a server in the machine, the calendars read with it,
                  and the sign-out
    recovery      a new recovery key for the disk
Then:
    leaks         none of them is in the journal of this start or in a file under /tmp, /var, /run, /home or /root.
                  NetworkManager's own profiles, in /etc, are where the networks' passwords belong, but for the
                  wrong one, the hotspot's after its change and the refused file's keys, which are looked for there
The account's own password is not looked for, as the machine's may be a common word. Changed passwords, secret notes and the clipboard are looked for by test-password.py and test-restart.py.
"""

import base64
import http.server
import json
import os
import pathlib
import secrets
import shlex
import shutil
import ssl
import subprocess
import sys
import threading
import time
import typing

# Beside this file, here and in the machine, where Python's isolated mode does not look.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_session import USER, Checks, splice, until

# Where tools/vm.sh push puts the hooks.
HOOKS = pathlib.Path("/var/tmp/secrets")  # noqa: S108
# What the test itself needs with a secret in it, out of the folders searched.
FILES = pathlib.Path("/srv/test-secrets")
PROFILES = pathlib.Path("/etc/NetworkManager/system-connections")
SERVER = "cloud.test"
NETWORK = "Test network"


def run(*command, **options):
    """Runs a command as root and returns its output; one that fails ends the test, as nothing after it would show
    anything."""
    return subprocess.run(command, capture_output=True, text=True, check=True, **options).stdout


class Cloud(http.server.BaseHTTPRequestHandler):
    """As much of a Nextcloud server as the sign-in, an empty calendar and the sign-out need."""

    values: typing.ClassVar = {}
    # The methods of the requests that came with the app password.
    authorized: typing.ClassVar = set()

    def answer(self):
        """Answers any request."""
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.headers.get("Authorization") == f"Basic {self.values['basic']}":
            self.authorized.add(self.command)
        base, code, reply = f"https://{SERVER}", 200, {}
        if self.path == "/index.php/login/v2":
            reply = {"poll": {"token": self.values["token"], "endpoint": f"{base}/poll"}, "login": f"{base}/flow"}
        elif self.path == "/poll":
            reply = {"server": base, "loginName": USER, "appPassword": self.values["app"]}
        body = json.dumps(reply).encode()
        if self.command == "PROPFIND":
            code, body = 207, b'<?xml version="1.0"?><d:multistatus xmlns:d="DAV:"/>'
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_GET = do_POST = do_DELETE = do_PROPFIND = answer

    def log_message(self, *_):
        """Keeps its requests out of the test's output."""


class Test(Checks):
    """The checks, in the order of the description above."""

    def __init__(self, values):
        super().__init__()
        self.values = values
        # What the machine makes itself is added to it.
        self.made_up = {name: value for name, value in values.items() if name != "account"}
        FILES.mkdir()

    def described(self, target, *call):
        """What a service's IPC describes, empty before it does."""
        return json.loads(self.session.ipc(target, *(call or ("describe",))) or "{}")

    def give(self, target, function, secret, *before):
        """Calls a hook with a secret as its last argument; on standard input up to there, as runuser's command line
        goes into the journal."""
        call = 'pid=$1; shift; exec qs ipc --pid "$pid" call "$@" "$(cat)"'
        self.session.run("sh", "-c", call, "sh", self.session.pid(), target, function, *before, input=secret)

    def saved(self, *names):
        """Those of the made-up secrets that a profile of NetworkManager holds."""
        profiles = [f.read_text() for f in PROFILES.iterdir()]
        return [name for name in names if any(self.made_up[name] in text for text in profiles)]

    def asked(self):
        """Wrong passwords where one is asked for."""
        self.lock()
        self.session.type(self.values["wrong at the lock"])
        time.sleep(4)
        self.check("the lock with a wrong password", "true", self.session.locked, 0)
        self.session.type(self.values["account"])
        self.check("the lock with the right one", "false", self.session.locked)
        self.check("sudo with a wrong one", False, lambda: self.session.sudo(self.values["wrong at sudo"]), 0)
        answer, _ = self.session.started("pkexec true")
        self.check("the administrator prompt", True, self.session.prompt)
        self.session.type(self.values["wrong at the prompt"])
        time.sleep(4)
        self.check("the prompt after a wrong one", (None, True), lambda: (answer(), self.session.prompt()), 0)
        self.session.run("wtype", "-k", "Escape")
        self.check("the prompt given up", "126", answer)

    def drive(self):
        """An encrypted drive, unlocked from the drives' panel."""
        password = self.values["drive"]
        run("modprobe", "scsi_debug", "removable=1", "dev_size_mb=64")
        run("udevadm", "settle")
        models = pathlib.Path("/sys/block").glob("*/device/model")
        device = next(f"/dev/{m.parent.parent.name}" for m in models if "scsi_debug" in m.read_text())
        quick = ("--pbkdf-memory", "65536", "--pbkdf-force-iterations", "4")
        run("cryptsetup", "luksFormat", "-q", *quick, device, "-", input=password)
        run("cryptsetup", "open", device, "test-secrets", "--key-file", "-", input=password)
        run("mkfs.vfat", "/dev/mapper/test-secrets")
        run("cryptsetup", "close", "test-secrets")
        run("udevadm", "trigger", "--settle", device)

        def volume():
            drives = self.described("drives").get("drives", [])
            return next((v for d in drives for v in d["volumes"] if v["device"] == device), {})

        self.session.ipc("panel", "open", "drives")
        self.check("the drive locked", False, lambda: volume().get("unlocked"))
        self.give("testdrives", "unlock", self.values["wrong for the drive"], device)
        self.check("the drive with a wrong password", "failed", lambda: self.session.ipc("testdrives", "state", device))
        self.give("testdrives", "unlock", password, device)
        self.check("the drive with the right one mounted", True, lambda: bool(volume().get("mountPoints")))
        self.session.ipc("panel", "close")

    def network(self):
        """Sets up a network on the second card, in a network namespace, so that neither NetworkManager nor the firewall
        sees that side."""
        run("modprobe", "mac80211_hwsim", "radios=2")
        run("udevadm", "settle")
        card = max(pathlib.Path("/sys/class/net").glob("*/phy80211"))
        name, radio = card.parent.name, (card / "name").read_text().strip()
        run("ip", "netns", "add", "far")
        run("iw", "phy", radio, "set", "netns", "name", "far")
        far = ("ip", "netns", "exec", "far")
        run(*far, "ip", "address", "add", "10.77.0.1/24", "dev", name)
        point = FILES / "point.conf"
        point.write_text(
            f'network={{\nssid="{NETWORK}"\nmode=2\nfrequency=2437\nkey_mgmt=WPA-PSK\nproto=RSN\npairwise=CCMP\n'
            f'psk="{self.values["Wi-Fi"]}"\n}}\n'
        )
        run(*far, "wpa_supplicant", "-B", "-i", name, "-c", point, "-f", FILES / "point.log")
        leases = f"--dhcp-leasefile={FILES}/leases"
        run(*far, "dnsmasq", f"--interface={name}", "--port=0", "--dhcp-range=10.77.0.10,10.77.0.50", leases, "--pid-file")

    def wifi(self):
        """The network joined from the Wi-Fi page."""
        self.network()
        self.session.ipc("panel", "open", "wifi")
        found = lambda: NETWORK in [n["name"] for n in self.described("network").get("networks", [])]
        self.check("the network found", True, found, 60)

        def typed(password):
            self.session.ipc("network", "prompt", NETWORK)
            time.sleep(1)
            self.session.type(password)
            until(NETWORK, lambda: self.described("network").get("busy"), 5)
            until("", lambda: self.described("network").get("busy"), 60)

            def outcome():
                state = self.described("network")
                return state.get("ssid"), state.get("error") != ""

            # The helper's answer comes before the shell sees the network joined.
            until(True, lambda: outcome() != ("", False))
            return outcome()

        self.check("the network with a wrong password", ("", True), lambda: typed(self.values["wrong for Wi-Fi"]), 0)
        self.check("the network with the right one", (NETWORK, False), lambda: typed(self.values["Wi-Fi"]), 0)
        # The right one is there, so the search finds what there is.
        self.check("the network's saved passwords", ["Wi-Fi"], lambda: self.saved("Wi-Fi", "wrong for Wi-Fi"))

    def hotspot(self):
        """A new hotspot, then its password changed, on the Wi-Fi page still open."""

        def password():
            lines = [line for f in PROFILES.glob("Hotspot*") for line in f.read_text().splitlines()]
            return next((line.removeprefix("psk=") for line in lines if line.startswith("psk=")), "")

        state = lambda: self.session.ipc("testhotspot", "state")
        self.session.ipc("testhotspot", "on")
        self.check("the hotspot", "on", state, 40)
        self.check("the length of its drawn password", 10, lambda: len(password()), 0)
        self.made_up["hotspot, drawn"] = password()
        # Its QR code is made once the page has it on.
        time.sleep(2)
        self.give("testhotspot", "change", self.values["hotspot"])
        self.check("its password changed", True, lambda: password() == self.values["hotspot"], 40)
        self.check("the hotspot after that", "on", state, 40)
        self.check("the hotspot's saved passwords", ["hotspot"], lambda: self.saved("hotspot", "hotspot, drawn"))
        time.sleep(2)
        self.session.ipc("testhotspot", "off")
        self.check("the hotspot turned off", "off", state)
        self.session.ipc("panel", "close")

    def vpn(self):
        """Two WireGuard files imported, the second connected."""

        def written(name, key):
            file = FILES / f"{name}.conf"
            peer = base64.b64encode(os.urandom(32)).decode()
            file.write_text(
                f"[Interface]\nPrivateKey = {key}\nAddress = 10.99.0.2/32\n[Peer]\nPublicKey = {peer}\n"
                f"PresharedKey = {self.values['VPN, preshared']}\nAllowedIPs = 10.99.0.0/24\nEndpoint = 192.0.2.1:51820\n"
            )
            return str(file)

        self.session.ipc("panel", "open", "vpn")
        self.session.ipc("testvpn", "load", written("broken", self.values["VPN, broken"]))
        self.check("a file with a broken key refused", True, lambda: self.described("vpn").get("error", "") != "")
        self.check("the refused file's saved keys", [], lambda: self.saved("VPN, broken", "VPN, preshared"))
        self.session.ipc("testvpn", "load", written("whole", self.values["VPN"]))
        states = lambda: {c["name"]: c["state"] for c in self.described("vpn").get("connections", [])}
        self.check("the good file's connection", ["whole"], lambda: list(states()))
        until("", lambda: self.described("vpn").get("busy"))
        self.session.ipc("vpn", "toggle")
        self.check("the VPN", "activated", lambda: states().get("whole"))
        self.session.ipc("panel", "close")

    def nextcloud(self):
        """An account signed in, read and signed out."""
        key, certificate = FILES / "key.pem", FILES / "certificate.pem"
        run(
            "openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes",
            "-days", "2", "-subj", f"/CN={SERVER}", "-addext", f"subjectAltName=DNS:{SERVER}",
            "-keyout", key, "-out", certificate,
        )
        shutil.copy(certificate, "/etc/pki/ca-trust/source/anchors/test-secrets.pem")
        run("update-ca-trust")
        with open("/etc/hosts", "a") as hosts:
            hosts.write(f"127.0.0.1 {SERVER}\n")
        Cloud.values = {**self.values, "basic": self.made_up["Nextcloud, as sent"]}
        Cloud.values |= {"token": self.values["Nextcloud, token"], "app": self.values["Nextcloud"]}
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 443), Cloud)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(certificate, key)
        server.socket = context.wrap_socket(server.socket, server_side=True)
        threading.Thread(target=server.serve_forever, daemon=True).start()

        accounts = lambda: [a["login"] for a in self.described("accounts").get("accounts", [])]
        self.session.ipc("panel", "open", "calendar")
        self.session.ipc("accounts", "add", "nextcloud", SERVER)
        self.check("the account signed in", [USER], accounts, 40)
        self.check("the calendars asked for with its password", True, lambda: "PROPFIND" in Cloud.authorized, 40)
        self.session.ipc("testaccounts", "remove")
        self.check("the account signed out", [], accounts, 20)
        self.check("its password revoked", True, lambda: "DELETE" in Cloud.authorized, 0)
        self.session.ipc("panel", "close")

    def recovery(self):
        """A new recovery key, which the administrator prompt asks for the password for."""
        self.session.ipc("panel", "settings", "user")
        shown = lambda: self.session.ipc("testbootunlock", "shown")
        self.check("no recovery key before", "", shown)
        self.give("testbootunlock", "make", self.values["account"])
        self.check("the prompt for a recovery key", True, self.session.prompt)
        time.sleep(1)
        self.session.type(self.values["account"])
        self.check("a recovery key shown", True, lambda: len(shown()) > 40, 60)
        self.made_up["recovery key"] = shown()
        self.session.ipc("panel", "close")


def in_machine(part):
    """Runs a part, its values on standard input, and returns an exit code."""
    if os.geteuid() != 0 or subprocess.run(["systemd-detect-virt", "--quiet", "--vm"], check=False).returncode != 0:
        print("only as root in a test machine; see the usage above", file=sys.stderr)
        return 2
    values = json.loads(sys.stdin.readline())
    if part == "hooks":
        splice(HOOKS)
        # Together, as the driver's package has to match the kernel, and Fedora keeps only the newest.
        run("dnf", "install", "-y", "-q", "kernel", "kernel-modules-internal", "openssl")
        return 0
    test = Test(values)
    test.check("the shell after its start", "false", test.session.locked, 60)
    for step in (test.asked, test.drive, test.wifi, test.hotspot, test.vpn, test.nextcloud, test.recovery):
        step()
    # One that is missing would be found nowhere.
    test.check("secrets the machine did not make", [], lambda: [n for n, value in test.made_up.items() if not value], 0)
    test.leaks({name: value for name, value in test.made_up.items() if value})
    print(f"secrets: {test.failed} checks failed" if test.failed else "secrets: ok")
    return 1 if test.failed else 0


def made_up():
    """The secrets for the test, by what each is for."""
    passwords = (
        "wrong at the lock", "wrong at sudo", "wrong at the prompt", "drive", "wrong for the drive", "Wi-Fi",
        "wrong for Wi-Fi", "hotspot", "Nextcloud", "Nextcloud, token",
    )
    values = {name: f"Pw-{secrets.token_hex(8)}" for name in passwords}
    values |= {name: base64.b64encode(os.urandom(32)).decode() for name in ("VPN", "VPN, preshared")}
    # Too short for a key.
    values["VPN, broken"] = base64.b64encode(os.urandom(24)).decode()
    values["Nextcloud, as sent"] = base64.b64encode(f"{USER}:{values['Nextcloud']}".encode()).decode()
    return values


def main():
    """Copies the machine, tests in it and puts it back; returns an exit code."""
    if len(sys.argv) == 3 and sys.argv[1] == "--in-machine" and sys.argv[2] in {"hooks", "secrets"}:
        return in_machine(sys.argv[2])
    if sys.argv[1:]:
        print(__doc__)
        return 2
    # Here, but not in the machine, which gets only this file, test_session.py and the hooks.
    import test_session
    from test_vm import MACHINE, REPO, copied, vm

    saved = MACHINE / "password"
    values = {**made_up(), "account": saved.read_text().strip() if saved.exists() else USER}
    script = f"/var/tmp/{pathlib.Path(__file__).name}"  # noqa: S108

    def part(name):
        # On standard input, so they are in no command's arguments.
        command = f"printf '%s\\n' {shlex.quote(json.dumps(values))} | python3 -I {script} --in-machine {name}\n"
        return vm("root", text=command, what=f"part {name}") == 0

    with copied("test-secrets"):
        pushed = (__file__, test_session.__file__, REPO / "tools/test-hooks/secrets")
        if vm("start") != 0 or vm("packages") != 0 or vm("push", *pushed) != 0:
            return 1
        if not part("hooks") or vm("reboot") != 0:
            return 1
        return 0 if part("secrets") else 1


if __name__ == "__main__":
    sys.exit(main())
