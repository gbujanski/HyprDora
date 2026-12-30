# Testing

For those who change HyprDora: how a change is tried without touching one's own system, and the checklist for trying it by hand. Agents follow the `nested-test` and `vm-test` skills in `.agents/skills/`.

Every change passes `make lint` and `tools/run-tests.py`, and the Lua config `Hyprland --verify-config --config hypr/init.lua`. The shell is tried in a nested session, a whole system in a test machine, and what neither shows by hand.

## Nested session

`tools/nested-test.sh NAME BODY` starts a nested Hyprland with the shell from the repository, runs a short bash file against it, and closes it, in a few seconds. It runs in a sandbox (`bwrap`) that cannot reach the computer: no system bus, network, sound, devices or processes of the session, and every file read-only but the results in `build/test/NAME`. Its window opens on workspace 10, out of sight.

```bash
cat > /tmp/sound.sh <<'EOF'
q panel open sound; sleep 1.5
grim "$T/shots/sound.png"
W -k Escape; sleep 1
echo "open after Esc: '$(q panel current)'"
EOF
tools/nested-test.sh sound /tmp/sound.sh
```

`q` calls the nested shell's IPC, `W` types or presses keys, and `$T` is the result folder. The script's header lists what else a test can have: settings to start with, a keyring, monitors, a battery or a weather server of its own.

## Test machines

`tools/vm.sh KIND COMMAND` installs and runs a whole system in QEMU, for what a nested session cannot show: from COPR on a minimal Fedora (`copr`), from the ISO (`iso`), or onto an encrypted disk with Secure Boot and a TPM (`enc`). QEMU runs in a sandbox that writes only to its own folder, and a command for the machine is refused unless the machine itself answers. The disk and logs stay in `build/vm/KIND`; the script's header lists the commands.

```bash
tools/vm.sh iso install     # after make iso
tools/vm.sh iso start       # returns once it answers
tools/vm.sh iso packages    # after make rpm: the repository's version in it
tools/vm.sh iso shot wifi   # its screen, in build/vm/iso/shots
tools/vm.sh iso script root x.sh   # a script of this computer, run in it
tools/vm.sh iso stop
```

## Automated tests

A fix comes with a test that fails before it and passes after, a feature with tests of what it does, so that a later change cannot break either unnoticed. Each is written at the lowest layer that shows the real behaviour:

| Layer | Where | What it tests | Run by |
|---|---|---|---|
| unit | `tests/unit/tst_NAME.qml` | plain logic in the shell's own `.js` files, with Qt Quick Test and no screen | `make test` |
| integration | `tests/integration/NAME.sh` | the shell in a [nested session](#nested-session) | `make test-integration` |
| system | `tools/test-*.py` below | a whole system, in the `enc` [test machine](#test-machines) | `make test-system`; long, as the firmware test alone takes about 4 minutes a scenario |

`tools/run-tests.py` runs the tests that cover the files changed since the last commit, or the layers and files it is given. Which test covers which files stands in `tests/covers.toml`, where a new test is added; those that take long are only named, to be run by hand. `tools/for-change.py` says the same without running anything, with the rules for the files and the workarounds in them, also for files not changed yet. For a change `tools/run-tests.py` lists each test with the changed files it covers, and the files without one; covered means that the test is named for the file, not that it runs all of its code. Beside that it prints one line when all passed, otherwise each test that failed and why. A test that could not start, took too long or checked nothing counts as failed.

A test of a whole system keeps its log in `.log/`, one file for each test, written anew at each run: every step and what it printed, with the time. A step that prints nothing for 15 minutes is noted there as stuck and left running, so that the machine can be looked at.

CI runs the unit and integration tests on every push. Its machines have no graphics card, so `tools/headless-session.sh` starts a bare Hyprland there on the kernel's virtual screen (`vkms`), in which the nested sessions open their window. The tests of a whole system need a test machine, so CI leaves them out.

An integration test is a body for `tools/nested-test.sh` in which `is WHAT EXPECTED COMMAND` makes a check, waiting up to 5 seconds for the command to print what is expected. `nothing WHAT COMMAND` checks that a command prints nothing, reading it once: notes such as `opened` are emptied as they are read, so `is` would find them empty on its second try. An error in the shell's log fails the test as well.

```bash
# shellcheck shell=bash
q panel open sound
is "the sound panel opens" sound q panel current
W -k Escape
is "Escape closes it" "" q panel current
```

The tests that are scripts of their own:

| Test | What it checks |
|---|---|
| `tools/test-sandbox-guard.py` | what keeps a coding agent off the computer: the commands its hook refuses and lets through, and that the settings still have the sandbox, the refusal of edits outside the repository and the question before those in `tools/`; part of `make lint` |
| `tools/test-confine.py` | that a nested test draws on the kernel's virtual screen only where there is no real one; part of `make lint` |
| `tools/test-for-change.py` | what `tools/for-change.py` names for a change, and that `tests/covers.toml` is complete; part of `make lint` |
| `tools/test-pre-commit.py` | that the hook before a commit checks what is committed and stops what fails; part of `make test` |
| `tools/test-lint-changed.py` | that `make lint-changed` names the changed files a linter reads and those none does; part of `make test` |
| `tools/test-make-rpm.py` | that `make rpm` keeps its temporary files in `TMPDIR` when that is set; part of `make test` |
| `tools/test-vm-script.py` | that `tools/vm.sh KIND script` runs a script with its arguments, as the right user, and gives back its exit status, and that a restart gives `sudo` the account's password and types the one for the start; no machine is started; part of `make test` |
| `tools/test-vm-log.py` | the log that the tests in the `enc` machine keep: each step with its time, and a stuck one noted; no machine is started; part of `make test` |
| `tools/test-run-tests.py` | that `tools/run-tests.py` reports a failure as one, names the files each test covers, and keeps unit tests in a sandbox; part of `make test`, with `integration` for nested tests too |
| `tools/test-boot-unlock.py` | one password at start: each step of turning it on, off and changing it fails in turn, and the disk must still open; in the `enc` machine |
| `tools/test-firmware-binding.py` | the same through a real Secure Boot update; in the `enc` machine with one password at start turned on, as its header says |
| `tools/test-lock.py` | the lock screen and the administrator prompt: the count of wrong passwords they share with `sudo`, the limit and its end, which administrator actions ask for the password and for how long it is kept, Esc giving up, and the login screen coming back when the shell stops or crashes behind a lock, and the shell coming back after a crash without one; in the `enc` machine, after `make rpm` |
| `tools/test-password.py` | a changed password: the form in the settings refusing a wrong current one and a weak new one, then the new one reaching the lock screen, `sudo`, the keyring and one password at start across a restart; a password changed with `passwd` bringing back the login screen and the notice to set one password at start up again; and none of the made-up passwords left in the journal or in files; in the `enc` machine, after `make rpm` |
| `tools/test-restart.py` | what stays over a restart: settings chosen in the shell, the output with its volume and mute, the time zone, a shortcut of the user's own and notes, a secret one's text read from the keyring, while the clipboard's history is gone; and neither a secret note's text nor a text copied left in the journal or in files; in the `enc` machine, after `make rpm` |
| `tools/test-secrets.py` | that none of these is left in the journal or in files under `/tmp`, `/var`, `/run`, `/home` and `/root`: wrong passwords at the lock screen, `sudo` and the administrator prompt, an encrypted drive's, a Wi-Fi network's, the hotspot's, a WireGuard file's keys, a Nextcloud account's app password and a new recovery key; and that NetworkManager keeps no wrong or replaced one; the account's own password is not looked for; in the `enc` machine, after `make rpm` |
| `tools/test-hotspot.py` | a saved hotspot that is open or has old ciphers comes out with WPA2; in the `enc` machine, or any that runs |

## Measuring

`tools/boot-log.py` shows where the time of a start goes, `tools/thermal-log.py` how a laptop cools itself. Both only read.

## Manual checklist

Run through the sections related to a change.

### Bar

Workspaces switch on click and scroll; the clock with the weather opens the calendar; the bell, and the media button while something plays, sit next to it, its title shortened to the free room or left out with only the note; the tray works; status icons open their panels (Wi-Fi, Bluetooth, sound, battery, drives, VPN while connected, displays with an external screen, updates); with two keyboard layouts the active one shows and a click switches it; the logo on the right opens the action center and turns green while it is open; a bar appears and disappears with each monitor.

### Settings, input

Pointer speed and tap to click apply at once and after a new session; with two keyboard layouts the bar shows the active one, `SUPER + CTRL + Space` and a click on it switch and show the new layout's name; a layout found by searching is added, moved up to become the default, removed; with one layout the bar shows none.

### Welcome screen

Opens by itself at a new user's first session and not again; "Select all" and "Select none"; "Next" lists, for each kind of default application, only those installed and those ticked, and a kind left unchosen keeps what it has; the chosen defaults are set after installing, a browser among them for SUPER + B; installed items are marked and cannot be ticked; installing asks for the password once, shows each item's progress, and a failed item (no network, cancelled password) says why and can be installed again; Docker adds the user to the docker group, Zsh becomes the login shell with Oh My Zsh, VS Code finds the keyring; the list opens again from Applications in the settings.

### Wallpaper and shortcuts

A wallpaper from the appearance settings applies at once and after a new session, and stays while the shell restarts (`systemctl --user restart hyprdora-shell`); "+" sets a picture of one's own, which then shows after HyprDora's; "Set as wallpaper" in Files marks it there too. `SUPER + /` shows the shortcuts in groups, and a binding changed in `binds.lua` shows in it. In Keyboard shortcuts, a click on a default's keys and new ones pressed move it, at once, and the button beside it puts it back; Backspace turns it off, and keys another shortcut has are refused; an application or a command added there starts on its keys.

### Panels

The bar icon, shortcut, Esc and a click outside all close a panel; bar icons stay clickable while one is open; only one panel is open at a time.

### Sound

The speaker opens the sound panel with both sections unfolded; in the action center they start folded; volume, mute, readable device names (speakers, headphones after plugging into the jack, Bluetooth name), the volume of each application. A USB or Bluetooth headset never chosen before: a notification asks whether to switch to it, with the headset's icon and a button for the sound alone and one with the microphone, and closes after 10 seconds or when the headset is chosen in the panel; one chosen once becomes the default by itself with no question. A monitor with speakers: its name in the output list while the laptop's speakers play, choosing it moves the sound there and the speakers back, with no row of the panel jumping or changing its name meanwhile, and plugging it in asks. The microphone mute key's light is on while the default microphone is muted, the built-in one or a USB headset's, and follows a change of the default. A monitor with a USB hub or a dock: one sound when it is plugged in, one when it is taken out.

### Wi-Fi

On/off, connect to saved and new networks, wrong password message, forget, hidden network, metered and trusted settings, a saved network's QR code.

### Bluetooth

On/off, pair with a code, connect, audio output appears, forget.

### VPN

Import a WireGuard or OpenVPN file, connect, disconnect, traffic counters.

### Drives

A USB stick and an SD card appear with their partitions; open, safely remove (the drive powers off); a program holding it is named with what it does there (writing, a file open, a folder open in a terminal), and "Close and remove" with a second click closes a player reading a file and removes the drive, but is not offered during a copy; a BitLocker partition unlocks with its password.

### Notifications

Toasts with actions and images; "can be removed safely" and "restore point created" leave nothing in the history; a notification with a `device.*` or `network.*` category is gone after a restart of the shell; history in the panel under the bell (also after a shell restart), Do Not Disturb with a critical notification; opening the panel ends the toasts on screen, and a notification arriving while it is open shows only in its list; toasts wait while the action center is open.

### OSD and power

Volume, brightness and microphone indicators only for one's own changes; lock, suspend; confirmations for logout, restart and power off.

### Lock screen

A wrong password flashes red; Caps Lock turns the prompt amber; `/help` and its commands; after ten wrong passwords (installed from the ISO) the reason shows under the prompt.

### Administrator prompt

A `pkexec` command and a software install show the prompt; a wrong password says so; Esc cancels.

### Displays (external monitor needed)

The bar icon appears; the display key (`SUPER + P`) goes through the modes and applies the one it stops at, and Extend brings back the arrangement from before the other modes; presets, drag to a corner and to the center of an edge, 15-second automatic revert, Keep and Revert, unplugging the active screen, layout survives a new session; notifications and the volume indicator on the main screen, an external one unless another is chosen, the brightness indicator on the monitor it changes.

### Battery and brightness

Low and critical warnings; 0% stays readable; keys and slider agree; power profiles and the charge limit from the battery panel.

### Updates

The bar icon appears with updates; the panel lists them with sizes; installing at restart shows the update screen with counts and progress, then restarts.

### User

The full name changes with Enter, without a password, and shows beside the lock button in the action center, whose click opens it; a wrong current password says so; a weak new one shows PAM's reason in the shell's language; after a change, the keyring opens by itself at the next login.

### System restore

The settings category lists snapshots after the password; taking a snapshot; restoring one restarts into it.

### Capture

`Print`, the `SUPER` shortcut and the action center button open it; area, full screen and window; the overlay is not in the result; the screenshot reaches the clipboard; Edit opens `swappy`; recording shows the bar indicator, stops cleanly and the file plays; hardware encoding is used where available.

### Launcher

Applications by name, without diacritics and with typos; arithmetic such as `2*(3+4)` shows its result; `>` runs a command; web search; a file just made is found by its name, `/` searches files alone, Enter opens one and `Ctrl+Enter` shows it in its folder; the clipboard history searches, pastes and deletes an entry.

### Window overview

The current workspace's windows with live thumbnails, the workspaces in a strip above; click or Enter to focus, arrows to choose; drag a window onto another workspace.

### Weather and calendar

Hidden without a location; appears after setting one; month scrolling on a touchpad; events of a Nextcloud account and of the offline calendar; adding an event with reminders and repeats; a reminder arrives; deleting one occurrence or the whole series.

### Online accounts

Adding a Nextcloud account opens the browser and finishes after approval, and adding another is then no longer offered; an `http://` address is refused; signing out revokes the app password and offers adding one again.

### Languages

`language` set to `en` and `pl`; dates and day names follow it; a long Polish string does not break a layout.
