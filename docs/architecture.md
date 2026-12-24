# Architecture

For those who change HyprDora's code: its parts, how the shell is laid out, and how it reaches the system. Why the larger choices were made is in the [decisions](decisions/).

HyprDora has three parts:

- **`hyprdora` RPM:** the shell, the Hyprland config and the default configs in `/usr/share/hyprdora`, system files such as the polkit rules and the lock screen's PAM file, and every program the desktop needs as a dependency. Updated by `dnf`. [System files](system-files.md) lists where each file goes.
- **Kickstart and ISO:** repositories, drivers, system services, snapshots and the password limit. Disk layout and the user account are chosen in the installer.
- **First-login step:** user folders and their bookmarks. The shell takes the keyboard layout chosen in the installer by itself, and its welcome screen offers the applications beyond the base system.

User files in `~/.config/hypr` and `~/.config/hyprdora/settings.json` only override the packaged defaults, so package updates never overwrite them.

## Shell

| Folder | Contents |
|---|---|
| `shell/services/` | singletons that read the system's state and act on it: network, sound, drives, updates and so on |
| `shell/modules/` | what is shown: the bar, panels, the action center, the lock screen, the launcher |
| `shell/components/` | controls shared by modules: rows, sliders, buttons, the panel frame |
| `shell/config/` | theme, settings, icons and translations |
| `shell/base/` | `EventSources`, the one place the shell watches the system from, and `Strings`, which writes text into Lua and shell commands so it stays text |
| `shell/scripts/` | Python helpers where QML cannot do the job: Wi-Fi with a password, Bluetooth pairing, the host name, the user's password |
| `shell/i18n/` | translations, one JSON file per language |

Keeping services apart from modules means a change in how a service gets its data does not touch the interface.

### Watching and downloading

Services never start a watch of their own. A process that prints events (`nmcli monitor`, `udisksctl monitor`, `pactl subscribe`), a watched file or a poll goes through `EventSources`, which runs each source once however many listen, only while someone listens, and ends it with the shell. Downloads on a schedule (weather, updates, calendars) go through `ScheduledTask`, which waits for a network and catches up after waking. [Decision 10](decisions/0010-event-sources-and-scheduled-tasks.md) explains why.

### Panels

`Panels` knows which panel is open and on which screen; at most one is. Each bar panel is a `BarPanel`, which loads its contents only while open, so closed panels take no memory, and closes on Esc and on a click outside, on any screen.

### IPC

Keybindings reach the shell through IPC: `qs -c hyprdora ipc call <target> <function>`. Panels open by name through one target, `panel`: `panel toggle sound`, `panel page power` for an action center page, `panel settings displays` for a settings category, `panel launcher clipboard`. No IPC function runs anything as root or returns a secret ([security](security.md)).

## Root actions

Updates installed at restart, system restore and the applications chosen on the welcome screen run as small helpers in `/usr/libexec/hyprdora` through pkexec, so polkit asks for the password; the shell only starts them and shows their progress.

## Updates and firmware

Updates download ahead of the restart that installs them, as a system service, `hyprdora-update-download`, after each refresh of the package cache; the shell only reads how much is left.

Firmware comes from LVFS through `fwupd`: its metadata is refreshed with the package cache, the shell lists what `fwupdmgr get-updates` offers, and the update at restart installs it last before restarting. All of it is downloaded before any is written, as a download may be stopped at any time and a write may not; when a file cannot be downloaded, the update screen offers to try again or to go on without it. Once written, Secure Boot's variables hold at once and the rest is left for the computer to install at the next start.

With one password at start, firmware that may change what the TPM measures, Secure Boot's keys and revocation list and firmware the computer installs at start, is named in a warning before anything starts, and installs only when the user chooses so, through a polkit action of its own that always asks for the password; the rest installs either way. For Secure Boot's keys and revocations, which change PCR 7, `boot-unlock` then binds the TPM with that password to PCR 7 as the next start will measure it, worked out from the firmware's log, and `hyprdora-boot-unlock-settle` removes the old binding at that start. A computer turned off before that binding would ask for the recovery key, so while firmware installs, until the TPM is bound, the update screen has no button to power off and logind refuses to power off or restart.

After an update at restart installs a new kernel, drivers built on the computer (akmods) are built for it before the computer restarts into it, as akmods' own hook skips updates at restart.

## The ISO's packages

The installer checks no package signatures, so packages from outside Fedora come from the ISO itself. `packaging/iso/build-repo.sh` resolves the kickstart's package list against `packaging/iso/repos.repo`, downloads every package from RPM Fusion and the COPR repositories that it needs, with the drivers for every computer the kickstart's `%pre` can pick, and stops if any of them lacks a valid signature from a key in `packaging/keys`. Those keys are pinned in the repository. Fedora's own packages come from the network through metalinks, which carry checksums of the repository metadata. Downloads are kept in `build/iso/work`, so a rebuild fetches only what changed.
