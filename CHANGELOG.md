# Changelog

What changed for someone using HyprDora, release by release. A change goes under Unreleased in the commit that makes it; at a release, Unreleased becomes the version's section, which is also its GitHub release's notes. Every commit is in the comparison linked under each version.

## Unreleased

[All changes since 0.4.0](https://github.com/gbujanski/HyprDora/compare/v0.4.0...main)

### Added

- The launcher finds files in the home folder by name, under the applications; after a `/` it searches files alone. Enter opens a file, `Ctrl+Enter` shows it in its folder. Hidden files and those a project's `.gitignore` names are left out
- Firmware updates from LVFS, for the computer's firmware, Secure Boot's revocation list, disks, docks and other devices whose makers publish there, are listed with the other updates and install on the way to Update and restart or Update and power off; urgent ones show at once. On battery, firmware that needs the charger waits for a later update. With one password at start, firmware after which the disk may ask for its recovery key is named first, with the choice to install everything, install without it, make a new recovery key or cancel; an update to Secure Boot's keys or revocation list then binds the disk to the next start with the password typed for the update, so the start usually still asks for the password. When some firmware cannot be downloaded, the update can go on without it. While firmware installs, the computer cannot be powered off or restarted from the desktop.
- A charge limit in the battery panel, on laptops whose battery has one: the battery stops charging at the level set in the firmware, or at 80%, which spares it while the laptop stays plugged in
- Notifications' pop-ups are hidden from others while the screen is shared, and from screenshots and recordings: a black box takes their place on a shared monitor, and nothing shows on a shared workspace. A switch under Notifications and under Privacy turns it off
- Privacy in the settings, with a switch for the clipboard history, which turned off also removes what it held, and one for sending the clipboard to the phones paired through KDE Connect, which shows once a phone is paired. The history's switch works from the first login after the update. Another turns off the list of recently used files and removes it
- Intel's thermal daemon runs on Intel computers, keeping the processor to the cooling policy and power limits the laptop's maker set

### Changed

- The location is turned on and off under Privacy, for the whole system, with a list of what uses it. The automatic time zone no longer turns it on by itself, and keeps its own setting while the location is off
- App permissions moved into Privacy
- Online accounts take one account for each provider: with a Nextcloud account signed in, adding another is no longer offered
- An online account whose address in `settings.json` is an `http://` one is left out, and a notification says so; only https is supported
- Installing updates at restart goes on below the start's lines, showing the package being installed, and ends in a line that the updates are installed; with a laptop and a larger monitor, the update's messages no longer sit off the laptop's screen
- Laptops whose Intel IPU6 camera sits behind Intel's Visual Sensing Controller start faster, the Dell Latitude 7340 by about 12 seconds; the camera is ready shortly after the desktop rather than before it

### Fixed

- Available updates could be missing from the list, HyprDora's own and security ones too, when `dnf` had once been used without `sudo`: the list came from that user's older package data
- Updates no longer lists a package that only replaces an installed one, which installing updates leaves as it is, such as ONLYOFFICE's paid edition beside the free one; the count no longer stays after everything is installed
- The right password at the lock screen, or for a secret note, clears the count of wrong ones, so only ten in a row lock the account; before, mistakes made between unlocks added up
- The magnifier keeps the magnification chosen when the shell starts and after quick steps with its shortcuts; before, it could end up at another one, and it went off for a moment at the start
- When the shell stops behind a lock screen that is not the session's first, the login screen comes back as it should, rather than Hyprland's message about a dead lock screen
- When an earlier password or key of the disk could not be removed and still opens it, a notification says so, during Do Not Disturb too; before, only the settings did, and closing them lost the message
- Signing out of a Nextcloud account no longer passes over an app password that may still work: when the keyring is locked or does not answer, the account stays, to try again, and a notification says so; when the password is gone from the keyring, a notification says to remove the access on the server
- An app password from Nextcloud that the keyring does not take is revoked on the server; before, it stayed valid there and nothing said so

### Security

- What is marked as a password when copied, as by KeePassXC, or a secret note or the disk's recovery key copied in the shell, is no longer sent to the paired phone, which KDE Connect did by default
- With one password at start, wrong passwords at the lock screen count towards the limit of ten from the first one; before, none counted until `sudo` or an administrator prompt had been used since the start
- Text from outside, such as a clipboard entry, is always shown plain: one with an HTML image in it could make the shell load that image, from the network too, as soon as it was listed
- A notification's icon or picture at a web address is no longer fetched, which told that server that the notification was shown; the application's own icon shows instead, or a bell. The shell's IPC no longer gives the titles and texts of notifications
- A calendar event whose title looks like an option of a command, as one in an invitation or a shared calendar can, no longer makes its reminder seem to come from another application or keeps it from showing

## 0.4.0 (2026-12-14)

One password at start, external monitors and their brightness, a Wi-Fi hotspot, application permissions, own keyboard shortcuts and accessibility.

### Added

- Own keyboard shortcuts in the settings: a default's keys changed or turned off, and shortcuts that start an application or a command
- An emoji picker on SUPER + period, with skin tones
- A search in the settings
- The user in the settings: the full name, shown in the action center, and the password, which the keyring follows
- Recently used files in the launcher
- Accessibility: a magnifier, the text size, which the shell takes at once, and the pointer size
- The touchpad off while a mouse is plugged in, and the touchpad key
- More mouse, touchpad and keyboard settings; notifications per application; date and time settings with a 12-hour clock; sound balance and volume above 100%
- A saved Wi-Fi network shared with a phone as a QR code, with its password under it
- System sounds, each with its own switch under Sound: the volume keys, a screenshot, USB devices, with one sound for all that come with a dock, the charger, a low battery, and notifications, which start off
- What closing the lid does, and the laptop's screen off while the lid is closed with a monitor
- An external monitor's brightness: a slider for each monitor in the action center, the brightness keys on the screen with the active window, and dimming when idle
- A Wi-Fi hotspot on the Wi-Fi page, sharing a cable's or a phone's connection: named after the computer, with a random password, both changeable, and a QR code for a phone to join; a saved hotspot made elsewhere without a password gets one when it is turned on, and one turned on outside the shell gets a warning and a button to secure it
- App permissions in the settings: for each Flatpak application the camera, the location, its notifications and running in the background, and its sound with the microphone, all devices and folders, each of which can be taken away
- An automatic time zone under Date and time, which follows the computer when it travels and says so in a notification; it needs the location, which has its own switch under App permissions
- A main screen in the display settings, an external monitor unless another is chosen: notifications and the volume, keyboard and microphone indicators show there, the brightness indicator on the monitor it changes
- Automatic screen brightness on a laptop with a light sensor, on by default: the screen follows the light around it, and your own change of brightness is remembered for that light. The screen slider's icon shows an A while it does, struck through while it is off, and a click on it turns it on or off; a button in the display settings forgets your changes
- A question when a sound device you have never chosen is connected, such as a USB headset: switch to it, with or without its microphone, or leave it, as it closes by itself after 10 seconds. A device chosen once is switched to by itself the next time
- One password at start, under User in the settings, on an encrypted disk with a TPM 2.0: the account's password opens the disk, logs in and opens the keyring, with a recovery key, shown once, for when the TPM refuses; a new password in the settings follows. It limits the TPM to about 150 wrong passwords a day, a limit nothing on the laptop can reset
- The display mode key, `Fn + F8` on many laptops, or SUPER + P: each press moves on through laptop only, external only, mirror and extend, and the one it stops at applies after a moment

### Changed

- Applications get the location only once it is turned on under App permissions, and it starts off; programs are no longer asked about one by one in a notification
- Changing the time zone no longer asks for the administrator password
- Changing the volume turns muting off, with the keys, a slider or the scroll wheel on the speaker icon; the microphone's slider does the same for the microphone
- A Flatpak application's permission to run in the background is now Allow, Ask or Forbid, so one allowed or forbidden can go back to being asked each time; it is set under App permissions rather than Startup apps
- The shell shows as `hyprdora-shell` rather than `qs` in a process list such as `top` or `btop`
- The wallpaper takes about 55 MB less memory, is sharp on every monitor, and stays while the shell restarts
- The phone connects through KDE Connect only on a network marked trusted, switched on under a saved Wi-Fi network's more options or on the wired connection's page; mark your home network after updating
- The playing title in the bar takes only the room left free and never runs under the icons on either side; with too little room only the note shows, and the title is in its tooltip
- The VPN automation names its networks as those that disconnect the VPN, without assuming they are at home; choose them again after updating, as those chosen before are not taken over
- A saved Wi-Fi network shows only disconnect and more options beside its name; metered, trusted, sharing, IP settings and forgetting unfold under it with their names
- A setting's choices unfold under it on a click, rather than in a third panel opened by hovering, so they fit at any text size, and unfolding one folds the others; an application's notification mode under Notifications does the same
- After an update that brings a new kernel, drivers such as the FaceTime camera's or Broadcom Wi-Fi's are built while the update installs, before the restart, rather than holding up the first start of the new kernel
- A note opens ready to type in, with its Markdown behind the eye button; Save (or Ctrl + S) keeps a change. Leaving a note with changes, by Cancel, Esc, a click outside, or another tab or panel, asks whether to save or discard them, or to keep editing. What was typed and not saved stays as the note's draft, marked in the list, when the session ends or the monitor goes away; a secret note's draft stays in the keyring
- Pseudotile is SUPER + CTRL + P, as SUPER + P is the display mode now
- The start reads as one screen: the disk password is a line of the boot log, which goes on from it and ends with "starting desktop" where the same password logs in. The login and lock screens have the same bold font and layout, and say whether they ask for the login or the password

### Fixed

- The boot screen asks for the disk password in two words instead of a sentence that ran off the screen
- The boot screen is centered on every monitor when an external one is connected, its cursor shows, and its last line no longer comes seconds too early after a disk password
- Installed from COPR onto a minimal Fedora, HyprDora brings the firmware for Wi-Fi, sound, graphics and cameras, without which the Wi-Fi card stayed off
- A keyboard light with a few levels changes a level at a time: its slider stops at each and the keys step through them, where before the first quarter of the slider and a key pressed from off did nothing; the laptop's own key for it shows in the action center too
- A USB microphone or sound card shows its own name in the sound panel rather than "Microphone" or "Speakers"; the built-in card's devices are called built-in speakers and microphone, and what is plugged into its jack wired headphones and microphone
- A panel open on one monitor closes on a click on another, as on its own screen, and its button on the other monitor's bar moves it there
- An application given a workspace of its own opens there also when its windows go by another name than its desktop entry says, as with Zen from Flathub, which opened on the workspace in view
- The three-finger swipe goes to the workspace next by number, even an empty one, so it no longer stops on workspace 3 once the windows on 1 and 2 are closed
- A computer without a Wi-Fi card says so in the Wi-Fi tile and page, rather than searching for networks for ever, and its bar has no Wi-Fi icon
- Buttons such as Apply and Cancel that appear in a long page of settings scroll into view rather than staying below the edge, and an arrow at the top or bottom shows there is more to scroll to
- A panel such as the action center closes when its screen's scale or resolution changes, rather than staying laid out for the old size; the prompt to keep the new settings stays
- The low-battery warning comes once below each level rather than again every minute or two, and plugging in closes every warning on screen
- A long note or event description follows the cursor while typing, and shows a scroll bar
- A text field takes a click anywhere in its frame, not only on its line of text
- The shell starts again when NetworkManager comes back after a restart, once the screen is unlocked if it was locked
- Pairing a Bluetooth device that asks for a code works again after the Bluetooth service restarts, without closing the Bluetooth page
- A keyboard or touchpad name with a quote in it no longer breaks the input settings Hyprland reads
- The camera indicator no longer shows while WirePlumber merely offers the camera, as on laptops with an Intel IPU6 camera; it names the application that takes the camera through PipeWire, and the screen indicator names the application that shares the screen
- A monitor's speakers, over HDMI, DisplayPort or USB-C, are in the sound panel by the monitor's name, and plugging the monitor in asks whether to switch to them; on a laptop's built-in sound card they were missing while its own speakers played. Should a change of output fail, the output from before comes back and the panel says so
- The display settings show the current refresh rate rather than "None" on a monitor whose exact rate differs a little from the one it lists
- The screen no longer dims, locks or goes to sleep while a video plays in a browser, or while another application asks for the screen to stay on; with a `~/.config/hypr/hypridle.conf` of your own, add `ignore_dbus_inhibit = true` to its `general` section
- A secret note's unsaved changes are no longer lost when the keyring's unlock prompt is cancelled, also once the note hides or the calendar closes: they then stay until the session ends or the keyring takes them. The calendar steps aside while that prompt waits for a save, which it covered before, and comes back with the note open if the save was refused, its text hidden if the password no longer counts
- External only in the display settings keeps the laptop's screen off once confirmed, where it came back on at once; Mirror works straight after it, and Extend brings back your own arrangement of the screens
- Setting the current wallpaper again after its picture was changed shows the new picture
- The power page offers Update and restart and Update and power off only when a package has an update; a Flatpak application alone needs no restart
- The light of the microphone mute key is on while the microphone in use is muted, a USB or Bluetooth one too; before, it did not change

### Security

- The SSH server is off on a new installation; `sudo systemctl enable --now sshd` turns it on
- The file manager no longer looks for Windows computers on the network, which left a service listening until logout; a share opens at `smb://address`
- The calendar sends the account's app password only to its own server over https: a path or a redirect that leads elsewhere is refused
- A note made secret starts without a title and asks for one: before, its first line stayed readable as the title, even when it was the password itself. Check the titles of notes made secret earlier
- A copied secret's checksum, from which a short password could be guessed, no longer shows for a moment to other accounts on the computer
- A copied secret, such as a secret note or the disk's recovery key, leaves the clipboard after 30 seconds even when the shell restarts meanwhile; before, it then stayed there

[All changes](https://github.com/gbujanski/HyprDora/compare/v0.3.0...v0.4.0)

## 0.3.0 (2026-11-30)

The calendar with tasks and notes, the phone, startup applications and application workspaces.

### Added

- Notes beside the calendar, on SUPER + N, with secret notes kept in the keyring; text selectable and copied without editing
- The calendar's Day, Tasks and Notes tabs; tasks from Nextcloud, with subtasks, dates and notes
- Date and time fields to type or pick, with a month and time wheels
- The phone through KDE Connect, with its own window and tray icon
- Startup apps: applications start at login, and the list can be changed in the settings; Flatpak applications may start at login and run in the background, each allowed or not in the settings
- Application workspaces: an application's first window opens on its own workspace
- Window keybindings: fullscreen, maximize, floating, center, pin, move and resize
- Settings for animations and for idle on battery and on mains power; wired connection and IP settings

### Changed

- A full-screen welcome screen; HyprDora's updates first in the list, with what is new
- GNOME applications take the shell's accent

### Fixed

- The boot splash stays while drivers build after a kernel update
- Snapshots without btrfs quota, which kept the computer from suspending while snapshots were deleted
- The lid no longer wakes the laptop after idle sleep

[All changes](https://github.com/gbujanski/HyprDora/compare/v0.2.0...v0.3.0)

## 0.2.0 (2026-11-24)

Updates download in the background, so updating at power off or restart only installs them.

### Added

- Updates download in the background after each refresh of the package cache, on AC power and off metered networks
- Updates settings: how often to look, a pause until restart, for hours or days, or for good, and a check now

### Fixed

- Scheduled tasks (updates, weather, calendars) run over a wired connection too
- Flatpak updates show where Fedora's own Flatpak remote is set up

[All changes](https://github.com/gbujanski/HyprDora/compare/v0.1.1...v0.2.0)

## 0.1.1 (2026-11-24)

Fixes to the update screen, the boot splash and the ISO.

### Fixed

- Update screen: a spinner while updates prepare and download
- Boot splash: the cursor blinks while updates install; akmods' driver builds show in the splash's style and are hidden once done
- ISO: the install starts by default, rather than the medium check
- Quieter first start; the install from COPR is recorded

[All changes](https://github.com/gbujanski/HyprDora/compare/v0.1.0...v0.1.1)

## 0.1.0 (2026-11-24)

The first release: the shell, the Hyprland config in Lua, the packages in COPR and an ISO to build oneself.
