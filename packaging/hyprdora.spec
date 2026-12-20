# The released version, raised for each release together with the tag vX.Y.Z. A local build (make rpm) adds
# a snapshot, such as 0.1.0^20261124.153000.git045dbd0: above this release and below the next, so the next
# release from COPR replaces it.
%global base_version 0.4.0

Name:           hyprdora
Version:        %{base_version}%{?snapshot:^%{snapshot}}
Release:        1%{?dist}
Summary:        Hyprland desktop with a custom Quickshell shell
License:        MIT AND OFL-1.1 AND Unicode-DFS-2016 AND Unicode-3.0 AND HPND-sell-variant
URL:            https://github.com/gbujanski/HyprDora
Source0:        %{name}-%{base_version}.tar.gz
BuildArch:      noarch
# The emoji picker's data, written from Unicode's emoji list and CLDR's names when the package builds.
BuildRequires:  python3
BuildRequires:  unicode-emoji
BuildRequires:  cldr-emoji-annotation
# The portal's bindings for the layer protocol, which draws the wallpaper, written by pywayland's scanner from
# the protocol's XML and the core and xdg-shell protocols it refers to.
BuildRequires:  python3-pywayland
BuildRequires:  wayland-devel
BuildRequires:  wayland-protocols-devel

# Hyprland
Requires:       hyprland
Requires:       hypridle
Requires:       polkit
# Calendar events of online accounts, over CalDAV.
Requires:       python3-icalendar
# Repeating events of the offline calendar.
Requires:       python3-dateutil
Requires:       xdg-desktop-portal-hyprland
Requires:       xdg-desktop-portal-gtk
Requires:       xdg-utils
Requires:       qt5-qtwayland
Requires:       qt6-qtwayland

# Shell
Requires:       quickshell
Requires:       brightnessctl
# The ambient light sensor, which the built-in screen's brightness follows; it runs only on a computer with
# a sensor. A dependency rather than a weak one, so the switch cannot go missing without a word.
Requires:       iio-sensor-proxy
Requires:       playerctl
Requires:       adwaita-sans-fonts
# Emoji in colour, in the emoji picker and in every application.
Requires:       google-noto-color-emoji-fonts
Requires:       python3-gobject
# The wallpaper, drawn by the portal backend.
Requires:       python3-pywayland
# The location, for applications and the automatic time zone; the portal backend is its agent.
Requires:       geoclue2
Requires:       libnotify
Requires:       glib2

# Firmware for Wi-Fi, sound, graphics and cameras, the default packages of the hardware-support group, which
# every full Fedora and the ISO install; a minimal Fedora lacks them, and without Wi-Fi nothing more can be
# fetched. About 340 MB there, none elsewhere; one not needed can be removed.
Recommends:     alsa-sof-firmware
Recommends:     amd-gpu-firmware
Recommends:     atheros-firmware
Recommends:     brcmfmac-firmware
Recommends:     cirrus-audio-firmware
Recommends:     intel-audio-firmware
Recommends:     intel-gpu-firmware
Recommends:     intel-vsc-firmware
Recommends:     iwlegacy-firmware
Recommends:     iwlwifi-dvm-firmware
Recommends:     iwlwifi-mvm-firmware
Recommends:     libertas-firmware
Recommends:     mt7xxx-firmware
Recommends:     nvidia-gpu-firmware
Recommends:     nxpwireless-firmware
Recommends:     qcom-wwan-firmware
Recommends:     realtek-firmware
Recommends:     tiwilink-firmware

# System
Requires:       pipewire
Requires:       pipewire-pulseaudio
Requires:       wireplumber
# System sounds: pw-play and the freedesktop sound theme
Requires:       pipewire-utils
Requires:       sound-theme-freedesktop
Requires:       bluez
Requires:       NetworkManager-wifi
Requires:       wpa_supplicant
Requires:       iw
Requires:       NetworkManager-tui
Requires:       NetworkManager-openvpn
# A saved Wi-Fi network as a QR code for a phone, drawn as SVG on standard output.
Requires:       qrencode
# The Wi-Fi hotspot: NetworkManager starts its own dnsmasq to give the joining devices addresses and names.
Requires:       dnsmasq
Requires:       zenity
Requires:       xdg-terminal-exec
Requires:       power-profiles-daemon
# Intel's thermal daemon: it applies the cooling policy and power limits a laptop's maker set in its
# firmware (Intel DPTF), as Fedora does on its desktops.
Requires:       thermald
Requires:       gnome-keyring
Requires:       gnome-keyring-pam
# The user's full name, which the settings change without the administrator password.
Requires:       accountsservice
Requires:       gvfs
# Removable drives on the bar: UDisks to unmount and power them off, fuser to name what holds a busy one.
Requires:       udisks2
Requires:       psmisc
# Keyboard layout names in the interface's language, from xkeyboard-config's translations.
Requires:       gettext-runtime
# The camera indicator: inotify reports a camera device opened or closed, so nothing polls for it.
Requires:       inotify-tools
Requires:       xdg-user-dirs
Requires:       cups
Requires:       system-config-printer
# Network scanners without drivers (eSCL/AirScan, WSD), and an application to scan.
Requires:       sane-airscan
Requires:       simple-scan
# A place to find and install applications, from RPM repositories and Flathub; updates stay with the shell.
Requires:       gnome-software
# Flathub, for the software centre and the applications chosen on the welcome screen.
Requires:       flatpak

# Desktop tools
Requires:       cliphist
# Files by name in the launcher.
Requires:       fd-find
Requires:       wl-clipboard
Requires:       grim
Requires:       swappy
Requires:       wf-recorder
# Tabs and panes in the terminal; Alacritty opens in it.
Requires:       tmux
# The only H.264 encoder without RPM Fusion; it comes from a repository that may be disabled.
Recommends:     openh264
# An external monitor's brightness over DDC/CI; without it, only the built-in screen's.
Recommends:     ddcutil

# Applications
Requires:       alacritty
Requires:       btop
Requires:       nautilus
Requires:       nautilus-python
Requires:       gst-thumbnailers
Requires:       gvfs-mtp
Requires:       gvfs-smb
Requires:       loupe
Requires:       showtime
Requires:       papers
Requires:       gnome-calculator
Requires:       gnome-text-editor
Requires:       gnome-disk-utility

# The phone: notifications, clipboard, files and music through KDE Connect, with its own window and a tray
# icon. firewalld's kdeconnect service comes with firewalld.
Requires:       kde-connect

# Base tools
Requires:       git
Requires:       curl
Requires:       wget
Requires:       tar
Requires:       unzip
Requires:       p7zip
Requires:       pciutils

# Look and login
Requires:       papirus-icon-theme
Requires:       bibata-cursor-themes
Requires:       sddm
# The boot splash: a script theme that draws text.
Requires:       plymouth-plugin-script
Requires:       plymouth-plugin-label
# One password at start: the TPM's guessing limits and its lockout password are set with them.
Requires:       tpm2-tools
Requires(post): sddm

# Snapshots
Requires:       snapper
Requires:       libdnf5-plugin-actions
Requires:       btrfs-assistant

# Firmware updates from LVFS, shown with the other updates and installed on the way to a restart.
Requires:       fwupd

# The applications of the old extras package are offered on the welcome screen instead; its Neovim config is here.
Obsoletes:      hyprdora-extras <= %{version}-%{release}

%description
HyprDora is a Hyprland desktop on Fedora with a custom Quickshell shell. This
package holds the shell, default configuration and the programs the desktop
needs. Files in the user's config directory override the packaged defaults.

%package repos
Summary:        Repositories that provide Hyprland and the cursor theme for HyprDora
License:        MIT

%description repos
Enables the COPR repositories that hold Hyprland and the Bibata cursor theme,
so the hyprdora package can be installed on an existing Fedora system.

%package release
# The release follows Fedora's, which dnf reads as $releasever; HyprDora's own version goes in the release
# number, so a new HyprDora version also updates this package.
Version:        %{fedora}
Release:        1.%{base_version}%{?snapshot:.%{snapshot}}%{?dist}
Summary:        HyprDora's name and version, and the defaults a Fedora system starts with
License:        MIT
Provides:       system-release
Provides:       system-release(%{fedora})
Requires:       fedora-repos(%{fedora})
Conflicts:      fedora-release
Conflicts:      fedora-release-common
Conflicts:      fedora-release-identity
Conflicts:      generic-release
Conflicts:      generic-release-common

%description release
Names the system HyprDora in os-release, in place of fedora-release, as
Fedora asks of remixes that add software from outside Fedora. Its ID is
hyprdora, with ID_LIKE=fedora. Everything else comes from Fedora and is
kept as it is there: the systemd presets that enable the services a Fedora
system expects (only the SSH server stays off), dnf's defaults, the console
greeting and the RPM macros, %fedora and %dist among them, which drivers
built on this computer use.
dnf copr is told to pick Fedora's builds.

%package logos
Summary:        HyprDora's logo where the system looks for its distribution's
License:        MIT
Provides:       system-logos
Conflicts:      fedora-logos
Conflicts:      generic-logos

%description logos
HyprDora's logo in place of fedora-logos, for programs that show the
distribution's logo, such as the login screen.

%prep
%autosetup -n %{name}-%{base_version}

%build
# The emoji data's licenses, which ask for their notice to go with it, taken from the packages it is made from.
cp -p %{_datadir}/licenses/unicode-emoji/license.txt LICENSE.unicode-emoji
cp -p %{_datadir}/licenses/cldr-emoji-annotation/LICENSE LICENSE.cldr

%install
install -d %{buildroot}%{_datadir}/%{name}/assets
cp -a shell hypr configs %{buildroot}%{_datadir}/%{name}/
python3 -I tools/emoji-data.py --languages "$(basename -s .json shell/i18n/*.json | paste -sd,)" \
    %{buildroot}%{_datadir}/%{name}/data/emoji.json
install -pm 644 assets/*.jpg %{buildroot}%{_datadir}/%{name}/assets/

# The logo as an icon named hyprdora, drawn by packaging/logo/make-logo.py.
for size in 16 22 24 32 48 64 128 256 512; do
    install -Dpm 644 assets/logo/icons/hyprdora-$size.png \
        %{buildroot}%{_datadir}/icons/hicolor/${size}x${size}/apps/hyprdora.png
done
install -Dpm 644 assets/logo/hyprdora-mark.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/hyprdora.svg

install -d %{buildroot}%{_datadir}/fonts/%{name}
install -pm 644 assets/fonts/*.ttf %{buildroot}%{_datadir}/fonts/%{name}/

install -d %{buildroot}%{_sysconfdir}/xdg/quickshell
ln -s ../../..%{_datadir}/%{name}/shell %{buildroot}%{_sysconfdir}/xdg/quickshell/%{name}

install -Dpm 644 configs/alacritty/alacritty.toml %{buildroot}%{_sysconfdir}/alacritty/alacritty.toml
install -Dpm 644 configs/sddm/hyprdora.conf %{buildroot}%{_sysconfdir}/sddm.conf.d/hyprdora.conf
install -Dpm 644 configs/session/hyprdora.desktop %{buildroot}%{_datadir}/wayland-sessions/hyprdora.desktop
install -Dpm 644 configs/gtk/90_hyprdora.gschema.override %{buildroot}%{_datadir}/glib-2.0/schemas/90_hyprdora.gschema.override
install -Dpm 644 configs/dnf/hyprdora-snapper.actions %{buildroot}%{_sysconfdir}/dnf/libdnf5-plugins/actions.d/hyprdora-snapper.actions
install -Dpm 755 configs/portal/hyprdora-portal.py %{buildroot}%{_libexecdir}/%{name}/hyprdora-portal
install -d %{buildroot}%{_libexecdir}/%{name}/hyprdora_portal/protocol
install -pm 644 configs/portal/hyprdora_portal/*.py %{buildroot}%{_libexecdir}/%{name}/hyprdora_portal/
install -pm 644 configs/portal/hyprdora_portal/protocol/*.py %{buildroot}%{_libexecdir}/%{name}/hyprdora_portal/protocol/
tools/portal-protocols.sh %{buildroot}%{_libexecdir}/%{name}/hyprdora_portal/protocol
install -Dpm 644 configs/portal/hyprdora.portal %{buildroot}%{_datadir}/xdg-desktop-portal/portals/hyprdora.portal
install -Dpm 644 configs/portal/org.freedesktop.impl.portal.desktop.hyprdora.service %{buildroot}%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.hyprdora.service
install -Dpm 644 configs/portal/hyprland-portals.conf %{buildroot}%{_sysconfdir}/xdg/xdg-desktop-portal/hyprland-portals.conf
install -Dpm 644 configs/nautilus/hyprdora.py %{buildroot}%{_datadir}/nautilus-python/extensions/hyprdora.py
install -Dpm 644 configs/mimeapps.list %{buildroot}%{_sysconfdir}/xdg/mimeapps.list
install -Dpm 644 configs/xdg-terminals.list %{buildroot}%{_sysconfdir}/xdg/xdg-terminals.list
install -Dpm 755 kickstart/system-setup.sh %{buildroot}%{_libexecdir}/%{name}/system-setup.sh
install -Dpm 755 kickstart/first-login.sh %{buildroot}%{_libexecdir}/%{name}/first-login.sh
install -Dpm 755 configs/update/offline-update.sh %{buildroot}%{_libexecdir}/%{name}/offline-update
install -Dpm 755 configs/systemd/shell-stopped.sh %{buildroot}%{_libexecdir}/%{name}/shell-stopped
install -Dpm 755 configs/systemd/shell-start.sh %{buildroot}%{_libexecdir}/%{name}/shell-start
ln -s %{_bindir}/quickshell %{buildroot}%{_libexecdir}/%{name}/hyprdora-shell
install -Dpm 755 configs/mime/editor-types.sh %{buildroot}%{_libexecdir}/%{name}/editor-types
install -Dpm 755 configs/phone/kdeconnect-firewall.sh %{buildroot}%{_libexecdir}/%{name}/kdeconnect-firewall
touch %{buildroot}%{_sysconfdir}/xdg/hyprland-mimeapps.list
install -Dpm 755 configs/tmux/terminal-session.sh %{buildroot}%{_libexecdir}/%{name}/terminal-session
install -Dpm 644 configs/tmux/tmux.conf %{buildroot}%{_sysconfdir}/tmux.conf
install -Dpm 644 configs/nvim/sysinit.vim %{buildroot}%{_sysconfdir}/xdg/nvim/sysinit.vim
install -Dpm 755 configs/update/not-metered.sh %{buildroot}%{_libexecdir}/%{name}/not-metered
install -Dpm 755 configs/update/update-download.sh %{buildroot}%{_libexecdir}/%{name}/update-download
install -Dpm 755 configs/update/offline-drivers.sh %{buildroot}%{_libexecdir}/%{name}/offline-drivers
install -Dpm 755 configs/update/update-settings.sh %{buildroot}%{_libexecdir}/%{name}/update-settings
install -Dpm 755 configs/update/update-check.sh %{buildroot}%{_libexecdir}/%{name}/update-check
install -Dpm 755 configs/update/updates-allowed.sh %{buildroot}%{_libexecdir}/%{name}/updates-allowed
install -Dpm 755 configs/update/firmware-updates.py %{buildroot}%{_libexecdir}/%{name}/firmware-updates
install -Dpm 755 configs/power/lid-wake.sh %{buildroot}%{_prefix}/lib/systemd/system-sleep/hyprdora-lid-wake
install -Dpm 755 configs/power/lid-settings.sh %{buildroot}%{_libexecdir}/%{name}/lid-settings
install -Dpm 644 configs/power/org.hyprdora.lid-settings.policy %{buildroot}%{_datadir}/polkit-1/actions/org.hyprdora.lid-settings.policy
install -Dpm 755 configs/plymouth/boot-theme.sh %{buildroot}%{_libexecdir}/%{name}/boot-theme
install -Dpm 644 configs/dracut/90-hyprdora.conf %{buildroot}%{_prefix}/lib/dracut/dracut.conf.d/90-hyprdora.conf
install -Dpm 755 configs/dracut/46hyprdora-splash/module-setup.sh %{buildroot}%{_prefix}/lib/dracut/modules.d/46hyprdora-splash/module-setup.sh
install -Dpm 755 configs/boot-unlock/boot-unlock.py %{buildroot}%{_libexecdir}/%{name}/boot-unlock
install -Dpm 644 configs/boot-unlock/org.hyprdora.boot-unlock.policy %{buildroot}%{_datadir}/polkit-1/actions/org.hyprdora.boot-unlock.policy
# Needs no enabling either: it comes with its place in multi-user.target and runs only after a firmware update.
install -Dpm 644 configs/boot-unlock/hyprdora-boot-unlock-settle.service %{buildroot}%{_prefix}/lib/systemd/system/hyprdora-boot-unlock-settle.service
install -d %{buildroot}%{_prefix}/lib/systemd/system/multi-user.target.wants
ln -s ../hyprdora-boot-unlock-settle.service %{buildroot}%{_prefix}/lib/systemd/system/multi-user.target.wants/hyprdora-boot-unlock-settle.service
install -Dpm 644 configs/boot-unlock/keyring-timeout.conf %{buildroot}%{_prefix}/lib/systemd/system/systemd-cryptsetup@.service.d/50-hyprdora-keyring.conf
install -Dpm 644 configs/plymouth/hyprdora/hyprdora.plymouth %{buildroot}%{_datadir}/plymouth/themes/hyprdora/hyprdora.plymouth
install -pm 644 configs/plymouth/hyprdora/pixel.png %{buildroot}%{_datadir}/plymouth/themes/hyprdora/pixel.png
# The released version; a local build's snapshot suffix would not fit the splash's line, so a + stands for it.
install -d %{buildroot}%{_datadir}/plymouth/themes/hyprdora
sed 's/@VERSION@/%{base_version}%{?snapshot:+}/' configs/plymouth/hyprdora/hyprdora.script >%{buildroot}%{_datadir}/plymouth/themes/hyprdora/hyprdora.script
install -Dpm 644 configs/pam/hyprdora-lock %{buildroot}%{_sysconfdir}/pam.d/hyprdora-lock
install -Dpm 644 configs/update/org.hyprdora.offline-update.policy %{buildroot}%{_datadir}/polkit-1/actions/org.hyprdora.offline-update.policy
install -Dpm 644 configs/update/org.hyprdora.update-settings.policy %{buildroot}%{_datadir}/polkit-1/actions/org.hyprdora.update-settings.policy
install -Dpm 755 configs/restore/system-restore.sh %{buildroot}%{_libexecdir}/%{name}/system-restore
install -Dpm 755 configs/restore/snapshots-without-quota.sh %{buildroot}%{_libexecdir}/%{name}/snapshots-without-quota
install -Dpm 755 configs/calendar/hyprdora-calendar.py %{buildroot}%{_libexecdir}/%{name}/calendar
install -d %{buildroot}%{_libexecdir}/%{name}/hyprdora_calendar
install -pm 644 configs/calendar/hyprdora_calendar/*.py %{buildroot}%{_libexecdir}/%{name}/hyprdora_calendar/
install -Dpm 755 configs/extras/install-extras.py %{buildroot}%{_libexecdir}/%{name}/install-extras
install -Dpm 644 configs/extras/org.hyprdora.install-extras.policy %{buildroot}%{_datadir}/polkit-1/actions/org.hyprdora.install-extras.policy
install -d %{buildroot}%{_datadir}/%{name}/keys
install -pm 644 packaging/keys/*.asc %{buildroot}%{_datadir}/%{name}/keys/
install -Dpm 644 configs/restore/org.hyprdora.system-restore.policy %{buildroot}%{_datadir}/polkit-1/actions/org.hyprdora.system-restore.policy
install -Dpm 644 configs/polkit/10-hyprdora-software.rules %{buildroot}%{_datadir}/polkit-1/rules.d/10-hyprdora-software.rules
install -Dpm 644 configs/polkit/10-hyprdora-timezone.rules %{buildroot}%{_datadir}/polkit-1/rules.d/10-hyprdora-timezone.rules
install -Dpm 644 configs/polkit/10-hyprdora-boot-unlock.rules %{buildroot}%{_datadir}/polkit-1/rules.d/10-hyprdora-boot-unlock.rules
install -Dpm 644 configs/geoclue/90-hyprdora.conf %{buildroot}%{_sysconfdir}/geoclue/conf.d/90-hyprdora.conf
install -Dpm 755 bin/hyprdora %{buildroot}%{_bindir}/hyprdora
install -Dpm 644 configs/dnf/protected.d/hyprdora.conf %{buildroot}%{_sysconfdir}/dnf/protected.d/hyprdora.conf
install -Dpm 644 configs/systemd/hyprdora-hint.service %{buildroot}%{_prefix}/lib/systemd/system/hyprdora-hint.service
# The camera driver's late start needs no enabling: the timer comes with its place in timers.target.
install -Dpm 644 configs/modprobe/hyprdora-camera.conf %{buildroot}%{_prefix}/lib/modprobe.d/hyprdora-camera.conf
install -Dpm 644 -t %{buildroot}%{_prefix}/lib/systemd/system configs/systemd/hyprdora-camera.service configs/systemd/hyprdora-camera.timer
install -d %{buildroot}%{_prefix}/lib/systemd/system/timers.target.wants
ln -s ../hyprdora-camera.timer %{buildroot}%{_prefix}/lib/systemd/system/timers.target.wants/hyprdora-camera.timer
install -Dpm 644 configs/systemd/dnf5-makecache.service.d/hyprdora-metered.conf %{buildroot}%{_prefix}/lib/systemd/system/dnf5-makecache.service.d/hyprdora-metered.conf
install -Dpm 644 configs/systemd/dnf5-makecache.service.d/hyprdora-download.conf %{buildroot}%{_prefix}/lib/systemd/system/dnf5-makecache.service.d/hyprdora-download.conf
install -Dpm 644 configs/systemd/dnf5-makecache.service.d/hyprdora-pause.conf %{buildroot}%{_prefix}/lib/systemd/system/dnf5-makecache.service.d/hyprdora-pause.conf
install -Dpm 644 configs/systemd/dnf5-makecache.service.d/hyprdora-firmware.conf %{buildroot}%{_prefix}/lib/systemd/system/dnf5-makecache.service.d/hyprdora-firmware.conf
install -Dpm 644 configs/systemd/hyprdora-update-download.service %{buildroot}%{_prefix}/lib/systemd/system/hyprdora-update-download.service
install -Dpm 644 configs/systemd/plymouth-quit.service.d/hyprdora-retain.conf %{buildroot}%{_prefix}/lib/systemd/system/plymouth-quit.service.d/hyprdora-retain.conf
install -Dpm 644 configs/systemd/plymouth-quit.service.d/hyprdora-drivers.conf %{buildroot}%{_prefix}/lib/systemd/system/plymouth-quit.service.d/hyprdora-drivers.conf
install -Dpm 644 configs/systemd/akmods.service.d/hyprdora-splash.conf %{buildroot}%{_prefix}/lib/systemd/system/akmods.service.d/hyprdora-splash.conf
install -Dpm 644 configs/systemd/dnf5-offline-transaction.service.d/hyprdora-drivers.conf %{buildroot}%{_prefix}/lib/systemd/system/dnf5-offline-transaction.service.d/hyprdora-drivers.conf
install -Dpm 644 configs/logind/50-hyprdora.conf %{buildroot}%{_prefix}/lib/systemd/logind.conf.d/50-hyprdora.conf
install -Dpm 644 configs/sysctl/60-hyprdora-ptrace.conf %{buildroot}%{_prefix}/lib/sysctl.d/60-hyprdora-ptrace.conf
install -Dpm 644 configs/systemd/hyprdora-shell.service %{buildroot}%{_prefix}/lib/systemd/user/hyprdora-shell.service
install -Dpm 644 configs/systemd/hyprdora-portal.service %{buildroot}%{_prefix}/lib/systemd/user/hyprdora-portal.service
install -Dpm 644 configs/systemd/hyprdora-session.target %{buildroot}%{_prefix}/lib/systemd/user/hyprdora-session.target
# Geoclue's demo agent starts from its autostart entry in every desktop but GNOME; the portal is the agent
# here. A unit of the same name masks the one the autostart generator writes, which comes last.
ln -s /dev/null '%{buildroot}%{_prefix}/lib/systemd/user/app-geoclue\x2ddemo\x2dagent@autostart.service'
install -d %{buildroot}%{_datadir}/sddm/themes
cp -a configs/sddm/theme/Hyprdora %{buildroot}%{_datadir}/sddm/themes/

install -Dpm 644 packaging/hyprdora-copr.repo %{buildroot}%{_sysconfdir}/yum.repos.d/hyprdora-copr.repo

# hyprdora-release: os-release and the release files, named after HyprDora; the rest as Fedora has it.
install -d %{buildroot}%{_prefix}/lib %{buildroot}%{_sysconfdir}/issue.d
sed 's/@RELEASE@/%{fedora}/g' packaging/release/os-release.in >%{buildroot}%{_prefix}/lib/os-release
echo "HyprDora release %{fedora}" >%{buildroot}%{_prefix}/lib/hyprdora-release
echo "cpe:/o:hyprdora:hyprdora:%{fedora}" >%{buildroot}%{_prefix}/lib/system-release-cpe
install -pm 644 packaging/release/issue packaging/release/issue.net %{buildroot}%{_prefix}/lib/
ln -s ../usr/lib/os-release %{buildroot}%{_sysconfdir}/os-release
ln -s ../usr/lib/hyprdora-release %{buildroot}%{_sysconfdir}/hyprdora-release
# Scripts written for Fedora look for these.
ln -s hyprdora-release %{buildroot}%{_sysconfdir}/fedora-release
ln -s hyprdora-release %{buildroot}%{_sysconfdir}/redhat-release
ln -s hyprdora-release %{buildroot}%{_sysconfdir}/system-release
ln -s ../usr/lib/system-release-cpe %{buildroot}%{_sysconfdir}/system-release-cpe
ln -s ../usr/lib/issue %{buildroot}%{_sysconfdir}/issue
ln -s ../usr/lib/issue.net %{buildroot}%{_sysconfdir}/issue.net
install -Dpm 644 -t %{buildroot}%{_prefix}/lib/systemd/system-preset packaging/release/system-preset/*.preset
install -Dpm 644 -t %{buildroot}%{_prefix}/lib/systemd/user-preset packaging/release/user-preset/*.preset
install -Dpm 644 packaging/release/20-hyprdora-defaults.conf %{buildroot}%{_datadir}/dnf5/libdnf.conf.d/20-hyprdora-defaults.conf
install -Dpm 644 packaging/release/copr.vendor.conf %{buildroot}%{_datadir}/dnf/plugins/copr.vendor.conf
sed 's/@RELEASE@/%{fedora}/g' packaging/release/macros.dist.in >macros.dist
install -Dpm 644 macros.dist %{buildroot}%{_rpmmacrodir}/macros.dist
cp -p packaging/release/LICENSE.fedora-release LICENSE.fedora-release

# hyprdora-logos
install -Dpm 644 assets/logo/system/system-logo-white.png %{buildroot}%{_datadir}/pixmaps/system-logo-white.png

%post
# The login theme uses the last session, so the first login needs one to be set.
if [ ! -e %{_localstatedir}/lib/sddm/state.conf ]; then
    install -d -o sddm -g sddm %{_localstatedir}/lib/sddm
    printf '[Last]\nSession=hyprdora.desktop\n' > %{_localstatedir}/lib/sddm/state.conf
    chown sddm:sddm %{_localstatedir}/lib/sddm/state.conf
fi
# RPM gives every file the same build date, and the greeter's compiled QML cache is checked by file date,
# so it would keep showing the previous login theme. The cache is rebuilt on the next start.
rm -rf %{_localstatedir}/lib/sddm/.cache/sddm-greeter* 2>/dev/null || :
# The ptrace limit applies at once, not only from the next boot.
%sysctl_apply 60-hyprdora-ptrace.conf
# The console reminder of hyprdora --help is written at every boot, in the system language.
systemctl enable hyprdora-hint.service >/dev/null 2>&1 || :
if [ -d /run/systemd/system ]; then
    systemctl start hyprdora-hint.service >/dev/null 2>&1 || :
fi

%posttrans
# The boot splash and the hidden GRUB menu; also rebuilds the initramfs when the splash changed.
%{_libexecdir}/%{name}/boot-theme >/dev/null 2>&1 || :
# Every text file type opens in the text editor.
%{_libexecdir}/%{name}/editor-types >/dev/null 2>&1 || :
# One password at start, if it is on: its login rules as this version has them. An update through pkexec leaves its
# variable here, with which the helper refuses.
env -u PKEXEC_UID %{_libexecdir}/%{name}/boot-unlock refresh >/dev/null 2>&1 || :
# Snapshots without the btrfs quota earlier installs set up, once.
%{_libexecdir}/%{name}/snapshots-without-quota >/dev/null 2>&1 || :
# The phone finds the computer on a trusted network: KDE Connect's ports in the home zone, once.
%{_libexecdir}/%{name}/kdeconnect-firewall open >/dev/null 2>&1 || :
# iio-sensor-proxy starts from its udev rule when a sensor appears, so installed on a running system it would
# find the light sensor only after a restart: its rules are loaded and the sensors announced again. Light
# sensors are IIO devices, or hwmon ones on MacBooks. Not in an installer's chroot, where udev does not run.
if [ -d /run/systemd/system ]; then
    udevadm control --reload >/dev/null 2>&1 || :
    udevadm trigger --action=add --subsystem-match=iio --subsystem-match=hwmon >/dev/null 2>&1 || :
fi

# The text types follow the MIME database, after Fedora's own trigger has rebuilt it (priority 1000000).
%transfiletriggerin -P 999000 -- %{_datadir}/mime
%{_libexecdir}/%{name}/editor-types >/dev/null 2>&1 || :

%transfiletriggerpostun -P 999000 -- %{_datadir}/mime
%{_libexecdir}/%{name}/editor-types >/dev/null 2>&1 || :

%preun
if [ "$1" -eq 0 ]; then
    systemctl disable hyprdora-hint.service >/dev/null 2>&1 || :
    # KDE Connect's ports, if HyprDora opened them; before removal, while the script is still there.
    %{_libexecdir}/%{name}/kdeconnect-firewall close >/dev/null 2>&1 || :
    # One password at start, if it is on: no login by itself. The TPM goes on opening the disk.
    %{_libexecdir}/%{name}/boot-unlock release >/dev/null 2>&1 || :
fi

%postun
if [ "$1" -eq 0 ]; then
    # Back to Fedora's splash; the next initramfs build picks it up.
    plymouth-set-default-theme --reset >/dev/null 2>&1 || :
    # The update settings from the shell: Fedora's timer for the package cache comes back as it was.
    rm -f /etc/hyprdora/updates.conf /etc/systemd/system/dnf5-makecache.timer.d/hyprdora-interval.conf
    rmdir /etc/systemd/system/dnf5-makecache.timer.d /etc/hyprdora 2>/dev/null || :
    systemctl daemon-reload >/dev/null 2>&1 || :
fi

%files
%dir %{_datadir}/plymouth/themes/hyprdora
%{_datadir}/plymouth/themes/hyprdora/hyprdora.plymouth
%{_datadir}/plymouth/themes/hyprdora/hyprdora.script
%{_datadir}/plymouth/themes/hyprdora/pixel.png
%license LICENSE THIRD-PARTY.md assets/fonts/OFL.txt LICENSE.unicode-emoji LICENSE.cldr
%doc README.md
%{_datadir}/%{name}
%{_libexecdir}/%{name}
%{_datadir}/icons/hicolor/*/apps/hyprdora.*
%{_datadir}/nautilus-python/extensions/hyprdora.py
%{_datadir}/xdg-desktop-portal/portals/hyprdora.portal
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.hyprdora.service
%dir %{_sysconfdir}/xdg/xdg-desktop-portal
%config(noreplace) %{_sysconfdir}/xdg/xdg-desktop-portal/hyprland-portals.conf
%config(noreplace) %{_sysconfdir}/xdg/mimeapps.list
# Written by editor-types.
%ghost %{_sysconfdir}/xdg/hyprland-mimeapps.list
%config(noreplace) %{_sysconfdir}/xdg/xdg-terminals.list
%config(noreplace) %{_sysconfdir}/dnf/libdnf5-plugins/actions.d/hyprdora-snapper.actions
%{_datadir}/fonts/%{name}
%{_datadir}/wayland-sessions/hyprdora.desktop
%{_prefix}/lib/systemd/user/hyprdora-session.target
%{_prefix}/lib/systemd/user/hyprdora-shell.service
%{_prefix}/lib/systemd/user/hyprdora-portal.service
%{_prefix}/lib/systemd/user/app-geoclue*demo*agent@autostart.service
%{_prefix}/lib/systemd/logind.conf.d/50-hyprdora.conf
%{_prefix}/lib/sysctl.d/60-hyprdora-ptrace.conf
%{_bindir}/hyprdora
%{_prefix}/lib/modprobe.d/hyprdora-camera.conf
%{_prefix}/lib/systemd/system/hyprdora-camera.service
%{_prefix}/lib/systemd/system/hyprdora-camera.timer
%{_prefix}/lib/systemd/system/timers.target.wants/hyprdora-camera.timer
%{_prefix}/lib/systemd/system/hyprdora-hint.service
%{_prefix}/lib/systemd/system/dnf5-makecache.service.d/hyprdora-metered.conf
%{_prefix}/lib/systemd/system/dnf5-makecache.service.d/hyprdora-download.conf
%{_prefix}/lib/systemd/system/dnf5-makecache.service.d/hyprdora-pause.conf
%{_prefix}/lib/systemd/system/dnf5-makecache.service.d/hyprdora-firmware.conf
%{_prefix}/lib/systemd/system-sleep/hyprdora-lid-wake
%{_prefix}/lib/systemd/system/hyprdora-update-download.service
%{_prefix}/lib/systemd/system/plymouth-quit.service.d/hyprdora-retain.conf
%{_prefix}/lib/systemd/system/plymouth-quit.service.d/hyprdora-drivers.conf
%{_prefix}/lib/systemd/system/akmods.service.d/hyprdora-splash.conf
%{_prefix}/lib/systemd/system/dnf5-offline-transaction.service.d/hyprdora-drivers.conf
%{_prefix}/lib/dracut/dracut.conf.d/90-hyprdora.conf
%{_prefix}/lib/dracut/modules.d/46hyprdora-splash
%{_prefix}/lib/systemd/system/systemd-cryptsetup@.service.d/50-hyprdora-keyring.conf
%{_prefix}/lib/systemd/system/hyprdora-boot-unlock-settle.service
%{_prefix}/lib/systemd/system/multi-user.target.wants/hyprdora-boot-unlock-settle.service
%config(noreplace) %{_sysconfdir}/dnf/protected.d/hyprdora.conf
%config(noreplace) %{_sysconfdir}/pam.d/hyprdora-lock
%{_datadir}/glib-2.0/schemas/90_hyprdora.gschema.override
%{_datadir}/polkit-1/actions/org.hyprdora.offline-update.policy
%{_datadir}/polkit-1/actions/org.hyprdora.update-settings.policy
%{_datadir}/polkit-1/actions/org.hyprdora.system-restore.policy
%{_datadir}/polkit-1/actions/org.hyprdora.install-extras.policy
%{_datadir}/polkit-1/actions/org.hyprdora.lid-settings.policy
%{_datadir}/polkit-1/actions/org.hyprdora.boot-unlock.policy
%{_datadir}/polkit-1/rules.d/10-hyprdora-software.rules
%{_datadir}/polkit-1/rules.d/10-hyprdora-timezone.rules
%{_datadir}/polkit-1/rules.d/10-hyprdora-boot-unlock.rules
%config(noreplace) %{_sysconfdir}/geoclue/conf.d/90-hyprdora.conf
%{_datadir}/sddm/themes/Hyprdora
%dir %{_sysconfdir}/xdg/quickshell
%{_sysconfdir}/xdg/quickshell/%{name}
%dir %{_sysconfdir}/alacritty
%config(noreplace) %{_sysconfdir}/alacritty/alacritty.toml
%config(noreplace) %{_sysconfdir}/tmux.conf
%config(noreplace) %{_sysconfdir}/sddm.conf.d/hyprdora.conf
%config(noreplace) %{_sysconfdir}/xdg/nvim/sysinit.vim

%files repos
%config(noreplace) %{_sysconfdir}/yum.repos.d/hyprdora-copr.repo

%files release
%license LICENSE.fedora-release
%{_prefix}/lib/os-release
%{_prefix}/lib/hyprdora-release
%{_prefix}/lib/system-release-cpe
%{_prefix}/lib/issue
%{_prefix}/lib/issue.net
%{_sysconfdir}/os-release
%{_sysconfdir}/hyprdora-release
%{_sysconfdir}/fedora-release
%{_sysconfdir}/redhat-release
%{_sysconfdir}/system-release
%{_sysconfdir}/system-release-cpe
%config(noreplace) %{_sysconfdir}/issue
%config(noreplace) %{_sysconfdir}/issue.net
%dir %{_sysconfdir}/issue.d
%{_prefix}/lib/systemd/system-preset/*.preset
%{_prefix}/lib/systemd/user-preset/*.preset
%{_datadir}/dnf5/libdnf.conf.d/20-hyprdora-defaults.conf
%dir %{_datadir}/dnf
%dir %{_datadir}/dnf/plugins
%{_datadir}/dnf/plugins/copr.vendor.conf
%{_rpmmacrodir}/macros.dist

%files logos
%{_datadir}/pixmaps/system-logo-white.png

%changelog
* Mon Dec 14 2026 Grzegorz Bujański <grzegorz.bujanski@gmail.com> - 0.4.0-1
- One password at start on an encrypted disk with a TPM 2.0, with a recovery key; the start, the login
  and the lock screen read as one
- External monitors: brightness, a main screen, the display mode key and their speakers
- Automatic brightness on a laptop with a light sensor; what closing the lid does
- A Wi-Fi hotspot, and a saved network or the hotspot shared as a QR code
- App permissions for Flatpak applications; the location off until turned on; an automatic time zone
- Own keyboard shortcuts, an emoji picker, a search in the settings, the user's name and password
- Accessibility: a magnifier, the text size and the pointer size
- System sounds, and a question when a new sound device is connected
- Notes with Save and Cancel, and drafts kept
- The wallpaper drawn by the portal backend instead of hyprpaper
- KDE Connect's ports only on trusted networks; the SSH server off on a new installation

* Mon Nov 30 2026 Grzegorz Bujański <grzegorz.bujanski@gmail.com> - 0.3.0-1
- Notes beside the calendar, on SUPER + N, with secret notes kept in the keyring; text selectable and
  copied without editing
- The calendar's Day, Tasks and Notes tabs; tasks from Nextcloud, with subtasks, dates and notes
- Date and time fields to type or pick, with a month and time wheels
- The phone through KDE Connect, with its own window and tray icon
- Startup apps: applications start at login, and the list can be changed in the settings; Flatpak
  applications may start at login and run in the background, each allowed or not in the settings
- Application workspaces: an application's first window opens on its own workspace
- Window keybindings: fullscreen, maximize, floating, center, pin, move and resize
- Settings for animations and for idle on battery and on mains power; wired connection and IP settings
- A full-screen welcome screen; HyprDora's updates first in the list, with what is new
- The boot splash stays while drivers build after a kernel update
- Snapshots without btrfs quota, which kept the computer from suspending while snapshots were deleted
- The lid no longer wakes the laptop after idle sleep; GNOME applications take the shell's accent

* Tue Nov 24 2026 Grzegorz Bujański <grzegorz.bujanski@gmail.com> - 0.2.0-1
- Updates download in the background after each refresh of the package cache, on AC power and off
  metered networks, so updating at power off or restart only installs them
- Updates settings: how often to look, a pause until restart, for hours or days, or for good, and a
  check now
- Scheduled tasks (updates, weather, calendars) run over a wired connection too
- Flatpak updates show where Fedora's own Flatpak remote is set up

* Tue Nov 24 2026 Grzegorz Bujański <grzegorz.bujanski@gmail.com> - 0.1.1-1
- Update screen: a spinner while updates prepare and download
- Boot splash: the cursor blinks while updates install; akmods' driver builds show in the splash's
  style and are hidden once done
- ISO: the install starts by default, rather than the medium check
- Quieter first start; the install from COPR is recorded

* Mon Nov 09 2026 Grzegorz Bujański <grzegorz.bujanski@gmail.com> - 0.1.0-1
- First package
