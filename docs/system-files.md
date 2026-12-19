# System files

For those who change HyprDora or look for what it put on their system: the files the packages install outside the home directory, and what each does. The user's own files are in [configuration](configuration.md).

The session needs no files in the home directory. User files in `~/.config/hypr` and `~/.config/hyprdora` are optional and override the defaults.

## Shell and session

| Path | Contents |
|---|---|
| `/usr/share/hyprdora` | shell, Hyprland config, default configs, wallpapers |
| `/etc/xdg/quickshell/hyprdora` | link that lets `qs -c hyprdora` find the shell |
| `/usr/libexec/hyprdora/hyprdora-shell` | link to `quickshell`, so the shell's process is named `hyprdora-shell` in `top` and `btop` |
| `/usr/share/wayland-sessions/hyprdora.desktop` | login session, which starts Hyprland with the packaged config |
| `/usr/lib/systemd/user/hyprdora-session.target` | activates `graphical-session.target`, which portals depend on |
| `/usr/lib/systemd/user/hyprdora-shell.service` | runs the shell and restarts it after a crash |
| `/usr/lib/systemd/user/hyprdora-portal.service` | runs the portal backend for the session, which draws the wallpaper, and restarts it after a crash |
| `/usr/libexec/hyprdora/shell-start`, `shell-stopped` | start the shell with the chosen icon theme; end the session if the shell stops while the screen is locked |
| `/usr/libexec/hyprdora/hyprdora-portal`, `/etc/xdg/xdg-desktop-portal/hyprland-portals.conf` | HyprDora's portal backend: draws the wallpaper, so it stays while the shell restarts; takes a wallpaper set from an application, and the accent color for libadwaita applications, Flatpaks among them, which xdg-desktop-portal-gtk does not give; keeps the screen on while an application asks for it, such as a browser playing a video; the portal choice that enables it |
| `/usr/libexec/hyprdora/calendar` | calendar helper: the offline calendar and Nextcloud accounts |

## Start, login and lock

| Path | Contents |
|---|---|
| `/usr/share/plymouth/themes/hyprdora`, `/usr/libexec/hyprdora/boot-theme`, `/usr/lib/dracut/modules.d/46hyprdora-splash`, `/usr/lib/dracut/dracut.conf.d/90-hyprdora.conf` | boot splash and its font, the hidden GRUB menu, and drivers kept out of the initramfs |
| `/usr/lib/systemd/system/akmods.service.d/hyprdora-splash.conf`, `/usr/lib/systemd/system/dnf5-offline-transaction.service.d/hyprdora-drivers.conf`, `/usr/libexec/hyprdora/offline-drivers` | drivers for a new kernel built during the update at restart, and akmods' message on the boot splash hidden once a driver has been built |
| `/usr/share/sddm/themes/Hyprdora`, `/etc/sddm.conf.d/hyprdora.conf` | login screen |
| `/etc/pam.d/hyprdora-lock` | the lock screen's password check, the same as the console login |
| `/usr/libexec/hyprdora/boot-unlock`, `/usr/share/polkit-1/actions/org.hyprdora.boot-unlock.policy`, `/usr/share/polkit-1/rules.d/10-hyprdora-boot-unlock.rules`, `systemd-cryptsetup@.service.d/50-hyprdora-keyring.conf` | one password at start, turned on in the settings: the disk opened through the TPM with the account's password, which SDDM then logs in with; turned on, it writes `/etc/crypttab`, `/etc/pam.d/sddm-autologin`, `/etc/pam.d/sddm-greeter`, `/etc/sddm.conf.d/zz-hyprdora-boot-unlock.conf` and `/etc/systemd/system/sddm.service.d/hyprdora-boot-unlock.conf`, and turned off, puts them back, with a new disk password in place of the TPM and the recovery key (see [security](security.md#one-password-at-start)) |
| `/usr/lib/systemd/system/hyprdora-hint.service` | writes the reminder of `hyprdora --help` for the console login screen and SSH at boot, in the system language |

## Updates and software

| Path | Contents |
|---|---|
| `/usr/libexec/hyprdora/offline-update`, `firmware-updates`, `system-restore`, `install-extras` | updates installed at restart, with the firmware fwupd would install then, system restore from the settings, and the applications chosen on the welcome screen; run as root through pkexec, with their polkit actions in `/usr/share/polkit-1/actions` |
| `/usr/share/hyprdora/configs/extras`, `/usr/share/hyprdora/keys` | the welcome screen's catalog and the repositories it adds, and the signing keys pinned for them |
| `/usr/libexec/hyprdora/not-metered`, `/usr/lib/systemd/system/dnf5-makecache.service.d/hyprdora-metered.conf` | the package cache is not refreshed on a metered network |
| `/usr/libexec/hyprdora/update-download`, `/usr/lib/systemd/system/hyprdora-update-download.service`, `dnf5-makecache.service.d/hyprdora-download.conf` | updates download in the background after each refresh of the package cache, on AC power and off metered networks, so updating at power off or restart only installs them; packages already installed are removed from the cache on the next run |
| `dnf5-makecache.service.d/hyprdora-firmware.conf` | fwupd's firmware metadata from LVFS refreshed with the package cache, so it keeps to the same interval, pause and metered networks; Fedora's `fwupd-refresh.timer` stays off |
| `/usr/libexec/hyprdora/update-settings`, `update-check`, `updates-allowed`, `/usr/share/polkit-1/actions/org.hyprdora.update-settings.policy`, `dnf5-makecache.service.d/hyprdora-pause.conf` | the Updates settings: how often to look for updates, a pause, and whether updates download in the background, kept in `/etc/hyprdora/updates.conf` (with a timer drop-in in `/etc/systemd/system/dnf5-makecache.timer.d`, and `/run/hyprdora/updates-paused` for a pause until restart), changed with the administrator password; while paused, nothing refreshes or downloads. Check now refreshes the package cache without a password |

## Recovery

| Path | Contents |
|---|---|
| `/usr/bin/hyprdora` | recovery tool: `hyprdora rollback`, `hyprdora --help` (see [recovery](recovery.md)) |
| `/etc/dnf/libdnf5-plugins/actions.d/hyprdora-snapper.actions` | a snapshot before and after every `dnf` transaction |
| `/etc/dnf/protected.d/hyprdora.conf` | stops `dnf` from removing HyprDora, snapper or `btrfs-progs` |

## Security and power

| Path | Contents |
|---|---|
| `/usr/share/polkit-1/rules.d/10-hyprdora-software.rules` | installing and removing software asks for the password (see [security](security.md)) |
| `/usr/lib/sysctl.d/60-hyprdora-ptrace.conf` | a program may read only the memory of programs it started (see [security](security.md)) |
| `/usr/lib/systemd/system-sleep/hyprdora-lid-wake` | while the computer sleeps with the lid open, the lid does not wake it: some laptops, such as the MacBook Air 7,2, report a lid event seconds after sleeping and woke at once |
| `/usr/lib/systemd/logind.conf.d/50-hyprdora.conf` | stops logind from powering off on a press of the power button |

## Look and default applications

| Path | Contents |
|---|---|
| `/usr/share/glib-2.0/schemas/90_hyprdora.gschema.override` | GTK defaults: dark theme, green accent, icons, cursor; GNOME Software without its own updates |
| `/usr/share/nautilus-python/extensions/hyprdora.py` | "Open in Terminal" in Nautilus |
| `/etc/xdg/mimeapps.list`, `/etc/xdg/xdg-terminals.list`, `/etc/alacritty/alacritty.toml` | default applications, terminal and its settings |
| `/etc/xdg/hyprland-mimeapps.list`, `/usr/libexec/hyprdora/editor-types` | every text file type (Markdown, JSON, scripts, source code) opens in the text editor; written from the MIME database at install and whenever it changes, leaving out tables, mail, playlists and other text not meant for an editor |
| `/usr/libexec/hyprdora/terminal-session`, `/etc/tmux.conf` | every Alacritty window in tmux, and tmux's settings (see [terminal](terminal.md)) |
| `/etc/xdg/nvim/sysinit.vim` | LazyVim as Neovim's default config once Neovim is installed, from `/usr/share/hyprdora/configs/nvim` |

## System setup

| Path | Contents |
|---|---|
| `/usr/libexec/hyprdora/system-setup.sh`, `first-login.sh` | system setup run by the kickstart, and the first-login step, which also writes the shell's green accent to `~/.config/gtk-4.0/gtk.css` once where there is none |
