# Installation

HyprDora installs from an ISO, or as packages on an existing Fedora 44.

## ISO

`make deps-iso` installs what building needs. The first build downloads the [Fedora Everything netinstall ISO](https://fedoraproject.org/misc/#everything), about 1.2 GB, into `build/iso/source` and checks it against Fedora's signed checksum. `mkksiso` rewrites the EFI boot image, so `make iso` asks for `sudo`.

```bash
make iso
```

The result is `build/iso/hyprdora-<version>.iso`. The installer needs a network connection and asks only for the language, keyboard, disk layout and user account. It never wipes a disk on its own. Everything else is set up automatically, and the log is in `/root/hyprdora-setup.log`.

The ISO is for your own use. It carries packages from Fedora, RPM Fusion and other vendors under their own licenses, so passing it on makes you responsible for meeting them; see [THIRD-PARTY.md](../THIRD-PARTY.md).

The installer checks no package signatures, so packages from outside Fedora come from the ISO itself. `packaging/iso/build-repo.sh` resolves the kickstart's package list against `packaging/iso/repos.repo`, downloads every package from RPM Fusion and the COPR repositories that it needs, with the drivers for every computer the kickstart's `%pre` can pick, and stops if any of them lacks a valid signature from a key in `packaging/keys`. Those keys are pinned in the repository. Fedora's own packages come from the network through metalinks, which carry checksums of the repository metadata. Downloads are kept in `build/iso/work`, so a rebuild fetches only what changed. Versions are those of the day the ISO was built; the first update brings them current.

Snapshots and the subvolumes kept out of them need a Btrfs root and are skipped on other file systems. Recovery is described in [recovery.md](recovery.md).

The installer also limits wrong passwords: ten in a row lock the account for five minutes. A system installed from packages has no such limit unless it is turned on as described in [security](security.md).

Encrypting the disk is chosen in the installer, and only there: a running system cannot be encrypted in place, so a disk left unencrypted needs the system installed again to be encrypted. On an encrypted disk with a TPM 2.0, one password at start can then be turned on in the settings, under User: the account's password opens the disk, logs in and opens the keyring (see [security](security.md#one-password-at-start)).

## Packages

Each release is built in the COPR project [gbujanski/hyprdora](https://copr.fedorainfracloud.org/coprs/gbujanski/hyprdora/). `make rpm` builds the same packages from the repository, numbered as a snapshot after the last release, such as `0.1.0^20261124.153000.git045dbd0`, so the next release from COPR replaces them. They land in `build/rpm/RPMS/noarch`:

| Package | Contents |
|---|---|
| `hyprdora` | the shell, default configs, and every program the desktop needs, as dependencies |
| `hyprdora-repos` | the two COPR repositories that hold Hyprland and the cursor theme |
| `hyprdora-release` | the system's name and version, HyprDora 44, in place of `fedora-release`; numbered after Fedora's release |
| `hyprdora-logos` | HyprDora's logo where programs look for the distribution's, in place of `fedora-logos` |

Applications beyond the base, such as a browser, VS Code, Docker, ONLYOFFICE and the full codecs, are chosen on the welcome screen at the first session, followed by the default applications among those installed and chosen, or later under Applications in the settings. Each is installed from its maker's repository, added only then, with signatures checked against keys pinned in `/usr/share/hyprdora/keys`.

## Install on an existing Fedora

```bash
sudo dnf copr enable gbujanski/hyprdora
sudo dnf install hyprdora-repos
sudo dnf install hyprdora
```

`hyprdora-repos` enables the COPR repositories of Hyprland and the cursor theme, and `dnf` pulls in all dependencies from them. On a minimal Fedora this brings the firmware for Wi-Fi, sound, graphics and cameras too, about 340 MB, as recommended packages: with `install_weak_deps=False` in `dnf`'s configuration they are left out, and `sudo dnf group install hardware-support` adds them. Packages built with `make rpm` install the same way, from their files. A system installed from the ISO gets HyprDora's COPR repository during setup. To start the desktop at boot:

```bash
sudo systemctl enable sddm
sudo systemctl set-default graphical.target
```

Then choose the **HyprDora** session on the login screen.

The system stays Fedora. To name it HyprDora, as the ISO does ([decision 9](decisions/0009-own-release-identity.md)), swap Fedora's release and logo packages for HyprDora's:

```bash
sudo dnf install --allowerasing hyprdora-release hyprdora-logos
```

Upgrading to a new Fedora release needs `hyprdora-release` built for it, since it replaces the package that names the release: `packaging/release/refresh.sh 45` takes the files that come from Fedora 45, and `make rpm FEDORA=45` builds the package as `hyprdora-release-45`.

## Where things go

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
| `/etc/pam.d/hyprdora-lock` | the lock screen's password check, the same as the console login |
| `/usr/bin/hyprdora` | recovery tool: `hyprdora rollback`, `hyprdora --help` (see [recovery](recovery.md)) |
| `/usr/libexec/hyprdora/offline-update`, `firmware-updates`, `system-restore`, `install-extras` | updates installed at restart, with the firmware fwupd would install then, system restore from the settings, and the applications chosen on the welcome screen; run as root through pkexec, with their polkit actions in `/usr/share/polkit-1/actions` |
| `/usr/share/hyprdora/configs/extras`, `/usr/share/hyprdora/keys` | the welcome screen's catalog and the repositories it adds, and the signing keys pinned for them |
| `/usr/share/polkit-1/rules.d/10-hyprdora-software.rules` | installing and removing software asks for the password (see [security](security.md)) |
| `/usr/libexec/hyprdora/boot-unlock`, `/usr/share/polkit-1/actions/org.hyprdora.boot-unlock.policy`, `/usr/share/polkit-1/rules.d/10-hyprdora-boot-unlock.rules`, `systemd-cryptsetup@.service.d/50-hyprdora-keyring.conf` | one password at start, turned on in the settings: the disk opened through the TPM with the account's password, which SDDM then logs in with; turned on, it writes `/etc/crypttab`, `/etc/pam.d/sddm-autologin`, `/etc/pam.d/sddm-greeter`, `/etc/sddm.conf.d/zz-hyprdora-boot-unlock.conf` and `/etc/systemd/system/sddm.service.d/hyprdora-boot-unlock.conf`, and turned off, puts them back, with a new disk password in place of the TPM and the recovery key (see [security](security.md#one-password-at-start)) |
| `/usr/lib/sysctl.d/60-hyprdora-ptrace.conf` | a program may read only the memory of programs it started (see [security](security.md)) |
| `/usr/libexec/hyprdora/calendar` | calendar helper: the offline calendar and Nextcloud accounts |
| `/usr/libexec/hyprdora/hyprdora-portal`, `/etc/xdg/xdg-desktop-portal/hyprland-portals.conf` | HyprDora's portal backend: draws the wallpaper, so it stays while the shell restarts; takes a wallpaper set from an application, and the accent color for libadwaita applications, Flatpaks among them, which xdg-desktop-portal-gtk does not give; keeps the screen on while an application asks for it, such as a browser playing a video; the portal choice that enables it |
| `/usr/libexec/hyprdora/not-metered`, `/usr/lib/systemd/system/dnf5-makecache.service.d/hyprdora-metered.conf` | the package cache is not refreshed on a metered network |
| `/usr/libexec/hyprdora/update-download`, `/usr/lib/systemd/system/hyprdora-update-download.service`, `dnf5-makecache.service.d/hyprdora-download.conf` | updates download in the background after each refresh of the package cache, on AC power and off metered networks, so updating at power off or restart only installs them; packages already installed are removed from the cache on the next run |
| `dnf5-makecache.service.d/hyprdora-firmware.conf` | fwupd's firmware metadata from LVFS refreshed with the package cache, so it keeps to the same interval, pause and metered networks; Fedora's `fwupd-refresh.timer` stays off |
| `/usr/libexec/hyprdora/update-settings`, `update-check`, `updates-allowed`, `/usr/share/polkit-1/actions/org.hyprdora.update-settings.policy`, `dnf5-makecache.service.d/hyprdora-pause.conf` | the Updates settings: how often to look for updates, a pause, and whether updates download in the background, kept in `/etc/hyprdora/updates.conf` (with a timer drop-in in `/etc/systemd/system/dnf5-makecache.timer.d`, and `/run/hyprdora/updates-paused` for a pause until restart), changed with the administrator password; while paused, nothing refreshes or downloads. Check now refreshes the package cache without a password |
| `/etc/dnf/libdnf5-plugins/actions.d/hyprdora-snapper.actions` | a snapshot before and after every `dnf` transaction |
| `/etc/dnf/protected.d/hyprdora.conf` | stops `dnf` from removing HyprDora, snapper or `btrfs-progs` |
| `/usr/lib/systemd/system/hyprdora-hint.service` | writes the reminder of `hyprdora --help` for the console login screen and SSH at boot, in the system language |
| `/usr/lib/systemd/system-sleep/hyprdora-lid-wake` | while the computer sleeps with the lid open, the lid does not wake it: some laptops, such as the MacBook Air 7,2, report a lid event seconds after sleeping and woke at once |
| `/usr/lib/systemd/logind.conf.d/50-hyprdora.conf` | stops logind from powering off on a press of the power button |
| `/usr/share/plymouth/themes/hyprdora`, `/usr/libexec/hyprdora/boot-theme`, `/usr/lib/dracut/modules.d/46hyprdora-splash`, `/usr/lib/dracut/dracut.conf.d/90-hyprdora.conf` | boot splash and its font, the hidden GRUB menu, and drivers kept out of the initramfs |
| `/usr/lib/systemd/system/akmods.service.d/hyprdora-splash.conf`, `/usr/lib/systemd/system/dnf5-offline-transaction.service.d/hyprdora-drivers.conf`, `/usr/libexec/hyprdora/offline-drivers` | drivers for a new kernel built during the update at restart, and akmods' message on the boot splash hidden once a driver has been built |
| `/usr/share/sddm/themes/Hyprdora`, `/etc/sddm.conf.d/hyprdora.conf` | login screen |
| `/usr/share/glib-2.0/schemas/90_hyprdora.gschema.override` | GTK defaults: dark theme, green accent, icons, cursor; GNOME Software without its own updates |
| `/usr/share/nautilus-python/extensions/hyprdora.py` | "Open in Terminal" in Nautilus |
| `/etc/xdg/mimeapps.list`, `/etc/xdg/xdg-terminals.list`, `/etc/alacritty/alacritty.toml` | default applications, terminal and its settings |
| `/etc/xdg/hyprland-mimeapps.list`, `/usr/libexec/hyprdora/editor-types` | every text file type (Markdown, JSON, scripts, source code) opens in the text editor; written from the MIME database at install and whenever it changes, leaving out tables, mail, playlists and other text not meant for an editor |
| `/usr/libexec/hyprdora/terminal-session`, `/etc/tmux.conf` | every Alacritty window in tmux, and tmux's settings (see [terminal](terminal.md)) |
| `/etc/xdg/nvim/sysinit.vim` | LazyVim as Neovim's default config once Neovim is installed, from `/usr/share/hyprdora/configs/nvim` |
| `/usr/libexec/hyprdora/system-setup.sh`, `first-login.sh` | system setup run by the kickstart, and the first-login step, which also writes the shell's green accent to `~/.config/gtk-4.0/gtk.css` once where there is none |

The session needs no files in the home directory. User files in `~/.config/hypr` and `~/.config/hyprdora` are optional and override the defaults.

## First login

The first session prepares the home directory: user folders and their bookmarks in the file manager; the shell uses the keyboard layout chosen in the installer until others are chosen in the settings. Existing files are left alone. If a step fails, the step runs again at the next login. Then the welcome screen offers applications to install.

The git identity is not set, because this step has no way to ask for it.
