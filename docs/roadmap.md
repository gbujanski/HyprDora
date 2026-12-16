# Roadmap

What is still to do, and nothing else: an item leaves this file in the commit that finishes it (`make lint` refuses a ticked one). What is done is in [the changelog](../CHANGELOG.md), how it was done in its commit (`git log --grep=<word>`, `git show <hash>`), and why the larger choices were made in [decisions](decisions/). The finished plan, with notes on each item, is in the history: up to 2026-12-02 in `git show $(git log -1 --format=%h -S'## 12. Resolved decisions' -- docs/roadmap.md)^:docs/roadmap.md`, up to 2026-12-15 in `git show 40aed6e:docs/roadmap.md`.

Items marked *the author's decision* need a new package or another choice, laid out with its pros and cons first.

## Goals

- One product in one repository: the shell, the Hyprland config, the packages in COPR and an ISO to build oneself. A project to show on GitHub, not a distribution to promote.
- Machines: a Dell Latitude 7340 (Intel Raptor Lake, IPU6 camera) is the main one since 2026-12-08, and a MacBook Air 7,2 (Intel, Broadcom `wl`) is tried now and then. NVIDIA and AMD drivers are still detected automatically, but untested since the other machines left on 2026-12-06.
- The ISO never wipes a disk on its own: partitioning and the user account are set in the installer, everything else is automatic.

## Next

In this order, each started once the one before it is committed.

- [ ] A battery charge limit, where the battery offers `charge_control_end_threshold` or `charge_types` (the Dell does, the MacBook not)
- [ ] Text from the screen: part of the screen to text in the clipboard, next to screenshots (`tesseract`: *the author's decision*)
- [ ] Accessibility beyond the magnifier: high contrast, sticky keys, an on-screen keyboard (*the author's decision*)
- [ ] Recording shortcuts in a nested session: there `SUPER` binds are `ALT`, or `CTRL` where `ALT` is taken, and recording does not map them back, so `CTRL + ALT + 8` is saved as `SUPER + CTRL + 8`; a combination with both `CTRL` and `ALT` gets `CTRL` twice in `hypr/lib/binds.lua`
- [ ] The laptop as the phone's hands-free set (Bluetooth HFP): PipeWire's `hfp_hf` role and telephony service, off by default. Doubtful on the MacBook, where SCO audio on Broadcom chips is troublesome
- [ ] The update at restart keeps its errors: `offline-update` writes them, such as a firmware device that failed or the disk's TPM not bound ahead, to its standard error, which goes to the shell through pkexec and is lost with the restart; they belong in the journal, where they can be read after it
- [ ] The start that installs updates says when they fail: a dnf transaction that fails sends Plymouth no message, so the screen keeps the last package and the bar, and nothing says the updates were not installed

## Later, while HyprDora has one user

- [ ] Fedora 45 as a second chroot in the same COPR project, no second branch: `.packit.yaml`, files copied from Fedora in one folder per release, `%if 0%{?fedora}` for differences, CI for both, an upgrade tried in the VM, and the manual upgrade in `installation.md`. Until then a system upgraded to 45 gets no HyprDora updates. Fedora 44's support ends on 2027-06-02, so this is done by April 2027 whatever else waits
- [ ] Upgrading to a new Fedora release from the shell, as GNOME Software does, installed at restart with the update screen; after Fedora 45
- [ ] An install from the ISO on real hardware, after the release identity change and the welcome screen: the Broadcom and FaceTime drivers from the ISO, the welcome screen clicked through
- [ ] README: screenshots and a short tour of the shell
- [ ] A proxy server for the system, manual or from a configuration address, once someone uses HyprDora on a network that requires one. Under Hyprland libproxy reads no desktop settings, so programs get it from the session's environment and Flatpaks through the portal; a Squid in a container and a VM with direct traffic blocked can test it

## Waiting for others

Each item names, in a `<!-- watch: PACKAGE VERSION -->` comment, what it waits for and the version last checked; `tools/check-upstream.py`, run before each release, says when Fedora has a newer one, so that an item is tried again rather than left waiting. Once checked, the comment takes the new version.

- [ ] The update at restart without a second disk password, postponed on 2026-12-15: `systemctl soft-reboot` into the update keeps the disk unlocked, and a full restart only when the update brought a kernel, firmware, microcode or a kernel driver. Tried in the test machine with an encrypted disk: it works, but Plymouth's start unit does not run again after a soft-reboot, so the update showed no splash (known issues); the author chose to wait rather than work around it. Check each new Plymouth for `plymouth-start.service` stopped by `soft-reboot.target` <!-- watch: plymouth 24.004.60-24.fc44 -->
- [ ] One password at start through `systemd-pcrlock` rather than a binding to PCR 7, postponed on 2026-12-15: `fwupd` would then update the TPM's policy before each firmware update itself, a new BIOS included, so no firmware update would ask for the recovery key. It waits for `systemd-pcrlock` to stop being experimental; moving to it means a policy in the TPM's memory and every disk bound again <!-- watch: systemd 259.10-1.fc44 -->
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
