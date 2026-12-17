# Testing

There are no automated tests but one, for what could lock someone out of their disk (below, under Test machines). Qt's test tools do not work with a `qs` shell without workarounds.

Changes are checked with `make lint`, `Hyprland --verify-config` for the Lua config, a nested session for the shell, and by hand.

## Nested test runner

`tools/nested-test.sh NAME BODY` starts a nested Hyprland with the shell from the repository, runs a short bash file against it, and closes it, in a few seconds. It runs in a sandbox (`bwrap`) that cannot reach the computer: no system bus, network, sound, devices or processes of the session, and every file read-only but the results. Its window opens on workspace 10, out of sight, drawing on a headless output of its own. Results go to `build/test/NAME`; the script's header lists its options, such as real settings or an empty account.

```bash
cat > /tmp/sound.sh <<'EOF'
q panel open sound; sleep 1.5
grim "$T/shots/sound.png"
W -k Escape; sleep 1
echo "open after Esc: '$(q panel current)'"
EOF
tools/nested-test.sh sound /tmp/sound.sh
```

In the test file, `q` calls the nested shell's IPC, `W` types or presses keys with `wtype`, and `$T` is the result folder. Wi-Fi, Bluetooth, sound and drives are missing there, as on a computer without them; they are tried in a test machine. A restart, power off or suspend the shell asks for is only noted, for `power` in the test file. `HOOKS=notes` adds IPC for the test alone, from `tools/test-hooks/notes`, to a copy of the shell, to drive what cannot be clicked there; the shell itself never has it. `OPENMETEO=1` answers in place of Open-Meteo and keeps a time zone of the test's own, for the weather and the automatic time zone. `SCREENS=1` gives the test monitors, a laptop screen and a light sensor of its own, for the brightness, dimming when idle and the automatic brightness. `UPOWER=1` gives it a laptop's battery, on a UPower of its own, for the battery panel and the charge limit. `LAYOUT=1` lets a test change the display layout, with virtual monitors. A test is ended after 120 seconds, or `TIMEOUT`.

## Saved hotspots

`tools/test-hotspot.py` tries the hotspot's helper on profiles that are open, have WEP or allow old ciphers, made for a moment in a test machine's NetworkManager; it refuses to run elsewhere, and its header says how to start it. Run it after a change to `shell/scripts/nm-connect.py`; joining the hotspot with a phone is left to do by hand.

## Test machines

`tools/vm.sh KIND COMMAND` installs and runs a whole system in QEMU, for what a nested session cannot show: an install from COPR on a minimal Fedora (`copr`), from the ISO (`iso`), or onto an encrypted disk with Secure Boot and a TPM (`enc`); a computer with no network card (`bare`). QEMU runs in a sandbox that writes only to its own folder, and a command for the machine is refused unless the machine itself answers. The install answers the installer's questions itself; the disk and logs stay in `build/vm/KIND`. Its header lists the commands: starting and stopping, SSH, scripts as root, the repository's packages, the shell's IPC, QEMU's monitor, screenshots and clicks. `record` restarts it and records the start as it looks on a computer, from the disk password to the desktop; `update-record` does the same for an update at restart, with the machine's own pending updates; `splash` draws the boot splash without a restart. `old-dbx` takes the `enc` machine's Secure Boot revocation list back a version, so fwupd offers a real update that changes PCR 7. `wifi` adds virtual Wi-Fi cards, so a hotspot is tried without touching the computer's own connection; `cards` adds sound cards with microphones, `light` a microphone mute key's light and `dock` a USB hub with devices, and `heard` prints the sounds the shell plays.

```bash
tools/vm.sh iso install     # after make iso
tools/vm.sh iso start       # returns once it answers; enc gets its disk password typed
tools/vm.sh iso packages    # after make rpm: the repository's version in it
tools/vm.sh iso ipc panel open wifi
tools/vm.sh iso shot wifi
tools/vm.sh iso root 'journalctl -b -p err'
tools/vm.sh iso stop
```

Before a test that could break the machine, `backup` copies it while it is off, `restore` puts it back and `backups` lists the copies; on Btrfs the copy takes no time and little space.

`tools/test-boot-unlock.py` tests one password at start in the encrypted machine: every step of turning it on and off and of changing it fails in turn, and the disk must still open after each. Run it after a change to `configs/boot-unlock/`; after a small change give it the scenarios the change touches, as in `tools/test-boot-unlock.py rebind`; its header lists them. It leaves the machine as it was.

## Start time

`tools/boot-log.py` shows where the time of a start goes: when the last starts reached the login, the session and the shell, in a table. `gaps` lists the moments when nothing was logged, with the lines around them, and `lines 14 18 --grep sddm` what was logged between two times. It only reads the journal.

## Cooling

`tools/thermal-log.py 120` samples for two minutes how a laptop cools itself: the fan's speed, its level and the speed it is driven towards, the CPU's temperature, load and frequency, under the power profile, thermald and the Intel DPTF policy shown in its first line. A fan at its top level with the CPU cool is held there by the firmware, not by heat. It only reads.

## Manual checklist

Run through the sections related to a change.

**Bar:** workspaces switch on click and scroll; the clock with the weather opens the calendar; the bell, and the media button while something plays, sit next to it, its title shortened to the free room or left out with only the note; the tray works; status icons open their panels (Wi-Fi, Bluetooth, sound, battery, drives, VPN while connected, displays with an external screen, updates); with two keyboard layouts the active one shows and a click switches it; the logo on the right opens the action center and turns green while it is open; a bar appears and disappears with each monitor.

**Settings, input:** pointer speed and tap to click apply at once and after a new session; with two keyboard layouts the bar shows the active one, `SUPER + CTRL + Space` and a click on it switch and show the new layout's name; a layout found by searching is added, moved up to become the default, removed; with one layout the bar shows none.

**Welcome screen:** opens by itself at a new user's first session and not again; "Select all" and "Select none"; "Next" lists, for each kind of default application, only those installed and those ticked, and a kind left unchosen keeps what it has; the chosen defaults are set after installing, a browser among them for SUPER + B; installed items are marked and cannot be ticked; installing asks for the password once, shows each item's progress, and a failed item (no network, cancelled password) says why and can be installed again; Docker adds the user to the docker group, Zsh becomes the login shell with Oh My Zsh, VS Code finds the keyring; the list opens again from Applications in the settings.

**Wallpaper and shortcuts:** a wallpaper from the appearance settings applies at once and after a new session, and stays while the shell restarts (`systemctl --user restart hyprdora-shell`); "+" sets a picture of one's own, which then shows after HyprDora's; "Set as wallpaper" in Files marks it there too. `SUPER + /` shows the shortcuts in groups, and a binding changed in `binds.lua` shows in it. In Keyboard shortcuts, a click on a default's keys and new ones pressed move it, at once, and the button beside it puts it back; Backspace turns it off, and keys another shortcut has are refused; an application or a command added there starts on its keys.

**Panels:** the bar icon, shortcut, Esc and a click outside all close a panel; bar icons stay clickable while one is open; only one panel is open at a time.

**Sound:** the speaker opens the sound panel with both sections unfolded; in the action center they start folded; volume, mute, readable device names (speakers, headphones after plugging into the jack, Bluetooth name), the volume of each application. A USB or Bluetooth headset never chosen before: a notification asks whether to switch to it, with the headset's icon and a button for the sound alone and one with the microphone, and closes after 10 seconds or when the headset is chosen in the panel; one chosen once becomes the default by itself with no question. A monitor with speakers: its name in the output list while the laptop's speakers play, choosing it moves the sound there and the speakers back, with no row of the panel jumping or changing its name meanwhile, and plugging it in asks. The microphone mute key's light is on while the default microphone is muted, the built-in one or a USB headset's, and follows a change of the default. A monitor with a USB hub or a dock: one sound when it is plugged in, one when it is taken out.

**Wi-Fi:** on/off, connect to saved and new networks, wrong password message, forget, hidden network, metered and trusted settings, a saved network's QR code.

**Bluetooth:** on/off, pair with a code, connect, audio output appears, forget.

**VPN:** import a WireGuard or OpenVPN file, connect, disconnect, traffic counters.

**Drives:** a USB stick and an SD card appear with their partitions; open, safely remove (the drive powers off); a program holding it is named with what it does there (writing, a file open, a folder open in a terminal), and "Close and remove" with a second click closes a player reading a file and removes the drive, but is not offered during a copy; a BitLocker partition unlocks with its password.

**Notifications:** toasts with actions and images; "can be removed safely" and "restore point created" leave nothing in the history; a notification with a `device.*` or `network.*` category is gone after a restart of the shell; history in the panel under the bell (also after a shell restart), Do Not Disturb with a critical notification; opening the panel ends the toasts on screen, and a notification arriving while it is open shows only in its list; toasts wait while the action center is open.

**OSD and power:** volume, brightness and microphone indicators only for one's own changes; lock, suspend; confirmations for logout, restart and power off.

**Lock screen:** a wrong password flashes red; Caps Lock turns the prompt amber; `/help` and its commands; after ten wrong passwords (installed from the ISO) the reason shows under the prompt.

**Administrator prompt:** a `pkexec` command and a software install show the prompt; a wrong password says so; Esc cancels.

**Displays (external monitor needed):** the bar icon appears; the display key (`SUPER + P`) goes through the modes and applies the one it stops at, and Extend brings back the arrangement from before the other modes; presets, drag to a corner and to the center of an edge, 15-second automatic revert, Keep and Revert, unplugging the active screen, layout survives a new session; notifications and the volume indicator on the main screen, an external one unless another is chosen, the brightness indicator on the monitor it changes.

**Battery and brightness:** low and critical warnings; 0% stays readable; keys and slider agree; power profiles and the charge limit from the battery panel.

**Updates:** the bar icon appears with updates; the panel lists them with sizes; installing at restart shows the update screen with counts and progress, then restarts.

**User:** the full name changes with Enter, without a password, and shows beside the lock button in the action center, whose click opens it; a wrong current password says so; a weak new one shows PAM's reason in the shell's language; after a change, the keyring opens by itself at the next login.

**System restore:** the settings category lists snapshots after the password; taking a snapshot; restoring one restarts into it.

**Capture:** `Print`, the `SUPER` shortcut and the action center button open it; area, full screen and window; the overlay is not in the result; the screenshot reaches the clipboard; Edit opens `swappy`; recording shows the bar indicator, stops cleanly and the file plays; hardware encoding is used where available.

**Launcher:** applications by name, without diacritics and with typos; arithmetic such as `2*(3+4)` shows its result; `>` runs a command; web search; a file just made is found by its name, `/` searches files alone, Enter opens one and `Ctrl+Enter` shows it in its folder; the clipboard history searches, pastes and deletes an entry.

**Window overview:** the current workspace's windows with live thumbnails, the workspaces in a strip above; click or Enter to focus, arrows to choose; drag a window onto another workspace.

**Weather and calendar:** hidden without a location; appears after setting one; month scrolling on a touchpad; events of a Nextcloud account and of the offline calendar; adding an event with reminders and repeats; a reminder arrives; deleting one occurrence or the whole series.

**Online accounts:** adding a Nextcloud account opens the browser and finishes after approval; an `http://` address is refused; signing out revokes the app password.

**Languages:** `language` set to `en` and `pl`; dates and day names follow it; a long Polish string does not break a layout.
