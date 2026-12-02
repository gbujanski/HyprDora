# Roadmap

What is still to do. What is done is in [the changelog](../CHANGELOG.md), how it was done in its commit (`git log --grep=<word>`, `git show <hash>`), and why the larger choices were made in [decisions](decisions/). The plan up to 2026-12-02, with notes on each finished item, is in the history: `git show $(git log -1 --format=%h -S'## 12. Resolved decisions' -- docs/roadmap.md)^:docs/roadmap.md`.

Items marked *the author's decision* need a new package or another choice, laid out with its pros and cons first.

## Goals

- One product in one repository: the shell, the Hyprland config, the packages in COPR and an ISO to build oneself. A project to show on GitHub, not a distribution to promote.
- Machines: MacBook Air 7,2 (Intel, Broadcom `wl`), Lenovo Legion (Intel + NVIDIA), a desktop with AMD. Drivers are detected automatically.
- The ISO never wipes a disk on its own: partitioning and the user account are set in the installer, everything else is automatic.

## Next, decided

- [ ] The user in the settings: the full name (AccountsService) and the password (`passwd` on a pseudo-terminal, so the keyring follows); Accounts becomes Online accounts; the name in the action center's header opens it. No picture, automatic login or other users
- [ ] A saved Wi-Fi network shared as a QR code, for a phone to join (`qrencode`)
- [ ] System sounds through `pw-play` and the freedesktop sound theme, each event with its own switch: volume, screenshot, USB, power, low battery, notifications (off by default)
- [ ] An external monitor's brightness over DDC/CI (`ddcutil`), after a test on the author's ultrawide
- [ ] The screen reader (Orca): research first

## Desktop

- [ ] The shell's sizes from one scale, changed live: fonts and the fixed sizes derived from a scale in the theme, so a new text size applies without a restart, as GTK does; it would also allow a quick larger shell, a compact density and larger touch targets
- [ ] Flatpak applications' permissions in the settings: camera, microphone, location and files, as GNOME has them
- [ ] Wi-Fi hotspot with a QR code to join (with the QR code above)
- [ ] Accessibility beyond the magnifier: high contrast, sticky keys, an on-screen keyboard (*the author's decision*)
- [ ] A proxy server for the system: manual or from a configuration address
- [ ] An automatic time zone by location, as GNOME has (Geoclue, with consent, then the nearest place in `zone1970.tab`); how GNOME does it first
- [ ] Finding files by name as a launcher mode (an index may need a package: *the author's decision*)
- [ ] Text from the screen: part of the screen to text in the clipboard, next to screenshots (`tesseract`: *the author's decision*)
- [ ] The laptop as the phone's hands-free set (Bluetooth HFP): PipeWire's `hfp_hf` role and telephony service, off by default. Doubtful on the MacBook, where SCO audio on Broadcom chips is troublesome
- [ ] The text size with a scale the session already sets: with `QT_SCALE_FACTOR` exported (2 on a HiDPI screen, say), a chosen text size replaces it rather than multiplying it. To decide how the two combine, in `shell-start` and in the restart check
- [ ] Recording shortcuts in a nested session: there `SUPER` binds are `ALT`, or `CTRL` where `ALT` is taken, and recording does not map them back, so `CTRL + ALT + 8` is saved as `SUPER + CTRL + 8`; a combination with both `CTRL` and `ALT` gets `CTRL` twice in `hypr/lib/binds.lua`
- [ ] Night light, postponed on 2026-11-30: `hyprsunset` goes through Hyprland's colour protocol, which matters with HDR, but its COPR package pulls in build tools at run time; `wlsunset` is small and in Fedora, but goes through the gamma ramp

## System

- [ ] Services the shell reads once and could show stale after they restart, as NetworkManager did: UPower, BlueZ, PipeWire and WirePlumber, UDisks, the notification and tray buses, logind, power-profiles-daemon, CUPS. Check each, and recover where Quickshell does not
- [ ] Drivers built before the restart, as DKMS does on Ubuntu: the update screen builds the akmods drivers for the new kernel. First why Fedora's hook leaves offline updates out (bug 1518401)
- [ ] Fedora 45 as a second chroot in the same COPR project, no second branch: `.packit.yaml`, files copied from Fedora in one folder per release, `%if 0%{?fedora}` for differences, CI for both, an upgrade tried in the VM, and the manual upgrade in `installation.md`. Until then a system upgraded to 45 gets no HyprDora updates
- [ ] Upgrading to a new Fedora release from the shell, as GNOME Software does, installed at restart with the update screen; after Fedora 45
- [ ] KDE Connect's ports only on trusted networks, rather than open in the default zone everywhere: a network marked trusted in the shell gets the `home` zone, where alone `kdeconnect` is open
- [ ] KDE Connect's remote input waits for the RemoteDesktop portal in `xdg-desktop-portal-hyprland` (1.5.0 lacks it); check each new version
- [ ] The author's ultrawide (3440×1440) stretched: a passive DisplayPort-to-HDMI adapter leaves only 16:9 modes. A mini DisplayPort to DisplayPort cable, or a custom 21:9 mode within the adapter's limit (2560×1080 at 50 Hz); to decide whether Displays offers custom modes, with its confirm-or-revert

## Publishing

- [ ] An install from the ISO on real hardware, after the release identity change and the welcome screen: the Broadcom and FaceTime drivers from the ISO, the welcome screen clicked through
- [ ] README: screenshots and a short tour of the shell

## Not planned

Left out after the comparison with GNOME, KDE and Cinnamon (2026-11-30): a window switcher on Alt+Tab, a task list on the bar, a hot corner, input methods for Chinese, Japanese and Korean, a wallpaper for each monitor and a slideshow, a colour picker. A battery charge limit returns with the Legion (the MacBook does not allow one). The overview is the shell's own rather than the Hyprspace plugin, which would have to be rebuilt for every Hyprland release.

Settled at the start: the old repository is `HyprDora-legacy`; MIT licence, with material from others in `THIRD-PARTY.md`; no automated tests, as Qt's test tools do not work with a `qs` shell, so linters, nested runs and a manual checklist.
