# Workarounds

For those who change HyprDora's code: the code that works around a fault of another program, library or driver, kept because the author chose so (`docs/development.md`, Faults of others); everything else of the kind is in `docs/known-issues.md`. Each entry says whose fault it is, where the workaround is and how to tell whether it is still needed, so that it goes once the fault is fixed.

An entry's heading is its name, which the code carries in a comment, `Workaround: NAME`, where the workaround is; `make lint` checks that the two agree. Its `<!-- watch: PACKAGE VERSION -->` line names the package at fault and the version last checked: `tools/check-upstream.py` says when Fedora has a newer one, and once checked the line takes it.

## dell-keyboard-light-read

<!-- watch: kernel 7.3.8-200.fc44 -->

The Dell Latitude 7340's keyboard light (`dell-laptop`) takes a new level through the kernel's queue and answers a read through the firmware, so a read just after a write returns the level from before. `shell/services/BacklightDevice.qml` drops reads finishing within 250 ms of a write and reads again. Still needed if, with the settle timer removed, moving the keyboard light slider on the Dell makes it jump back.

## facetimehd-initramfs

<!-- watch: akmod-facetimehd unknown -->

The FaceTime HD camera's driver, from the `mulderje/facetimehd-kmod` COPR, reads calibration files at start that an initramfs does not carry, and loaded from one it leaves the next suspend without a wake. `configs/dracut/90-hyprdora.conf` keeps it out of the initramfs. Still needed if, on the MacBook with the line removed and the initramfs rebuilt, the log says `Direct firmware load for facetimehd/1871_01XX.dat failed` at start or a suspend does not wake. The version is the MacBook's to fill in at the first check.

## hyprland-mirror-source

<!-- watch: hyprland 0.57.2-4.fc44 -->

Hyprland ignores a mirror of a screen that was off until the same change turned it on, and extends the desktop instead, so going from External only to Mirror `shell/services/Displays.qml` turns the laptop's screen on first and asks for the mirror once it is on. Still needed if, with the screen `A` off, one `hyprctl eval` with a rule that turns `A` on and one that mirrors it on `B` leaves `mirrorOf` of `B` at `none` in `hyprctl monitors all`.

## hyprland-share-closing-layer

<!-- watch: hyprland 0.57.2-5.fc44 -->

On a shared monitor Hyprland paints the black box of `no_screen_share` over open layers alone, so a frame taken just after a layer closed can show it whole, which a heavily loaded computer does often. `shell/modules/notifications/Toasts.qml` empties the pop-ups' window half a second before it closes it, and does not let it get smaller while it is open. Still needed if, with that half second at 0, `tests/integration/shared-screen.sh` says `seen` for a shared monitor in some of ten runs in a test machine without a graphics card (`tools/headless-session.sh`), with three busy loops for each of its processors.

## iio-sensor-proxy-first-zero

<!-- watch: iio-sensor-proxy 3.8-2.fc44 -->

Right after a claim, `iio-sensor-proxy` reports its last value, 0 when it has measured nothing yet. Automatic brightness (`shell/services/AutoBrightness.qml`) takes it only once the next measurement confirms it. Still needed if `monitor-sensor` on the Dell, just after the service starts, prints `Has ambient light sensor (value: 0 …)` in a lit room.

## intel-vsc-slow-start

<!-- watch: kernel 7.3.8-200.fc44 -->

On laptops with an Intel IPU6 camera behind Intel's Visual Sensing Controller, such as the Dell Latitude 7340, the controller's driver (`mei_vsc_hw`, then `intel_vsc`) takes about 11 seconds to start. It does so in the background, but the kernel finishes loading most other drivers only once all such work is done, so `/boot/efi` and the login waited 12 seconds at every start. `configs/modprobe/hyprdora-camera.conf` keeps the driver from loading when its device is found, and `configs/systemd/hyprdora-camera.timer` loads it 15 seconds after the system's timers start, when the desktop is there. The camera works about 12 seconds after that, also in a browser started before it; a browser that looked for a camera while there was none may need a restart, and a device plugged in meanwhile may wait for its driver. Still needed if, on the Dell with the `blacklist` line removed, `journalctl -b -k -o short-monotonic` shows about 11 seconds between `silicon stepping version` and `Connected 2 cameras`, before the login screen.

## qt-touchpad-gesture-crash

<!-- watch: qt6-qtwayland 6.11.3-1.fc44 -->

Qt crashes when a touchpad swipe starts over a surface the program has just closed. The shell runs with `QT_WAYLAND_DISABLED_INTERFACES=zwp_pointer_gestures_v1` (`configs/systemd/hyprdora-shell.service`, and `hypr/autostart.lua` for `make dev`), as Hyprland handles the gestures. Still needed if, without the variable, a three-finger swipe started right after a panel closes, over where it was, crashes the shell. Other Qt programs can still hit it (`docs/known-issues.md`).

## quickshell-bluetooth-agent

<!-- watch: quickshell 0.2.1^git20260209.dacfa9d-5.fc44 -->

Quickshell does not register a Bluetooth pairing agent, so `shell/scripts/bt-agent.py` does, for devices that ask for a PIN or a code. It can go once `Quickshell.Bluetooth` offers an agent: see its documentation for the installed version.

## quickshell-bluetooth-connect

<!-- watch: quickshell 0.2.1^git20260209.dacfa9d-5.fc44 -->

`BluetoothDevice.connect()` refuses while `Connected` is true, as it is right after pairing, before the audio profiles start, so `shell/services/Bluetooth.qml` calls BlueZ's `Device1.Connect` itself, retrying while BlueZ is busy. Still needed if pairing headphones and then connecting them through `connect()` leaves them without sound.

## quickshell-component-nesting

<!-- watch: quickshell 0.2.1^git20260209.dacfa9d-5.fc44 -->

Making an object from a `Component` while another from the same component is still being made fails without a word, so `shell/base/EventSources.qml` attaches a stream's dependency with `Qt.callLater`. Still needed if, attached at once, a nested shell runs no `udevadm monitor --udev --subsystem-match=video4linux`, which the `camera` stream depends on; `q eventsources describe` lists it all the same.

## quickshell-idle-timeout

<!-- watch: quickshell 0.2.1^git20260209.dacfa9d-5.fc44 -->

`IdleMonitor` keeps its first timeout until it is turned off and on again, so `shell/services/Idle.qml` does that whenever a timeout changes. Still needed if, in a nested shell without the toggle, a shorter idle time set in the settings does not take effect.

## quickshell-pam-account

<!-- watch: quickshell 0.2.1^git20260209.dacfa9d-5.fc44 -->

`PamContext` checks the password but skips PAM's account step (`pam_acct_mgmt`), in which `pam_faillock` clears the count of wrong passwords, so `shell/services/Lock.qml` runs `faillock --reset` once the right one is accepted, at the lock screen and for a secret note. A rule in `/etc/pam.d/hyprdora-lock` cannot do it: `pam_faillock.so authsucc` after the login rules clears the count after a wrong password too. Still needed if `nm -D /usr/bin/quickshell` does not list `pam_acct_mgmt`; once it does, `hyprdora-lock` needs an `account` line as well.

## quickshell-video-streams

<!-- watch: quickshell 0.2.1^git20260209.dacfa9d-5.fc44 -->

Quickshell does not count an application's video stream as a stream, so the camera and screen indicators (`shell/services/Privacy.qml`) know it by its class, `Stream/Input/Video`. It can be simpler once Quickshell lists video streams: see the documentation of `Quickshell.Services.Pipewire` for the installed version.

## quickshell-wifi-password

<!-- watch: quickshell 0.2.1^git20260209.dacfa9d-5.fc44 -->

`WifiNetwork.connect()` takes no password, so a new network and the hotspot go through `shell/scripts/nm-connect.py`, which gets the password on standard input. It can go once `Quickshell.Networking` connects with a password: see its documentation for the installed version.
