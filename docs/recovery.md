# Recovery

For those who use HyprDora, when something broke or the disk asks for its recovery key. The system part of HyprDora can be returned to an earlier state in one command. Files in the home directory are never changed by it.

## When something breaks

1. If the desktop does not start, press `Ctrl+Alt+F3`. The console shows a reminder of the command before you log in.
2. Log in and run `hyprdora rollback`.
3. Pick a snapshot from the list, usually the one marked *before* the `dnf` command that broke things, and confirm.
4. Let the computer restart.

`hyprdora --help` (or `-h`) lists every command, `hyprdora snapshots` only shows the list, and `hyprdora --version` (or `-v`) shows the installed version. Messages follow the system language: Polish or English, and English for any other language.

## When the disk asks for the recovery key

With one password at start, the TPM opens the disk only while the firmware and Secure Boot are as they were when it was turned on. After a change in the firmware's settings, some firmware updates, or several wrong passwords in a row, which lock the TPM for a while, the start asks for the recovery key instead. Before an update at restart installs firmware that may make it, a warning names it and offers to make a new recovery key first, or to install without it; updates to Secure Boot's keys and revocation list are bound to the next start ahead, so they usually need no key. Type it with or without the dashes; then log in as usual. A notification offers to set one password at start up again, which asks for the recovery key and the password once more, as does Set up again under User in the settings.

Without the recovery key and the TPM the disk cannot be opened by anyone. A new key, which replaces the old one, is made under User in the settings while the TPM still opens the disk.

## How it works

- **Snapshots.** snapper takes one before and one after every `dnf` transaction, and more can be taken by hand from the settings. The daily cleanup keeps the 10 newest (4 for important ones, such as a kernel update) and the first one, of the freshly installed system. They cover only the system subvolume `root`; `/home` is a separate subvolume and is not included.
- **Space.** The cleanup keeps a number of snapshots, as Fedora's own setup does, without btrfs quota: deleting a snapshot under quota makes btrfs rescan its quota groups, which can take minutes and keeps the computer from suspending meanwhile. A system installed with an earlier HyprDora, which set quota up, has it turned off once by the package. Docker data, virtual machine images and Flatpaks live in their own subvolumes, so snapshots leave them out.
- **Protection.** `/etc/dnf/protected.d/hyprdora.conf` protects `hyprdora`, `snapper` and `btrfs-progs`. `dnf` refuses any change that would remove them, which also stops changes that would take the login screen, Hyprland or the shell with them.
- **Rollback.** `hyprdora rollback` needs only `btrfs`, not snapper, because a broken transaction can remove snapper itself. It makes a writable copy of the chosen snapshot, moves the nested subvolumes (the snapshots, Docker data) into it, and puts it in place of `root`. The replaced system is kept as `root.replaced-<date>`, so a rollback can be undone with another one; only the newest replaced system is kept.
- **One password at start.** The disk's keys are not in a snapshot, so the rollback leaves it on or off as it is now, whatever it was when the snapshot was taken. The account's password does return to the snapshot's: if it has changed since, the start still takes the newer one, the login screen asks for the older one, and a notification offers to set one password at start up again. Should the returned system not take the setting, the rollback says so before the restart, to have the disk's password or recovery key at hand.
- **Kernels.** `/boot` is a separate ext4 partition and is not in snapshots. If the newest kernel has no modules in the chosen snapshot, `hyprdora rollback` makes the newest kernel that does the default boot entry.

## Verified

In a virtual machine installed from the ISO: removing SDDM with `dnf` took 316 packages, including snapper, so `snapper undochange` was impossible; the subvolume swap restored the whole system. `hyprdora rollback` removed a package installed after the chosen snapshot, and the system started normally. The kernel case has not been tested.

## Changing the snapshot settings on a running system

`snapperd` keeps the configuration in memory, so `snapper --no-dbus set-config` updates the file but the daemon still shows the old values. Use `snapper set-config` without `--no-dbus`, or restart `snapperd` after editing. The installer runs without the daemon, so it uses `--no-dbus`.
