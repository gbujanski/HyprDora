# Known issues

For those who use HyprDora: what does not work as it should, whose fault it is, and what it cannot do yet. Faults of other programs that HyprDora works around are in [workarounds](workarounds.md).

## Open

### Icons sit slightly off center in their buttons

**Priority: low.** Nerd Font glyphs are wider than their advance and drawn off its center, for example 2.2 px to the right for the camera icon, so the hover background of an icon button looks shifted. Moving each glyph by its measured ink offset did not help visibly and was reverted.

### Installer looks stuck during post-install setup

**Priority: low, nice to have.** The setup script ran for several minutes on the "post-installation scripts" step, with no sign of what is happening, so the installer looked frozen. Most of that time went to Flatpaks, which setup no longer installs since applications moved to the welcome screen (2026-11-24); the next install will show whether the wait is still long. One option is to show the script's progress on a text console with `chvt`, which is untested with the Wayland-based installer. Another is to move large packages to `%packages`, so they appear on the progress bar.

### One-off `br-connection-key-missing` from Bluetooth

**Priority: low. Cause unknown.** Earbuds returned this error once, and the next attempt succeeded. If it returns, save the `bluetoothd` logs from that moment.

### Browsers do not find an Intel IPU6 camera

**Priority: low, left as is for now.** On laptops with an Intel IPU6 camera, such as the Dell Latitude 7340, the camera works only through PipeWire, whose libcamera turns the sensor's raw picture into an image. Browsers from Flathub look for cameras in `/dev/video*` by default and take the IPU6's raw input there, so a page reports the camera in use or finds none, and the browser holds the device until it quits. Zen and other Firefox-based browsers work once `media.webrtc.camera.allow-pipewire` is `true` in `about:config`, followed by a restart; the setting stays in the browser's profile. Chrome needs `chrome://flags/#enable-webrtc-pipewire-camera`, which is reported to give a black picture in some cases. Fedora's own Firefox package uses PipeWire for the camera by default. HyprDora could set these for browsers on computers with an IPU6 camera, but that changes other programs' settings and can hide other cameras, such as a virtual one, from them.

### The screen is black for a moment between the boot splash and the desktop

<!-- watch: hyprland 0.57.2-4.fc44 -->

**Priority: low, left as is.** Hyprland sets the screen's highest colour depth (`max bpc`) to 8 bits at start, or 10 with a 10-bit rule, while the kernel starts with 12. The kernel takes any change of that limit as a full mode change, even where the picture stays at 8 bits, as on the Dell Latitude 7340, whose panel is then turned off and on again: 1.1 seconds, half of them the pause the panel needs in between. No setting of Hyprland avoids it. Fixed once Hyprland leaves the limit alone where it changes nothing (`setMaxBpc` in its `Monitor.cpp`).

## Limitations

- **Fedora 45:** not supported yet; HyprDora is built for Fedora 44 only. A system upgraded to Fedora 45 gets no HyprDora updates, and one installed from the ISO cannot upgrade, as `hyprdora-release` 44 requires Fedora 44's repositories. Stay on Fedora 44, supported until 2027-05-19, until HyprDora supports 45.
- **Enterprise and WEP networks:** the panel points to `nmcli` or `nmtui`.
- **OpenVPN with a login:** the shell cannot ask for a VPN password yet, so such a connection shows an error. Certificate-only OpenVPN and WireGuard work. OpenVPN has been tested only up to importing a file.
- **Notifications:** inline replies are not supported.
- **"Skipped OpenPGP checks" in the log of an update installed at restart:** expected. `dnf upgrade --offline` checks the signatures when it downloads the packages and stops on any problem; the install at boot then skips the check on purpose, and installs nothing if the system changed in between.
- **Lock screen and shell crashes:** the lock screen is part of the shell. If the shell stops while the screen is locked, the session ends and the login screen comes back, so unsaved work is lost. Hyprland never shows the desktop in between. If the shell is not running when a lock is requested, the screen does not lock.
- **A video pauses when the sound moves between a laptop's speakers and a monitor:** on a built-in Intel card both are outputs of one card that plays through one profile at a time, so changing between them replaces the output, and a browser pauses what was playing on an output that went away. Headphones over USB or Bluetooth are a device of their own, and changing to them pauses nothing.
- **The sound panel flickers for a moment when a laptop's speakers and a monitor are switched:** Quickshell 0.2.1 asks PipeWire about an output the change of profile has just removed, takes the error as fatal and connects again, so for about 50 ms it knows no sound device at all. Only the shell's view is affected; the sound plays on. <!-- watch: quickshell 0.2.1^git20260209.dacfa9d-5.fc44 -->
- **ONLYOFFICE opens smaller than its tile, with empty space around it, until maximized:** it draws its own title bar and a shadow around the window, and tells the desktop how wide the shadow is (`_GTK_FRAME_EXTENTS`), which Hyprland does not read for X11 windows, so the shadow's room counts as part of the window. With the system's title bar there is no shadow and the window fills its tile, without its own minimize, maximize and close buttons: close ONLYOFFICE and start it once with `onlyoffice-desktopeditors --system-title-bar`, which it remembers; `--custom-title-bar` goes back. <!-- watch: hyprland 0.57.2-4.fc44 --> <!-- watch: onlyoffice-desktopeditors 10.0.0-169.el7 -->
- **An encrypted disk asks for its password twice for an update at restart:** once for the start that installs the updates and once for the start after it. Restarting the system alone into the update (`systemctl soft-reboot`) would keep the disk unlocked, but Plymouth's `plymouth-start.service` is meant to run once per start of the computer (`RemainAfterExit=yes`) and stays active through a soft-reboot without a splash, so the update would install on a black screen, without its progress or the warning not to power off. <!-- watch: plymouth 24.004.60-24.fc44 -->
- **Qt and touchpad gestures:** Qt 6.11 crashes when a touchpad swipe starts over a surface the program has just closed. The shell never needs Qt's gesture events, since Hyprland handles the gestures, so it runs with `QT_WAYLAND_DISABLED_INTERFACES=zwp_pointer_gestures_v1`. Other Qt applications can still hit it. <!-- watch: qt6-qtwayland 6.11.3-1.fc44 -->
- **One password at start after a driver is built:** the password typed at start is kept for 30 seconds. When a driver is built for a new kernel before the login screen, which can take minutes, it is gone by then, so the login screen asks for it once more.
- **One password at start on a computer with two accounts:** firmware after which the start may ask for the recovery key, such as Secure Boot's revocation list, is offered to the account without it too, but only the account that turned it on gets the warning and can install it. For the other, Update and restart leaves that firmware out, and where nothing else waits it restarts for nothing and offers it again. Install it from the account that has one password at start.
