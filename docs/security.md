# Security

What HyprDora protects, how, and where its limits are. Reviewed on 2026-11-20.

## Who it guards against

- **Anyone outside the computer:** a web page, a file, a notification, a plugged-in device, a server the shell talks to. Nothing they send may run as code or reach a password. This is where the shell must hold, and it is what the review checked line by line.
- **A program already running as the user**, such as a script from the internet or a compromised package. On any Linux desktop, GNOME and KDE included, such a program can take the user's secrets: it can read every secret in the keyring, the saved Wi-Fi passwords and the browser's cookies, and wait in the autostart for a password to be typed. HyprDora cannot stop that, but it gives such a program nothing more: no password ever appears in a process's arguments, a file, a log or an IPC reply, and a few system settings below take away the easiest ways in. Programs from outside Fedora are best installed as Flatpaks, which keep them out of the user's files and of Hyprland's socket.
- **Someone with the laptop in hand:** only disk encryption helps, which the installer offers and leaves to the user; with a TPM 2.0 it can open with the account's password alone (below).

## Passwords

| Where | How |
|---|---|
| Lock screen | checked by PAM with the console login's rules (`/etc/pam.d/hyprdora-lock`); the field is cleared after each try and nothing typed is shown |
| Administrator prompt | the shell is polkit's agent and only collects the password; polkit's own root helper checks it, so the shell cannot grant anything |
| Wi-Fi | sent on standard input to `shell/scripts/nm-connect.py`, which hands it to NetworkManager over D-Bus; a failed profile is deleted |
| Wi-Fi hotspot | the first one's password is drawn by `shell/scripts/nm-connect.py` with Python's `secrets`, 10 characters of 32 (50 bits); a changed one goes there on standard input, and the helper hands either to NetworkManager over D-Bus. The hotspot is WPA2 with AES only, and NetworkManager puts it in the firewall's `nm-shared` zone, which lets the joining devices reach only DHCP, DNS and SSH (sshd is off unless turned on) |
| A Wi-Fi network shared as a QR code | read from NetworkManager by `nmcli` on its standard output and given to `qrencode` on standard input; the code and the password are shown only while their box is open, and kept nowhere else |
| BitLocker and other encrypted drives | sent on standard input to `udisksctl` (`--key-file /dev/stdin`) |
| Nextcloud | Login Flow v2: the account password is typed only in the browser; the app password Nextcloud issues goes to the keyring on standard input, and the calendar reads it from there for each request |
| Own password, in the settings | both passwords go on standard input to `shell/scripts/change-password.py`, which answers `passwd` on a pseudo-terminal: PAM checks the current one and judges the new one, and the keyring takes the new one too; AccountsService's `SetPassword` is not used, as it would skip all three |
| One password at start | both the account's password and the disk's go on standard input to `/usr/libexec/hyprdora/boot-unlock`, run as root through pkexec, which hands them to `cryptsetup` on its standard input and to `systemd-cryptenroll` in its `PIN`, `NEWPIN` and `NEWPASSWORD` variables, the only way it takes them without a terminal; a root process's environment is readable by root alone. The recovery key is shown once in the settings, copied as a secret note is, and printed through CUPS, which keeps the job, readable by root alone, for a day |
| Bluetooth pairing | the code goes on standard input to `shell/scripts/bt-agent.py` |
| Secret notes | the text goes to the keyring on standard input (`secret-tool`), never to the notes database; showing it asks for the account's password through PAM, as the lock screen does, which counts for five minutes; it hides again 30 seconds after the last change and when the calendar closes or another tab shows; what is typed and not saved is kept as a draft, its text a second item in the keyring and never in the notes database, until Save or Cancel; each item carries the notes database's own id, so another database, such as a test's, never reads, writes or removes it; an item the database no longer backs, left over from work cut short, is removed when the notes are first used, found by its attributes alone, never its secret; copying it marks the copy sensitive, so the clipboard history leaves it out, and clears the clipboard 30 seconds later if it still holds it |

## One password at start

Turned on in the settings, under User, on an encrypted disk with a TPM 2.0: the TPM keeps the disk's key and gives it out only for the account's password and only while PCR 7, the Secure Boot state and its keys, is as it was. The start asks for the password once; `systemd-cryptsetup` keeps it in root's kernel keyring for SDDM's autologin, where `pam_systemd_loadkey` takes it, `/usr/libexec/hyprdora/boot-unlock login` removes it from the keyring at once and `pam_unix` checks that it is the account's password, so the autologin fails into the login screen unless it is. The keyring opens with the same password. SDDM shares root's kernel keyring for this, so its login screen gets a keyring of its own (`pam_keyinit` in `/etc/pam.d/sddm-greeter`) and cannot read what root keeps there; the autologin also removes the password, and a recovery key typed instead, before the login screen can show, and a start that never logs in lets them expire after 30 seconds rather than systemd's 150 (`50-hyprdora-keyring.conf`).

- **Guessing:** the TPM counts wrong passwords: after 32 it refuses all, and it forgets one every ten minutes, so about 150 guesses a day at most, and none on another computer, as the key never leaves the TPM. The start asks again after each wrong password or recovery key rather than stopping after three, as a TPM that refuses would otherwise leave one try for the recovery key; restarting gives new tries anyway. Turning it on sets these limits and gives the TPM's lockout password, which could reset the count, a random value kept nowhere; a live system started on the laptop, which PCR 7 cannot tell from HyprDora when it is a signed Fedora, can then not reset it either. Clearing the TPM in the firmware still works, and takes the disk's key with it. A TPM whose lockout password was already set is left as it is. The disk's own passphrase from the installer is removed, as it could be guessed anywhere; what replaces it is a recovery key of 256 random bits.
- **What it does not stop:** Fedora's kernel and initramfs are not measured, so someone with the laptop for a while could replace the initramfs on the unencrypted `/boot` with one that records the password, and come back for it. Without Secure Boot, PCR 7 only says it is off, so another system started from a USB stick would get the key from the TPM for the right password too. Secure Boot is best on before turning it on.
- **The account's password changes with it** only when changed in the settings: `10-hyprdora-boot-unlock.rules` lets the change through without a password prompt, as the TPM must first take the old one. A password changed with `passwd` leaves the old one opening the disk; the start then shows the login screen, and a notification offers to set it up again with the recovery key.
- **For one account**, the one SDDM logs in by itself, and only an administrator's.

## Stricter than Fedora

- **Software installs ask for the password** (`10-hyprdora-software.rules`); Fedora lets an administrator's programs install silently. Updates still ask nothing. Installing a Flatpak runtime is the exception: Flatpak's update permission implies it, since an update may need a new runtime. Runtimes come signed from remotes already set up, and adding a remote asks.
- **A program may read the memory only of programs it started** (`kernel.yama.ptrace_scope = 1`), as on Ubuntu. Attaching a debugger to a running program, as `gdb -p` or `strace -p` do, needs root.
- **Ten wrong passwords in a row lock the account for five minutes**, at the lock screen, `sudo` and polkit alike; the lock screen shows why. Systems installed from the ISO only; see below.
- **The clipboard history lives in memory** (`$XDG_RUNTIME_DIR/cliphist`), so a password copied by hand never reaches the disk; it ends with the session. Password managers that mark what they copy as secret, such as KeePassXC, are left out of it altogether.
- **Online accounts use https only**, both when signing in and in the calendar helper.
- **No login over the network**: the SSH server is installed but off (`80-hyprdora.preset`), where Fedora's general preset starts it. `sudo systemctl enable --now sshd` turns it on.
- **No location until it is turned on**, under App permissions: HyprDora's portal backend is the session's Geoclue agent, and while the switch is off it gives no application the location, so nothing is sent to BeaconDB to find it. Geoclue's demo agent, which is always on, is masked.
- **No discovery of Windows computers**: the file manager does not start `wsdd`, which would listen on UDP 3702 on every interface until logout. Shares stay reachable at `smb://address`.

## Text from outside

Text the shell did not write never becomes code. Shell commands get it as separate arguments (`"$1"`), never inside the command. What the launcher runs reaches Hyprland as a Lua string the text cannot leave, since a clipboard entry, which any web page can fill, may hold anything. Monitor names from a screen's EDID and device names are quoted the same way, through one function, `Strings.luaString`, and `make lint` reports a value written into a `sh -c` script or a Lua string by hand. Notifications show plain text, with markup turned off. Addresses a Nextcloud server sends back must lead to the same server over https before the browser opens them, and the calendar helper, which sends the app password with every request, follows neither a path nor a redirect that leads off the server. The welcome screen's helper, which runs as root, takes only the names of the catalog's items: what each installs, from which repository and with which key comes from files in `/usr/share/hyprdora` that only root can change, and dnf checks every package against a key pinned there rather than one fetched from the repository's own server.

## Limits

- **Hyprland's socket** lets any program of the user run commands and add keybindings, which can also record keys; GNOME has no such interface. Hyprland's permission system (`ecosystem:enforce_permissions`) is not used: it trusts programs by path, so a malicious one would run an allowed program such as `grim`.
- **Fake password windows:** any Wayland program may draw a full-screen layer that looks like the polkit prompt or the lock screen. A password prompt that appears without an action of one's own is a warning sign.
- **Saved Wi-Fi passwords** can be read by any program of the user.
- **KDE Connect's ports** (1714-1764 TCP and UDP) are open only on a network marked trusted, under a saved Wi-Fi network's more options or on the wired connection's page: NetworkManager puts it in the firewall's `home` zone, where they are open, rather than in the default `public` one. A network put in another zone by hand keeps it: the switch is off there and says which zone it is. Elsewhere the phone cannot reach the computer, and others on the network do not see it to ask to pair; pairing needs consent on both devices anyway, and the traffic is encrypted. A trusted network also lets in replies to the Samba client, as the `home` zone has it. `sudo firewall-cmd --permanent --zone=home --remove-service=kdeconnect && sudo firewall-cmd --reload` closes the ports on trusted networks too, and HyprDora's updates leave them closed. The shared clipboard sends to the paired phone whatever is copied, a password too unless the program copying it marks it as secret.
- **The graphics card's I2C buses** are open to the user at the computer, as long as `ddcutil` is installed for an external monitor's brightness: its udev rule gives them the `uaccess` tag, as the screen itself has. A program of the user can then send DDC/CI commands to a monitor, and on an old monitor whose EDID memory is writable, overwrite it. Removing `ddcutil` removes the rule; the brightness slider of a monitor goes with it.
- **Flatpak permissions** (Settings, App permissions) close only what something enforces. The camera and the location are asked through the portal, and WirePlumber and the portal hold to the answer at once; an application with all devices reaches the camera directly, which only taking all devices away stops. The microphone has no permission of its own: PipeWire lets every Flatpak with the sound server record, so it is closed only with sound, as one switch. Folders, sound and all devices come with the application's installation; they can be taken away and given back, from its next start, as user overrides that Flatseal sees too. Applications from Fedora's packages are not limited at all.
- **The time zone** changes without a password for an administrator at the computer (`10-hyprdora-timezone.rules`), so the automatic time zone can follow the location; setting the clock still asks. A program running as the user could set a wrong zone, and a program on the shell's IPC could hand it a wrong place to the same end; the journal, file times and one-time codes keep UTC, so the harm is a wrong clock until the zone is set again.
- **Disk encryption** is chosen in the installer for each computer, and cannot be added later without installing again. Without it, a stolen laptop gives away the browser's sessions, the Wi-Fi passwords and every file; the keyring alone stays encrypted with the user's password.
- **The password typed at start** can be changed for the TPM without a password prompt by a program running as the user, if it knows the current one (`10-hyprdora-boot-unlock.rules`); one that guesses gets about 150 tries a day, as at start, and locks the TPM, so the next start asks for the recovery key.

## On a system installed from packages

The password limit is set by the installer. To turn it on elsewhere:

```bash
sudo sed -i -e 's/^#\? *deny *=.*/deny = 10/' -e 's/^#\? *unlock_time *=.*/unlock_time = 300/' /etc/security/faillock.conf
sudo authselect enable-feature with-faillock && sudo authselect apply-changes
```

A system installed from packages keeps the SSH server as Fedora left it; `sudo systemctl disable --now sshd` turns it off.

A clipboard history kept on the disk by earlier versions can be removed after logging in again: `rm -rf ~/.cache/cliphist`.
