# Quirks

For those who change HyprDora's code: how Quickshell, Hyprland, polkit and the hardware behave where one would not expect it, found by testing. Read the section of what you are about to change; each entry explains code that may otherwise look unnecessary.

## Wi-Fi

- `Quickshell.Networking` works on the proprietary `wl` driver: scanning, signal and saved networks.
- `WifiNetwork.connect()` does not accept a password, so new networks go through `shell/scripts/nm-connect.py`. The helper also reports the exact failure and deletes the profile after a failed attempt.
- A wrong password can produce a kernel warning from `net/wireless/sme.c` with `wl`. The connection recovers on its own.

## Camera and suspend

- The FaceTime HD camera in the MacBook Air 7,2 (`14e4:1570`) has no driver in Fedora. `akmod-facetimehd` from the `mulderje/facetimehd-kmod` COPR builds one, and `facetimehd-firmware` from the same COPR carries the firmware, taken from Apple's driver package. Verified on the MacBook: `/dev/video0` at 1280x720 streams frames.
- The FaceTime HD driver (`facetimehd`, an akmod from COPR) must not be in the initramfs. An initramfs rebuilt on the running system takes every loaded driver, but not the calibration files this one reads at start, so the camera starts half set up (`Direct firmware load for facetimehd/1871_01XX.dat failed`) and the next suspend never wakes: the log ends at `PM: suspend entry (deep)`. `/usr/lib/dracut/dracut.conf.d/90-hyprdora.conf` leaves it out, so it loads from the disk after the root is mounted. `pm_trace` pointed at a memory block, a false match, and did not help here.

## Bluetooth

- Quickshell does not register a pairing agent, so devices needing a PIN or code confirmation require `shell/scripts/bt-agent.py`.
- After pairing, BlueZ reports `Connected` for the bare link, before audio profiles start, and `BluetoothDevice.connect()` then refuses. The shell calls `Device1.Connect` directly, retrying on `busy` and `InProgress`.
- Right after power-on, BlueZ can reject discovery with "Resource Not Ready" and may later end it by itself. Discovery is retried while the page is open.

## Hyprland

- `WlrKeyboardFocus.Exclusive` makes Hyprland route all clicks to that layer, so panels use `OnDemand` to keep the bar clickable.
- `mirrorOf` in `hyprctl monitors` is a monitor id, not a name.
- `hl.monitor` merges with the existing rule, so a rule must state `disabled = false` and an empty `mirror` to re-enable a screen or stop mirroring.
- In Lua mode, `hyprctl keyword` and old `dispatch` syntax fail. Use `hyprctl eval` and `hyprctl dispatch 'hl.dsp...'`.
- Hyprland reloads the config when a file loaded with `require` changes, but not one loaded with `dofile`.
- A reload runs the whole config again, which drops rules applied with `hyprctl eval`.
- `hyprctl dispatch TEXT` runs `return hl.dispatch(TEXT)`, so text placed inside it must stay an expression, and text from outside must be a quoted Lua string it cannot leave (see `Launcher.luaString`).
- `no_screen_share` paints a black box over a layer when a monitor or a region is captured, screenshots included, and leaves it out when a workspace is. While the layer's size is animated, the box can end a pixel above the layer's lower edge for a frame, so one row of it, the pop-ups' border, shows.
- If both `hyprland.lua` and `hyprland.conf` exist, `hyprland.lua` is used.

## Monitors

- Saved rules use `desc:` selectors, because connector names can change.
- The laptop screen is always saved as enabled, so booting without an external monitor cannot give a black screen. "External only" therefore lasts until the session ends: Hyprland turns the laptop screen on each time it reloads its configuration, and the shell turns it off again, as long as the same monitors are connected.
- The display key sends `SUPER + P` on laptops made for Windows, such as the Dell Latitude 7340 (`Fn + F8`), and `XF86Display` on others; both are bound.
- A watchdog outside the shell reverts a monitor change if the shell dies before it is confirmed.

## Power and backlight

- UPower's aggregate device has no health data. It comes from the physical battery.
- The charge limit is UPower's: the battery panel turns it on or off, for the whole computer, and UPower keeps it across restarts. UPower sets no levels of its own choosing: it takes those the battery holds, set in the firmware, or else stops at 80% and starts again below 75%. A battery without levels, such as the MacBook's, has no switch.
- On a Dell, UPower switches the firmware's charging mode to Custom for the limit and to Standard when it is turned off, so the firmware's Adaptive mode comes back only from the BIOS setup. A battery the limit holds is reported as waiting to charge, or as full from 90% up; with the limit on, the panel shows it as paused instead.
- `udev` does not report keyboard backlight changes, so the brightness file is watched with inotify, through `EventSources`.
- A laptop's own key for the keyboard backlight, as on the Dell Latitude 7340, changes it in the firmware; the kernel reports that only through `brightness_hw_changed`, which is watched too.
- A keyboard backlight with few levels (the Dell's has three, `max_brightness` 2) moves a whole level at a time: its slider stops at each, and a key goes one level on. Dell's light takes a new level through the kernel's queue and answers a read through the firmware, so a read just after a write can return the old level; reads finishing within 250 ms of a write are dropped and the level is read again after.
- The Dell's ambient light sensor sits behind Intel's sensor hub (`iio:device0`, `als`), and a single read from sysfs takes about 165 ms while the hub wakes it. `iio-sensor-proxy` reads it and reports only changes, about once a second while the light moves.
- `iio-sensor-proxy` is started by its udev rule when the sensor appears, so installed on a running system it would find nothing until the next start; the package's `%posttrans` reloads the udev rules and announces the IIO and hwmon devices again.
- Right after a claim `iio-sensor-proxy` reports its last value, 0 if it has measured nothing yet, and a light that has not changed is not reported again: the last value is taken unless it is 0.

## Audio

- Playback streams have `isSink == true`, so nodes are recognized by `PwNodeType`.
- A built-in Intel card plays through one profile at a time, and its speakers and a monitor's HDMI or DisplayPort, a USB-C monitor's too, are in different ones: WirePlumber keeps the speakers', so the monitor's output is no output at all until the profile changes. The sound panel lists the card's ports, whichever profile they are on, so the list stays as it is when the profile changes, and choosing one on another profile switches it, keeping the microphone, then makes its output the default. A monitor's port carries the name the monitor gives, such as LG ULTRAWIDE, or HDMI / DisplayPort when it gives none, as the sound card sees no difference between the connectors, a USB-C monitor's included. While the profile changes, the old output goes, WirePlumber falls back to another for a moment and the new one comes, so the panel marks the output chosen, not those in between; should the new one not come within 5 seconds, the output from before comes back and the panel says the change failed. The card's input is listed by its ports too, as the change makes it again. Quickshell knows nothing of cards, so they are read with `pactl`.
- WirePlumber makes a device the default by itself only once it has been chosen, and remembers each choice, so a device never chosen stays silent when it is connected. The shell asks then whether to switch to it, about a second after it appears: WirePlumber sets the default in a change of its own after the device's nodes appear and says nothing when it has decided. A device with both an output and a microphone gets a button for each choice, and a Bluetooth device changing profiles is not asked about again, as its PipeWire device stays. A monitor's HDMI or DisplayPort output on the built-in card is asked about by its port, which becomes available when the monitor is connected. A USB device does not say it is a headset; one with both an output and a microphone is taken for one.
- The microphone mute key's light (`platform::micmute` on the Dell) is lit by the kernel's `audio-micmute` trigger only while the built-in card's capture switch is off, whatever the default microphone is. The shell takes it over: writing 0 to a light's `brightness` removes its trigger, after which it keeps what is written.

## Notifications

- `expireTimeout` is in milliseconds, and -1 means the default.

## Quickshell

- `console.log` and `console.debug` are hidden by default; a `--log-rules` rule turns a category's debug messages on, and the log file of `qs log` keeps only what was shown.
- A singleton is created on first use, so its `IpcHandler` does not exist until something references it.
- Devices and adapters appear asynchronously. The UI must react through bindings rather than read state once at startup.
- `FileView` with `preload: false` does not load the file after `reload()`.
- A QML property cannot start with `on` followed by a capital letter, because it is treated as a signal handler.
- Icons from a theme require an icon theme at start: `//@ pragma IconTheme` or `QS_ICON_THEME`, which `shell-start` sets from the settings; the pragma would win over the variable.
- In Quickshell 0.2.1, changing `timeout` on a running `IdleMonitor` has no effect until `enabled` is turned off and on again, so `services/Idle.qml` does that whenever a timeout changes. Verified in a nested Hyprland.
- A live config reload does not pick up a newly added QML file, such as a new singleton: references to it are undefined until the shell restarts. `make install` therefore restarts the shell service.
- `FileView.watchChanges` follows a file through being replaced, removed and made again, but not a file missing when the watch starts, and deleting the file's folder ends the watch for good. The owners of watched files therefore make them when missing, and make them again after a deletion, which also starts a new watch.
- `FileView.setText` writes in the background and does not emit `saved`; with `blockWrites: true` the file exists as soon as `setText` returns.
- `FileView.setText` with the text it already holds writes nothing, and after a failed load it holds empty text, so an empty file cannot be made that way. The welcome screen's marker therefore holds a date.
- With `blockLoading: true`, `loadFailed` for a missing file arrives after `Component.onCompleted`, and `loaded` is still false there. Two files read at start arrive in either order, so code that needs both waits for both.
- A `FileView` reads its file as soon as it has a path, so a file to be read only when needed gets its path only then (`Extras.readFile`).
- Making an object from a `Component` while another object from the same component is still being made fails without a word. `EventSources` therefore attaches a stream's dependency with `Qt.callLater`.
- Properties given when an object is made can change, and emit their change signals, before the owner's handlers listen. `ScheduledTask` therefore acts only after `Component.onCompleted`.
- `PamContext` gives PAM's errors, such as an account locked by `pam_faillock`, as plain messages with `messageIsError` false. The lock screen keeps every line before the password prompt and shows them after a refusal.
- `qs ipc call` treats a function named `show` as its own subcommand, so no IPC function has that name.
- With `QT_QUICK_BACKEND=software`, which would save about 55 MB, the shell crashes as soon as a `ScreencopyView` appears (the window overview), and `ClippingRectangle` draws nothing, since it uses a shader.
- Processes the shell starts outlive it, because its service keeps child processes across a restart (`KillMode=process`) for programs opened from the shell. Every watch that runs as long as the shell, the streams of `EventSources`, therefore runs under `setpriv --pdeathsig TERM`.

## Privacy indicators

- Hyprland sends a `screencast` event for every screen capture, including the shell's own recording and a `grim` screenshot. The screen indicator therefore waits a second and ignores the shell's own recording.
- The camera indicator shows while an application takes the camera. Through PipeWire, that is while its video stream has an active link from a camera: a source with the role `Camera`, or one made by PipeWire's `v4l2` or `libcamera` factory. A stream linked from any other video source, the portal's, shares the screen. Quickshell does not count an application's video stream as a stream, so it is known by its class, `Stream/Input/Video`. Directly, as browsers take it, Linux says only who holds the device, not whether pictures flow, so holding it counts: `inotifywait` reports a camera opened or closed and `fuser` says who holds it. PipeWire and WirePlumber hold a camera for as long as they offer it, and a camera that works through libcamera, such as Intel IPU6 in newer laptops, from the start of the session; as PipeWire's links say whether pictures flow through them, their own holding does not count. They are known by their services' cgroups, which a sandboxed application cannot join, rather than by name, which any process can take. A camera plugged in later is noticed through `udevadm monitor`, which restarts the watch.

## Input

- A touchpad sends dozens of scroll events per gesture, so month changes in the calendar have a minimum delay (`calendarScrollDelay`).

## polkit

- Flatpak's `app-update` action implies `runtime-install`, so a runtime installs without a password whenever updates do, whatever a rule says about `runtime-install` itself.
- `pkcheck` and the D-Bus call report `polkit.result=auth_admin_keep` for an action that is nonetheless allowed through an implying action; only a check of every implying action shows why.
