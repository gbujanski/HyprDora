# Roadmap

What is still to do. What is done is in [the changelog](../CHANGELOG.md), how it was done in its commit (`git log --grep=<word>`, `git show <hash>`), and why the larger choices were made in [decisions](decisions/). The plan up to 2026-12-02, with notes on each finished item, is in the history: `git show $(git log -1 --format=%h -S'## 12. Resolved decisions' -- docs/roadmap.md)^:docs/roadmap.md`.

Items marked *the author's decision* need a new package or another choice, laid out with its pros and cons first.

## Goals

- One product in one repository: the shell, the Hyprland config, the packages in COPR and an ISO to build oneself. A project to show on GitHub, not a distribution to promote.
- Machines: a Dell Latitude 7340 (Intel Raptor Lake, IPU6 camera) is the main one since 2026-12-08, and a MacBook Air 7,2 (Intel, Broadcom `wl`) is tried now and then. NVIDIA and AMD drivers are still detected automatically, but untested since the other machines left on 2026-12-06.
- The ISO never wipes a disk on its own: partitioning and the user account are set in the installer, everything else is automatic.

## In this order

Ordered on 2026-12-03, steps 5 to 7 added on 2026-12-06, step 8 on 2026-12-08, step 9 on 2026-12-10. Each step starts when the one before it is committed.

### 1. Memory

- [x] The shell's process named `hyprdora-shell` rather than `qs` in `btop` and `top`, through a link to `quickshell` under that name
- [x] What uses memory, measured on 2026-12-03: Xwayland, the portal backend and the system's services stay as they are; Nautilus ends by itself after its last window
- [x] The wallpaper drawn by the portal backend rather than `hyprpaper`: about 15 MB instead of 70, and it stays while the shell restarts
- [x] What the shell's memory at start grew by since November: 51 to 57 MB private over sixty commits, a little with each feature and none standing out; the 73 MB measured before had the welcome screen open, as a nested test starts as a new account
- [x] `wsdd`, which Nautilus left running and listening until logout, is off; Nautilus stays as the file manager ([decision 13](decisions/0013-nautilus.md))

### 2. Reliability and security

- [x] KDE Connect's ports only on trusted networks, rather than open in the default zone everywhere: a network marked trusted in the shell gets the `home` zone, where alone `kdeconnect` is open
- [x] Services the shell could show stale after they restart, as NetworkManager did, checked on 2026-12-05: UPower, power-profiles-daemon, BlueZ, PipeWire and WirePlumber, UDisks, CUPS and logind are followed after a restart; the pairing agent now registers again when BlueZ comes back. The notification and tray buses are the shell's own
- [x] Drivers built before the restart: the update at restart builds the akmods drivers for the new kernel once the packages are installed. Fedora's hook leaves updates at restart out because the restart killed its build in the background (bug 1518401)

### 3. Notes

- [x] Save and Cancel instead of the back arrow saving silently, and a note open for editing at once, its Markdown preview a toggle; text not saved stays as the note's draft rather than being lost. A secret note's draft text is a second item in the keyring, so hiding on its own neither drops its changes nor saves them over the secret

### 4. Hardware

- [x] An external monitor's brightness over DDC/CI (`ddcutil`), tried on the author's ultrawide through an adapter: a slider for each monitor, the keys on the focused screen, dimming when idle. A write takes about 80 ms, so the monitor follows a dragged slider with a short delay

### 5. Small faults

- [x] A sound device's own name kept: a USB microphone showed as "Microphone", as port names were translated for every card rather than only the built-in one
- [x] A panel open on one monitor closes on a click on another, as a click on its own screen does
- [x] Settings that scroll: a row with Apply and Cancel scrolled into view when it appears, and marks at the top and bottom while there is more to scroll to
- [x] The three-finger swipe goes to the previous workspace by number, even an empty one, rather than only between workspaces that still exist, so closing the last window on workspaces 1 and 2 does not strand the swipe on 3
- [x] A main screen chosen in the display settings, the external one by default when connected: notifications and the volume overlay show there rather than on the focused screen; the brightness overlay stays on the monitor whose brightness changes

### 6. Sound on the author's MacBook

Tried on 2026-12-08 with each device plugged in.

- [x] Headphones in the jack: the codec reports them only while awake, so with the HDA driver's power saving a plug or unplug in silence goes unnoticed until something plays; with `power_save=0` every change arrives and PipeWire switches by itself. Left as it is, by the author's choice. The headset's microphone is switched off by the kernel's fix for that MacBook, its pin marked unconnected, so neither PipeWire nor the shell can see it. No choice between speakers and headphones in the panel: the switch is automatic
- [x] A USB headset dongle: the kernel and PipeWire find it, and the microphone becomes the default, but the output does not, as WirePlumber makes a device default only once it has been chosen (see the notification under Features)
- [x] Bluetooth audio under full CPU load, tried twice for a minute: no break, no PipeWire error. The package reached 104 °C, next to the point where the processor slows itself down, which longer heavy work would cross; that is the likely cause, and nothing HyprDora can change
- [x] Bluetooth headphones' battery: the author's headphones report it to BlueZ without its experimental features

### 7. Missing hardware

Tried on 2026-12-08 in the VM with no network card, a card and a Wi-Fi radio (`mac80211_hwsim`) added while the session ran, and a virtual Bluetooth controller (`btvirt`).

- [x] No Wi-Fi card: the tile and the page said Wi-Fi was on and searched for ever; they now say there is no adapter, as Bluetooth's do, and the bar has no Wi-Fi icon. A card or a cable added later is picked up at once, and the weather comes as soon as there is a connection
- [x] Nothing runs in vain without them: `bluetoothd` and `wpa_supplicant` do not start, and the idle shell used one tick of the processor in a minute, starting nothing beside its long-running monitors
- [x] A Bluetooth controller added later is seen only after logging in again when there was none at login: Quickshell asks BlueZ for its objects once, when the shell starts, and BlueZ runs only with a controller. A controller added and removed while BlueZ runs is followed. Left to Quickshell, by the author's choice

### 8. The Dell Latitude 7340

Before the features, as the author uses this laptop every day. Checked on 2026-12-08: graphics, Wi-Fi, Bluetooth, sound, Thunderbolt and the colour camera work; the infrared camera (Himax HM1092) has no driver in the kernel yet.

- [x] Firmware on a system installed from COPR: on a minimal Fedora without the `hardware-support` group, `dnf install hyprdora` left out the Wi-Fi card's firmware, and the sound's, the graphics' and the camera's. The package now recommends the group's default firmware packages, as every full Fedora and the ISO install them
- [x] A keyboard light with few levels, here three (`max_brightness` 2): its slider stops at each level, marked on the track, and the keys step one level; the laptop's own key, which changes the light in the firmware and is reported through `brightness_hw_changed` alone, is followed. A read just after a write returned the level from before it, which the slider jumped back to; it no longer does
- [x] One password at start: a switch in the user settings that unlocks the disk through the TPM with a PIN equal to the account's password, then logs in by itself, the keyring unlocked by the same PIN. Tried in the test machine on 2026-12-08: systemd-cryptsetup keeps the PIN for 2.5 minutes in root's kernel keyring as `luks2-pin`, which `pam_systemd_loadkey` hands to the keyring at SDDM's autologin; SDDM needs `KeyringMode=shared` to see it. For the account's owner only at first. Turning it on asks for the disk's current passphrase and shows a recovery key once; a FIDO2 security key as a second way to recover comes later, in features. A new password in the settings changes the PIN with it. After a firmware or Secure Boot update the TPM refuses, the recovery key starts the system, and the next login offers to bind the TPM again. Before it is committed: a security review, and a check that SDDM's greeter and the user's session cannot read the PIN while it is kept
- [x] Automatic screen brightness from the ambient light sensor, on by default where there is one: `iio-sensor-proxy` reads it, the level follows a curve over the light, and the user's own changes teach it ([decision 15](decisions/0015-automatic-brightness.md))

### 9. Found in daily use on the Dell

Found by the author on 2026-12-10, before the features that remain, as this is the laptop used every day. The monitor's sound first, by the author's choice; then faults that interrupt work, what looks wrong, and additions. The five from the network's restart to the hotspot's deleted profile were found by a code review on 2026-12-11; those still open are not reproduced yet, nor are the ten after them, from the recovery key to the copied secret, found by two more on 2026-12-12, and the five after those, from the earlier recovery key to the hotspot's ciphers, found by a third.

- [x] A monitor on USB-C with its own audio output, speakers plugged into it, gave no sound output: its DisplayPort audio is on the built-in card's other profile, which the sound panel now offers by the monitor's name
- [x] The screen dimmed and the laptop locked while a video played in the browser: Zen asks for the screen to stay on, but `hypridle` took the request and kept it to itself, while the shell does the dimming. The portal backend now takes such requests and passes them to Hyprland, which the shell follows
- [x] NetworkManager restarting while the screen is locked ended the session, unsaved work with it: the shell restarts to read it again, and the shell stopping while locked logs out. The restart now waits for the unlock, and for the end of the update screen, which holds the session lock too
- [x] One password at start: when the TPM refused the password right after being bound to it, the changes made so far (crypttab, PAM, the TPM's slot) stayed, and the settings asked for a recovery key that did not exist yet. They are now undone, and the settings say it could not be changed
- [x] A new password for a hotspot whose saved profile is open was dropped without a word, and the hotspot started open. The profile now gets WPA2 with the password, as does one with WEP
- [x] Recently used files with `&` or an apostrophe in their path are missing from the launcher, as the XML entities in the list were not decoded. They now are
- [x] A hotspot profile deleted outside the shell after the shell made it: the hotspot did not turn on again until the shell restarted. A new one is now made
- [x] One password at start: the recovery key on screen was lost when the shell restarted by itself before it was saved, as after NetworkManager's restart. That restart now waits for the key to be saved, and for any change to it to finish
- [x] A secret note's draft was lost when the keyring's unlock prompt was cancelled while saving, as a failed read was taken for a draft without text. The draft now stays, and the note says it is not saved
- [x] One password at start: turning it off could report that nothing changed although the disk's password already had, when a later step such as building the start images failed. The old ways into the disk now go last, and a failure before that puts everything back
- [x] One password at start: an account password changed while it was being turned on did not reach the TPM; it now follows as soon as turning it on ends
- [x] The automatic time zone did not try again after a failed request for the zone, and stayed wrong until the next move or restart of the shell. It now asks again every five minutes while there is a network, and as soon as one returns when there was none
- [x] One password at start: after a password change the TPM did not take, the button to set it up again disappeared once its form or the settings were closed; it now stays until it is set up again
- [x] One password at start: removing the package while it was on left the autologin and the PAM lines, with no tool to undo them. They are now taken out, and the TPM goes on opening the disk, which has no other password
- [x] An external monitor dimmed for idleness that disconnected while asleep stayed at 10% brightness after the user came back. Its level is now kept until it is connected again, on whatever port
- [x] The time zone could still change just after the automatic time zone was turned off, when a request for the zone was under way; turning it off now drops the request
- [x] The MD5 sum of a copied secret was in a process's arguments for a moment 30 seconds later, where other accounts on the computer could read it and guess a short password from it. It now goes on standard input
- [x] One password at start: turning it on wiped a recovery key the user already had before the last steps were done, so when one of those failed, as with a full `/boot`, neither that key nor the new one opened the disk. The earlier key now stays until all else is done
- [x] One password at start: `hyprdora rollback` across turning it on or off brought back the files but not the disk's keys. Back from before it was turned on, it showed as off while the TPM still opened the disk; back from before it was turned off, it showed as on and could be neither turned off nor set up again. The rollback now sets the returned system by the disk's keys
- [x] One password at start: the shell restarting by itself while the account's password was being changed, as after NetworkManager's restart, could keep the new one from the TPM. That restart now waits for the change to end
- [x] An ordinary note made secret kept its first line as its title, so a password typed there stayed readable in the notes database and was for a moment in `secret-tool`'s arguments. It now starts without a title and asks for one
- [x] A copied secret, such as the disk's recovery key, stayed in the clipboard when the shell restarted within 30 seconds of the copy, as the timer that cleared it ended with the shell. The program holding the copy now has the time limit itself
- [x] A secret note's text not saved yet was lost when the note hid or the calendar closed and the keyring then did not take it, as when its unlock prompt is cancelled; closing the calendar while a save waited for that prompt did the same. The shell now holds the text in memory until the keyring takes it
- [x] A secret note's dropped draft could come back: dropped with the keyring locked, its text stayed there, and a later draft of the title alone took it for its own, which Save then wrote over the secret. The notes now know whether a draft has a text of its own
- [x] A secret note's draft refused by the keyring also ended the waiting of a Save or Show queued after it, as did a refused Show that of a Save: the note stayed open after that Save, or the text did not appear until Show was pressed again. Each now waits for its own end
- [x] The shell restarting by itself, as after NetworkManager's restart, did not wait for a secret note's text that the keyring refused, which is in its memory alone, nor for a write to the keyring under way. It now waits for both
- [x] Closing the notes with a note not saved asks first: Save, Discard, or Cancel to go back to editing. It holds for every way the user closes them, such as Esc, a click outside, another tab or panel, and for ordinary and secret notes alike; a Save the keyring refuses leaves the note open, so its text no longer stays behind in memory unseen. The calendar hides while the keyring's prompt waits for that Save, as it took the prompt's clicks and keys; opening another panel meanwhile is not held back. What cannot wait for an answer, such as the screen locking, the monitor going away or the logout, keeps the text as a draft as now, and the shell restarting by itself waits while a note has changes not saved, the last ones typed included
- [x] The application permissions page can show an old value after two quick changes, as a read asked for during another is dropped (found by a code review on 2026-12-13, confirmed). It is now read again, and what was read before a change is not shown
- [x] Automatic brightness settled at the wrong level when the light changed partly back while the screen was still fading to the earlier one, just as the fade passed the new level. The fade now stops there
- [x] Setting the current wallpaper again after its file changed left the old picture on the screen. The new one is now drawn
- [x] A turned-off default shortcut whose keys go to another shortcut brought a warning of a duplicate keybinding each time Hyprland loaded its config. A default turned off no longer counts
- [x] A saved hotspot profile made outside the shell that is open or has WEP started unprotected, without a warning, when the hotspot was turned on. It now gets WPA2 with a random password first
- [x] A saved hotspot profile that allows WPA1 or TKIP kept allowing them after a new password, while `docs/security.md` says WPA2 with AES only. Turning it on now removes them, and the password stays
- [x] An open hotspot turned on outside the shell, as with `nmcli`, ran without a warning, and the shell showed it as if it had WPA2. The Wi-Fi page now warns, with a button to secure it, and shows no code to join until then
- [x] Update and power off, and Update and restart, are offered when only a Flatpak application has an update, which needs no restart. The power page now offers them for packages only
- [x] An application set to start on workspace 2 (Zen) opened on the active workspace instead, as its windows carry its application id while its desktop entry names another class. Either of them now places it
- [x] ONLYOFFICE opens smaller than its tile, with empty space around it, until maximized: Hyprland does not read the width of the shadow the program draws around itself. Left as a known issue, with ONLYOFFICE's own option that avoids it
- [x] Display settings: the refresh rate showed "None" although a rate of the list was the current one, as Hyprland gives 60.00100 Hz for the mode it lists as 60.00. Both are now rounded alike
- [x] The microphone mute key's light stayed as it was: the kernel's `audio-micmute` trigger follows the built-in card's capture switch, which muting in PipeWire, or a USB microphone being the default, does not change. The shell now lights it while the default microphone is muted
- [x] A dock or a monitor with a USB hub played the USB sound once for each device behind it. Devices that arrive or leave together now play one
- [x] The display mode key (`Fn + F8` on the Dell, which sends `SUPER + P`) goes through laptop only, external only, mirror and extend with an overlay, and applies the one it stops at 1.5 s after the last press, with the display confirmation as for any monitor change; pseudotiling moved to `SUPER + CTRL + P`. External only, which Hyprland undid as soon as it was kept, now lasts, and Extend brings back the arrangement from before the other modes
- [x] The start with an external monitor: its text sat left of centre on both screens, as the boot splash placed it for the first screen found and did not move it when a larger one came after. It now moves to the centre of both
- [x] The disk password screen at start and the login screen alike: the same bold font and layout in the splash, the login and the lock screen, and the password a line of the boot log, which goes on from it to the desktop
- [x] About 12 seconds of every start on the Dell passed while the camera's `intel_vsc` driver started, and other drivers waited for it. It now loads after the desktop is there ([workaround](workarounds.md#intel-vsc-slow-start))
- [x] Between the splash and the wallpaper the Dell shows about 2 seconds of black, 1.1 of them the panel turned off and on as Hyprland sets its colour depth: a [known issue](known-issues.md#the-screen-is-black-for-a-moment-between-the-boot-splash-and-the-desktop) of Hyprland's
- [x] `make iso` downloads Fedora's netinst ISO into `build/iso/source` when it is missing, checked against Fedora's signed checksum, rather than leaving that to be done by hand after a fresh clone
- [x] `tools/vm.sh` does what loose scripts beside the test machines did: start the encrypted one and type its password, run a script in it as root, and copy a machine before a test and put it back after; it also stops and restarts one, copies files in and installs the repository's packages

### 10. Features

- [x] Wi-Fi hotspot with a QR code to join: named after the computer with a random password, both changeable, WPA2 with AES; it leaves the Wi-Fi network meanwhile, as the card holds one or the other
- [x] Flatpak applications' permissions in the settings: for each application the camera, the location, notifications and running in the background, then sound with the microphone, all devices and folders, which its installation grants and which can be taken away. The microphone has no permission of its own that anything enforces, so it goes with sound
- [x] The shell's sizes from one scale, changed live: fonts and fixed sizes derived from the text size in the theme, so a new text size applies without a restart. A `QT_SCALE_FACTOR` the session sets multiplies with it: one is the screen's density, the other a choice of how large to read
- [x] An automatic time zone by location: the portal backend as the user's Geoclue agent, with one switch for the location that starts off, and the zone from Open-Meteo, which knows the zones' borders ([decision 14](decisions/0014-location-and-time-zone.md))
- [x] A notification asking whether to switch to a sound device just connected, closing by itself after 10 seconds: WirePlumber makes a device default only once it has been chosen, so a new USB headset stayed silent until picked in the panel. A headset gets a button for the sound alone and one with its microphone; a monitor's speakers are asked about too
- [x] Finding files by name in the launcher: up to five under the applications, and files alone after a `/`. `fd` reads the home folder each time the launcher opens, which takes a fraction of a second, so there is no index to keep up to date
- [ ] Text from the screen: part of the screen to text in the clipboard, next to screenshots (`tesseract`: *the author's decision*)
- [ ] Accessibility beyond the magnifier: high contrast, sticky keys, an on-screen keyboard (*the author's decision*)
- [ ] Recording shortcuts in a nested session: there `SUPER` binds are `ALT`, or `CTRL` where `ALT` is taken, and recording does not map them back, so `CTRL + ALT + 8` is saved as `SUPER + CTRL + 8`; a combination with both `CTRL` and `ALT` gets `CTRL` twice in `hypr/lib/binds.lua`
- [ ] The laptop as the phone's hands-free set (Bluetooth HFP): PipeWire's `hfp_hf` role and telephony service, off by default. Doubtful on the MacBook, where SCO audio on Broadcom chips is troublesome

### 11. Low priority, while HyprDora has one user

- [ ] Fedora 45 as a second chroot in the same COPR project, no second branch: `.packit.yaml`, files copied from Fedora in one folder per release, `%if 0%{?fedora}` for differences, CI for both, an upgrade tried in the VM, and the manual upgrade in `installation.md`. Until then a system upgraded to 45 gets no HyprDora updates. Fedora 44's support ends on 2027-06-02, so this is done by April 2027 whatever else waits
- [ ] Upgrading to a new Fedora release from the shell, as GNOME Software does, installed at restart with the update screen; after Fedora 45
- [ ] An install from the ISO on real hardware, after the release identity change and the welcome screen: the Broadcom and FaceTime drivers from the ISO, the welcome screen clicked through
- [ ] README: screenshots and a short tour of the shell
- [ ] A proxy server for the system, manual or from a configuration address, once someone uses HyprDora on a network that requires one. Under Hyprland libproxy reads no desktop settings, so programs get it from the session's environment and Flatpaks through the portal; a Squid in a container and a VM with direct traffic blocked can test it

## Waiting for others

Each item names, in a `<!-- watch: PACKAGE VERSION -->` comment, what it waits for and the version last checked; `tools/check-upstream.py`, run before each release, says when Fedora has a newer one, so that an item is tried again rather than left waiting. Once checked, the comment takes the new version.

- [ ] The Dell's infrared camera (Himax HM1092), for face recognition at the lock screen: it has no driver in the kernel, nor in Intel's IPU6 drivers; its flood light is already visible as `HIMX1092_00::ir_flood_led`. Check each new kernel <!-- watch: kernel 7.3.8-200.fc44 -->
- [ ] KDE Connect's remote input waits for the RemoteDesktop portal in `xdg-desktop-portal-hyprland` (1.5.0 lacks it); check each new version <!-- watch: xdg-desktop-portal-hyprland 1.5.0-3.fc44 -->
- [ ] The screen reader (Orca), postponed on 2026-12-03: it waits for Hyprland to offer `org.freedesktop.a11y.KeyboardMonitor`, without which Orca's own keys do not work, and for Quickshell 0.3.2 in Fedora, as earlier versions show a screen reader none of the shell. Then names and roles in the shell's components, keyboard navigation in its panels, and a switch with `SUPER + ALT + S`, as in GNOME <!-- watch: hyprland 0.57.2-4.fc44 --> <!-- watch: quickshell 0.2.1^git20260209.dacfa9d-5.fc44 -->
- [ ] Security keys (FIDO2), postponed on 2026-12-05: a key can stand in for the password at the lock screen, `sudo` and polkit, but not at login, as `pam_u2f` passes on no password and the keyring stays locked without one; with a PIN required it saves little typing and adds no protection. It waits for `pam-u2f` to unlock the keyring (a password kept encrypted by the key's `hmac-secret`, proposed upstream) or for someone who needs it. What was settled meanwhile: keys in `/etc/u2f_mappings` changed only after the administrator's password, a fixed origin `pam://hyprdora` so a new computer name keeps them working, a PIN required, the key tried at the lock screen alongside the password <!-- watch: pam-u2f 1.4.0-3.fc44 -->
- [ ] A FIDO2 security key as a second way to recover the disk with one password at start, postponed on 2026-12-10: tried in the test machine, `systemd-cryptsetup` reuses the password typed for the TPM as the key's PIN, so a start the TPM refuses with the key plugged in costs one of its PIN tries; the one option that stops this also stops handing the password to the login. With libcryptsetup's token plugins, the default, a mistyped password costs a try of the key's too, which a later right password does not give back. It waits for `systemd-cryptsetup` to keep a password for the login without offering it to the next token <!-- watch: systemd 259.10-1.fc44 -->
- [ ] Larger touch targets, postponed on 2026-12-05: no one uses HyprDora on a touchscreen yet. It waits for the author's touchscreen laptop, to find by finger what is too small (the bar, sliders) and whether the laptop reports a tablet mode to switch on. A compact density for the whole shell is left out: it gains room only in rare cases, and every size would have to be sorted into spacing or content
- [ ] The LTE modem (Intel XMM7560, Dell DW5823e), postponed on 2026-12-09: ModemManager finds it, the SIM card and the eSIM slot, but the modem refuses to turn its radio on until it is unlocked (an FCC lock), which ModemManager does through a program the laptop's maker approves; there is none for `8086:7560`. It waits for one in ModemManager. Then what the shell shows, and `udevadm trigger` for `wwan` and `net` after the package is installed, as the ports from before it are not seen until a restart <!-- watch: ModemManager 1.24.2-3.fc44 -->
- [ ] The fingerprint reader (Broadcom ControlVault 3, `0a5c:5843`), postponed on 2026-12-09: libfprint lists it among the devices it does not support, and Broadcom's closed driver needs a fork of libfprint that Fedora does not ship, which would put closed code where the user logs in. It waits for a driver in libfprint <!-- watch: libfprint 1.94.100-1.fc44 -->
- [ ] Night light, postponed on 2026-11-30: `hyprsunset` goes through Hyprland's colour protocol, which matters with HDR, but its COPR package pulls in build tools at run time; `wlsunset` is small and in Fedora, but goes through the gamma ramp <!-- watch: hyprsunset 0.4.0-2.fc44 -->

## Not planned

Left out after the comparison with GNOME, KDE and Cinnamon (2026-11-30): a window switcher on Alt+Tab, a task list on the bar, a hot corner, input methods for Chinese, Japanese and Korean, a wallpaper for each monitor and a slideshow, a colour picker. A battery charge limit returns with a laptop that allows one (the MacBook does not). The overview is the shell's own rather than the Hyprspace plugin, which would have to be rebuilt for every Hyprland release.

Settled at the start: the old repository is `HyprDora-legacy`; MIT licence, with material from others in `THIRD-PARTY.md`; no automated tests, as Qt's test tools do not work with a `qs` shell, so linters, nested runs and a manual checklist.
