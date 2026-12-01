# Roadmap

Status: **accepted** · Created: 2026-11-08

The plan as accepted, and the record of the work since. Sections 2 and 3 show the repository and the system as first planned; the current state is described in [architecture](architecture.md) and [installation](installation.md).

## 1. Goals

- One product in one new repository with a fresh commit history. The old project is kept unchanged as `HyprDora-legacy`.
- A project to show on GitHub, not a distribution to promote.
- The installer is written from scratch. The shell is **moved** from GUI-demo, not rewritten, because it carries fixes found on real hardware.
- Three target machines: MacBook Air 7,2 (Intel, Broadcom `wl`), Lenovo Legion (Intel + NVIDIA), desktop with AMD. Drivers are detected automatically.
- The ISO **never wipes a disk on its own**. Partitioning and the user account are set in the installer; everything else is automatic.

## 2. Repository layout

```text
hyprdora/
├── shell/              # Quickshell shell (from GUI-demo)
│   ├── i18n/           # en.json, pl.json
│   └── scripts/        # nm-connect.py, bt-agent.py (section 4)
├── hypr/               # Hyprland Lua config (section 5)
├── configs/            # alacritty, hypridle, hyprpaper, SDDM theme, PAM for the lock screen
├── assets/             # wallpapers, bundled font and its license
├── packaging/          # RPM .spec files
├── kickstart/          # install description, ISO build, first-login step
├── docs/               # section 9
├── Makefile            # dev, lint, rpm, iso
└── LICENSE             # MIT
```

Shell name: `qs -c hyprdora`. User settings: `~/.config/hyprdora/settings.json`.

## 3. System composition

**`hyprdora` package (desktop):**

- Hyprland: `hyprland`, `hyprpaper`, `hypridle`, `polkit` (the shell is its agent), XDG portals, `xdg-utils`, Qt Wayland
- Shell and its dependencies: `quickshell`, `brightnessctl`, `playerctl`, `adwaita-sans-fonts`, `python3-gobject`, `libnotify`, JetBrainsMono Nerd Font (pinned version, OFL text included)
- System: PipeWire, WirePlumber, BlueZ, NetworkManager with Wi-Fi, `wpa_supplicant`, `iw`, `nmtui`, `power-profiles-daemon`, `gnome-keyring`, `gvfs`, `xdg-user-dirs`, CUPS, `system-config-printer`
- Desktop tools: `cliphist`, `wl-clipboard`, `grim`, `swappy`, `wf-recorder`
- Applications: `alacritty`, `btop`, Nautilus with a small extension (Set as Wallpaper, Open in Terminal), `gvfs-mtp`, `gvfs-smb`, Loupe, Showtime, Papers, `gnome-calculator`, `gnome-text-editor`, `gnome-disk-utility`
- Base tools: `git`, `curl`, `wget`, `tar`, `unzip`, `p7zip`, `pciutils`
- Look and login: Papirus, Bibata Modern Ice (24), dark GTK theme, wallpaper, SDDM with the Hyprdora theme
- Snapshots: `snapper`, a `dnf5` action that takes a snapshot around each transaction, `btrfs-assistant`

**Applications to choose (welcome screen, since 2026-11-24):** browsers (Firefox, Chrome, Chromium, Zen), the full codecs, media players, GIMP, ONLYOFFICE, mail, Discord, FileZilla, VS Code, Zed, Neovim with LazyVim, zsh with Oh My Zsh, Docker, Node.js, Java, .NET, virt-manager, Fedora Media Writer, Flatseal; then the default applications among them. Until then a personal layer installed most of these, and Zen as the browser, for everyone.

**Hardware-dependent (detected):** `wl` (Broadcom), the FaceTime HD camera driver (`akmod-facetimehd` from the `mulderje/facetimehd-kmod` COPR), VA-API from RPM Fusion (`intel-media-driver` or `mesa-va-drivers-freeworld`), NVIDIA.

- Hybrid laptop: desktop on the Intel GPU, NVIDIA on demand (`prime-run`). NVIDIA as the only GPU: environment variables included in the config.
- Secure Boot: a signing key is prepared only when Secure Boot is on and a module is built (NVIDIA, `wl`). In practice this means the Legion.

**Repositories:** RPM Fusion, `sdegler/hyprland`, `peterwu/rendezvous`, HyprDora's own `gbujanski/hyprdora`, Flathub; Microsoft, Docker, ONLYOFFICE and Google only when an application from them is chosen.

**Dropped:** `gum` menu, gaming stack, OpenCL/CUDA/ROCm, `vulkan-tools`, waybar, swaync, `wiremix`, `nwg-displays`, `nwg-look`, `bluetui` and the Rust build, VirtualBox, `lazydocker`, `hyprpicker`, KeePassXC, `sys-power.sh`, `power-profiles.sh`, `toggle_audio.sh`, `screenshot.sh` (replaced by section 6), `slurp` (same), `set-wallpaper.sh` and `save-monitors.py` (moved to QML, section 4), the `nwg-displays` window rule.

**Where things go:**

| Place | Contents |
|---|---|
| kickstart | repositories, drivers, system services, snapper, `/var/lib/docker` subvolume, keyring PAM |
| package | applications, shell, default configs, default applications, themes |
| first login | Oh My Zsh, `xdg-user-dirs-update` |

## 4. Shell

Carried over from GUI-demo: bar, action center, Wi-Fi, Bluetooth, audio, notifications, media, OSD, power page, displays, system stats, weather, calendar, brightness floor with IPC, low-battery warnings.

Changes during the move:

- Rename from `gui-demo` to `hyprdora`.
- Personal values move out of the code. `settings.json` overrides defaults: language, weather location, terminal command, `brightnessMinimum`, `calendarScrollDelay`. The weather module stays hidden until a location is set.
- `dev-on.sh`, `dev-off.sh`, `dev-binds.sh`, `install.sh` and `uninstall.sh` are removed, replaced by `make dev`.
- All comments and identifiers in English, all UI strings through i18n.

### Logic lives in QML

Anything that needs logic and can run in QML is written in QML. External programs such as `grim` or `hyprctl` are still called, directly through `Process`, with no wrapper scripts.

| Today | After the move |
|---|---|
| `screenshot.sh` | capture service in QML (section 6) |
| `set-wallpaper.sh` | `Wallpaper` service: `hyprctl hyprpaper` plus writing `hyprpaper.conf`. The Nautilus extension calls `qs -c hyprdora ipc call wallpaper set %f` |
| `save-monitors.py` | stage 2, with the move to Lua: `FileView` writes all of `monitors.lua` atomically and keeps the previous version as `.bak`. The block merging is no longer needed, because the file is fully generated |
| `dev-*.sh`, `install.sh`, `uninstall.sh` | removed, replaced by `make dev` and the RPM |

Verified on 2026-11-08 under `qs`: atomic `FileView` writes and XDG paths from `StandardPaths`, which replace `xdg-user-dir`.

**Two Python helpers stay, because QML cannot do their job:**

- `bt-agent.py` exports a pairing agent object on D-Bus, and QML cannot export D-Bus objects.
- `hyprdora-portal` is the wallpaper portal backend, so "Set as Background" in Nautilus, Loupe and other apps changes the HyprDora wallpaper. It exports a D-Bus object too.
- The Nautilus extension adds "Open in Terminal"; Nautilus loads extensions only in Python or C.
- `nm-connect.py` sends the Wi-Fi password over D-Bus. `Quickshell.Networking` does not accept a password, and passing it to `nmcli` as an argument would expose it in the process list.

**Shell stays only where the shell is not running:** kickstart `%post` and the first-login step.

### Internationalization

Qt's standard `qsTr()` needs a `QTranslator` installed from C++. The `qs` binary does not use one, and QML cannot install it, so `qsTr()` would always return the source text. HyprDora uses a small `I18n` singleton instead.

- `shell/i18n/<lang>.json`, flat keys. **Adding a language means adding one file.**
- `I18n.t("wifi.connecting", { ssid })`.
- Plurals as `one`/`few`/`many`/`other` objects, because Polish needs three forms. Languages with simple plurals need only `one` and `other`; a rule table in `I18n` selects the form.
- A missing key falls back to `en`. Dates and month names come from `Qt.locale()`, replacing the hardcoded Polish names.
- Setting `language`: `auto` by default, which uses the system language when a translation exists and `en` otherwise. `en` and `pl` ship from the start.

## 5. Hyprland in Lua

Verified on 2026-11-08 on a nested Hyprland 0.56.2: Lua config loads, and `require` works across files and directories.

```text
/usr/share/hyprdora/hypr/        # from the package, updated by dnf
├── init.lua                     # only loads the others
├── apps.lua                     # terminal, file manager, launcher
├── binds.lua                    # ALL default keybindings
├── autostart.lua  env.lua  look.lua  input.lua  rules.lua
├── gpu/                         # hybrid.lua, nvidia.lua (stage 6)
└── lib/                         # keybinding merging, named actions, user file loading

~/.config/hypr/                  # user files
├── binds.lua                    # keybinding changes
├── settings.lua                 # other overrides
└── monitors.lua                 # generated by the shell
```

`hypridle` and `hyprpaper` are separate programs and keep their `.conf` files.

**Keybindings in one place.** `binds.lua` is a plain list with no logic, one binding per line, grouped by topic:

```lua
return {
  -- Applications
  { "SUPER + T",      act.terminal,      "Terminal" },
  { "SUPER + E",      act.files,         "Files" },
  { "SUPER + SPACE",  act.launcher,      "App launcher" },

  -- Panels
  { "SUPER + A",      act.action_center, "Action center" },
  { "SUPER + Escape", act.power_menu,    "Power" },
  { "Print",          act.capture,       "Screenshot and recording" },
}
```

The user file lists only what differs:

```lua
return {
  { "SUPER + T", act.exec("kitty"), "Terminal" },  -- replaces the default
  { "SUPER + P", false },                          -- disables it
}
```

`lib/binds.lua` merges both lists, reports duplicate keys, then calls `hl.bind`. Descriptions allow a keybinding cheat sheet in the action center later and a generated table in the README. Brightness keys use the shell IPC with `brightnessctl` as a fallback when the shell is not running. The MacBook has no `Print` key, so capture also gets a `SUPER` shortcut.

**What Lua mode breaks.** Old `hyprctl` syntax returns errors (verified). The shell must be ported in the same stage:

| Location | Today | Without the change | After the change |
|---|---|---|---|
| `modules/bar/Workspaces.qml:64-65` | `Hyprland.dispatch("workspace N")` | clicking workspaces stops working | `hl.dsp.focus({ workspace = N })` |
| `services/Session.qml:18` | `hyprctl dispatch exit` | logout stops working | `hyprctl dispatch 'hl.dsp.exit()'` |
| `services/Displays.qml` | `hyprctl keyword monitor`, `--batch` | **monitor changes and automatic rollback stop working** | `hyprctl eval 'hl.monitor({...})'` |
| `scripts/save-monitors.py` | block in `monitors.conf` | saving the layout stops working | `monitors.lua` written from QML |

Verified on a nested instance with a virtual monitor: `hyprctl eval` with `hl.monitor` applies rules, including the automatic revert and the watchdog. A real external monitor is checked by hand.

## 6. Capture tool

One tool for screenshots and screen recording, GNOME style. One icon-only button with a tooltip in the action center, directly below the Wi-Fi and Bluetooth tiles, like today's power button. `Print` and a `SUPER` shortcut open the same tool.

- Opens straight into **area selection**: a dimmed overlay on every screen, drawn in QML. `slurp` cannot show a toolbar, so it is not used.
- Toolbar at the bottom: Area / Full screen / Window, Screenshot / Record, and a capture button. Esc cancels.
- The overlay and the action center hide before capture, so they never appear in the result.
- `grim -g` and `wf-recorder -g` receive the coordinates. Window geometry comes from `hyprctl -j clients`.
- **Screenshot:** saved to `Screenshots` in the XDG Pictures directory and copied to the clipboard. A notification offers editing in `swappy`. All of it is a QML service. The only inline shell is a one-line `sh -c` that redirects the file into `wl-copy`, because `Process` cannot send binary data to stdin.
- **Recording:** saved to `Recordings` in the XDG Videos directory. System sound and the microphone can be switched on in the toolbar, both off by default; recording both mixes them in a temporary PipeWire sink, because `wf-recorder` takes one source. A red indicator with elapsed time on the bar stops it without opening a panel. Stopped with SIGINT so the file is finalized. A notification opens the result. Hardware encoding through VA-API when available, because software encoding is heavy on the i5-5350U.

## 7. Code conventions

- **English everywhere in the repository:** code, comments, Markdown, commit messages.
- **One-line comments only where truly needed.** They explain why, not what.
- **Doc comments on functions:** purpose, parameters, return value, JSDoc style in QML/JS, LuaLS `---@param` in Lua, docstrings in Python, a header comment in shell scripts. Required in services, libraries and scripts; trivial signal handlers are exempt.
- **Commits:** Conventional Commits (`feat(shell): ...`), one branch per stage, merged to `main`.
- **QML before scripts:** logic that can run in QML is written in QML (section 4).
- **Linters:** `qmllint`, `qmlformat`, `shellcheck`, `ruff`, `stylua`. CI on GitHub Actions runs the linters; RPM builds can be added later.
- Documentation changes land in the same commit as the code they describe.

## 8. Testing

No automated tests: Qt's test tools do not work with a `qs` shell without workarounds. Changes are checked by the linters, `Hyprland --verify-config` for the Lua config, and manual testing, with a checklist for hardware and interaction (Bluetooth, Wi-Fi, touchpad, monitors) in `docs/testing.md`.

## 9. Documentation

Markdown in `docs/`, rendered by GitHub. GitHub Pages can be added later from the same files.

```text
docs/
├── architecture.md      # how the parts fit together, what changes where
├── installation.md      # ISO, kickstart, packages
├── development.md       # make dev, adding a language, adding a keybinding
├── testing.md           # manual hardware checklist
├── hardware-quirks.md   # BlueZ, wl, Hyprland focus and other findings
├── roadmap.md           # this plan
├── known-issues.md
└── decisions/           # one short file per decision: context, decision, rejected options
```

The first decision records: RPM + kickstart over scripts and `bootc`, one repository, moving the shell instead of rewriting it, Hyprland in Lua, custom i18n over `qsTr`, Open-Meteo, `OnDemand` keyboard focus, perceptual brightness curve with a floor. The findings and results recorded in GUI-demo's `PLAN.md` are distilled into these files.

## 10. Development mode

`make dev` starts the shell from the repository in a nested Hyprland, without touching the running session. Until stage 2 it uses the minimal `hypr/dev.conf`, then the repository's Lua config. Config files are redirected to `build/dev/config`. Verified: a nested Hyprland runs alongside the live one and is controlled separately with `hyprctl -i`.

## 11. Stages

Stages 0 to 5 are done. Each stage ends with something that can be run and judged. Commits follow the "test, then approve" flow.

| Stage | Scope | Done when |
|---|---|---|
| 0 | New local repository, layout, license, `Makefile`, linters, docs skeleton, first decision records | repository exists locally |
| 1 | Move the shell in logical commits; rename; `settings.json`; English; i18n with `en` and `pl`; `Wallpaper` service; `make dev` | shell runs from the new location |
| 2 | Hyprland config in Lua, keybindings, shell port to the new commands | laptop runs on Lua; monitors, logout and workspaces verified |
| 3 | Displays: snap to the center of a neighbor's edge, as a third option next to the two corners, so an ultrawide lines up with the laptop. Then the capture tool (section 6) | a screen can be centered on an edge; screenshot and recording work from the panel and shortcuts |
| 4 | RPM packages (`hyprdora`, personal layer) built locally | package installs on clean Fedora in a VM |
| 5 | Kickstart and ISO (`mkksiso`), first-login step, tests in virt-manager | ISO produces a working desktop in a VM |
| 6 | Real hardware: MacBook, then the AMD desktop, then the Legion (NVIDIA, Secure Boot) | MacBook done; the AMD desktop and the Legion are postponed |
| 7 | The backlog below | as needed |

The MacBook is reinstalled only after the ISO passes VM tests and a backup is made.

`qs -c hyprdora` finds the packaged shell through `/etc/xdg/quickshell/hyprdora`. The login session starts Hyprland with `--config /usr/share/hyprdora/hypr/init.lua`, so the desktop works before any user file exists.

### Backlog

Agreed on 2026-11-11, in this order. Items marked *plan first* start with a short design to approve.

Safety and stability:

- [x] Automatic shell restart, since the idle lock lives in the shell
- [x] Power button: a short press does nothing, holding it for 2 seconds powers off
- [x] Test a rollback to a snapper snapshot: `hyprdora rollback`, package protection and a space limit for snapshots (see recovery.md)
- [x] System restore in the settings, for when the desktop still works: after the administrator password, a window lists the snapshots taken before changes, with a confirmation before restoring; a "create snapshot" entry below it
- [x] Snapshot entries in the boot menu (research): dropped for now, since there is no ready solution. grub-btrfs is not in Fedora's repositories and does not check that a snapshot has modules for the kernel in the separate `/boot`. Tested in a VM: Fedora boots a read-only snapshot through a hand-made BLS entry (only auditd fails), so own entries in `/boot/loader/entries`, refreshed after dnf and cleanup, plus `hyprdora rollback` accepting a system run from a snapshot, would work if wanted later
- [x] `hyprdora update`: dropped. Once packages come from a dnf repository, every `dnf upgrade` updates them, so no separate command is needed

Quick fixes:

- [x] `SUPER + B` opens the browser
- [x] Function keys: media keys verified (F7 to F9 send the expected codes), keyboard backlight (F5, F6) and F4 (Launchpad) opens the launcher
- [x] Center the capture and settings icons in the action center: moved to known issues, low priority
- [x] Spinner while scanning for Wi-Fi networks and Bluetooth devices
- [x] Fedora Media Writer installed by default, in hyprdora-extras

Medium:

- [x] Resize and move a capture selection by its edges instead of drawing it again
- [x] Reorganize the action center: notifications and the media player open next to the clock, devices and application volumes unfold under each volume row, display settings moved to the settings menu
- [x] Ethernet icon, shown only while a cable is connected (built without hardware to test)
- [x] VPN: a tile and a page in the action center to import WireGuard and OpenVPN files, connect, disconnect and delete, with an icon shown only while a VPN is active
- [x] Bluetooth headset options (research): dropped. WirePlumber switches between the playback (A2DP) and headset (HFP) profiles by itself and picks the best codec; noise cancelling of the headsets is controlled only by their makers' software. Software noise suppression for the microphone (RNNoise, in Fedora) remains possible if wanted later
- [x] Icons while an application uses the microphone or the camera
- [x] Icon while an application records or shares the screen
- [x] Idle pause ("coffee"): a toggle that stops dimming, locking and suspending for a while
- [x] Notice on the bar when system updates are available, installed in a terminal on click
- [x] Keyboard shortcut cheat sheet in the settings, read from Hyprland so the user's own bindings show too

Second round, agreed on 2026-11-12, done before the large items:

- [x] A click outside the settings menu closes the whole action center
- [x] Scrolling the action center is not caught by a slider under the pointer
- [x] `make install` makes the shell flash once, not on every replaced file
- [x] Battery icon white by default, colored only when low, with a charging bolt on power
- [x] Missing folder shortcuts in the Nautilus sidebar: the first login bookmarks the user folders, as xdg-user-dirs-gtk does on GNOME
- [x] Battery panel on a click on the battery icon: power profiles and time to empty or to full
- [x] While updates wait, the power menu offers update and power off, update and restart: Flatpaks first, then `dnf upgrade --offline` downloads the packages and `dnf offline reboot` (with `--poweroff` for the first) installs them at boot (tested in a VM: 11 updates installed at boot with snapper snapshots before and after; power off without packages just powers off)
- [x] Touchpad gestures in the shortcut list, written by hand because Hyprland does not list them
- [x] Automations in the settings: do not disturb, coffee and muted sound on a schedule of hours and weekdays (on when the hours start, off when they end); sound back on when headphones connect; a VPN that connects on any network except listed home Wi-Fi networks, which disconnect it
- [x] Login and lock screens: SDDM keeps its terminal look, now in the shell's colors, with recovery help under `/help`; its Caps Lock state is not available under Wayland (SDDM's Wayland keyboard backend is a stub), so only the lock screen shows Caps Lock. hyprlock is replaced by a lock screen in the shell that looks the same; only a successful PAM check unlocks it, and a shell that stops while locked ends the session

Third round, proposed on 2026-11-14, in this order:

- [x] A click on a notification without a default action opens the application that sent it, as GNOME does. Found with the Nextcloud desktop client: it sends one summary such as "3 notifications" with no text and no actions, keeping the details in its own window, and a click did nothing
- [x] No flash of the desktop at sign-in: Hyprland showed its own wallpaper, logo and splash text before hyprpaper drew HyprDora's wallpaper; it now shows plain black, the color of the login screen. The shell also moved a lone laptop screen from its saved position in the docked layout to 0x0 at sign-in, which reconfigured the screen so it flashed and slid in from a corner; it now does that only after a monitor is unplugged
- [x] Updates: the list of packages to install, and showing the notice less often, like GNOME Software (ordinary updates about once a week, security updates at once) rather than every day, as Fedora publishes them
- [x] Network printers and scanners: a settings category lists the added printers (default, remove) and the driverless network printers found (add), and the scanners `sane-airscan` finds, which need no adding; Simple Scan and system-config-printer for the rest, the latter only under "more settings" and hidden from the launcher
- [x] Prefer a saved fixed Wi-Fi network over a phone hotspot at start and on wake: a hotspot (an Android one is metered, an iPhone one has the gateway 172.20.10.1) gets a lower autoconnect priority in NetworkManager, so a fixed network in range wins, while a hotspot chosen by hand stays
- [x] Icon theme chosen under Appearance, Papirus or Adwaita, for the shell and GTK applications together: Quickshell reads it at start from `QS_ICON_THEME`, which `shell-start` sets from the settings, so a new choice restarts the shell. Tela is not in Fedora, so it is left out
- [x] Background applications such as Nextcloud in the bar: already shown by the tray
- [x] About in the settings: the computer's name, changed in place (the pretty name and a network name made from it, through systemd-hostnamed after the administrator password), and the model, processor, memory, graphics, disk, system and its type, windowing, support end and versions, with a button that copies them as text

Fourth round, proposed on 2026-11-16, in this order:

- [x] No brightness indicator when the screen dims or brightens for idleness: the shell sets those levels quietly
- [x] Printer settings hidden from the launcher; they open from "more settings" under printers and scanners
- [x] Metered ("taryfowe") connections, as GNOME, Windows and macOS do: on them nothing downloads in the background (the repository refresh and the Flatpak check wait, installing by hand still works); every saved Wi-Fi network has a switch, since a router with a SIM card does not report it; an Android hotspot reports itself and an iPhone hotspot is marked automatically. The updates panel always shows how much the updates download
- [x] A full-screen "downloading updates" screen before an update and restart or power off, held as a session lock so shortcuts and applications are out of reach: updates and megabytes downloaded, and only "power off now" while it downloads; after a failure, which changed nothing, also try again or back to the desktop. The download runs as a system service that holds off sleep and the lid switch
- [x] HyprDora's own boot theme (Plymouth): black, the login screen's ">:" prompt in the same place typing a short English log, each finished line moving up with "[ ok ]", paced by Plymouth's boot estimate; a text progress bar while updates install. The splash starts on the real graphics driver and stays until the login screen draws, the console clears the firmware's picture (fbcon=nodefer), and the GRUB menu is hidden unless Esc is pressed
- [x] An installer that does not look stuck: the installer checks no package signatures, so every package from outside Fedora comes from the ISO itself, each checked at build time against a pinned key (packaging/iso/build-repo.sh), and the installer counts them with the rest; drivers are picked by %pre from the PCI devices; Fedora comes through metalinks. The post-install setup only configures and installs the two Flatpaks, about three minutes. Not yet seen on real hardware: the Broadcom and FaceTime drivers from the ISO
- [x] A HyprDora logo: a lowercase h of rounded green blocks on a dark tile, and one round stroke up to 32 px; drawn by packaging/logo/make-logo.py, shown in the README, on the about page, as the icon named hyprdora, and as the bar's button for the action center
- [x] HyprDora's own name, as Fedora asks of remixes ([decision 9](decisions/0009-own-release-identity.md)): hyprdora-release (os-release "HyprDora 44", ID=hyprdora, ID_LIKE=fedora; Fedora's presets, dnf defaults and RPM macros kept) and hyprdora-logos replace fedora-release and fedora-logos on the ISO; the installer, still Fedora's, gets HyprDora's name, logo and colours from a product.img, and its boot menu names HyprDora
- [x] F3 (Mission Control on a Mac keyboard) and three fingers up open an overview in the shell, no Hyprland plugin: the current workspace's windows with live previews (ScreencopyView of each toplevel), a click, or arrows and Enter, switch to one; a strip of workspaces at the top, a click switches, and a window dragged onto one moves there without following it. The launcher moved to a pinch with the thumb and three fingers, as Launchpad on a Mac
- [-] Google and Microsoft calendars, investigated on 2026-11-17 and dropped for now: no simple, clean way exists. Reading and changing events needs an OAuth application registered with Google and Microsoft. Borrowing GNOME's through GNOME Online Accounts works only with GOA's own window, which has no command line, and its sign-in library (libgoa-backend) is declared unstable API that shows its own GTK dialog. Registering HyprDora's own application means Google's verification (a verified domain, privacy policy and video) and, for Microsoft work accounts, a verified publisher, which needs a company. Read-only private iCal addresses would avoid all that but were not wanted. Maybe one day, not soon. The calendar helper was split into modules (core, caldav, nextcloud, local, cli) on the way
- [x] An offline calendar, kept on this computer only: one iCalendar file per event in ~/.local/share/hyprdora/calendars/local (a directory only its owner may open), shown with the Nextcloud calendars and on its own without any account; repeating events are expanded by the helper with dateutil; no attendees, as nothing would send invitations. The form offers the calendar used last
- [x] A place to find applications: GNOME Software, which lists RPM repositories and Flathub by category and name, chosen over Bazaar (Flathub only) and KDE Discover (Qt, about 530 MB); its updates are off (allow-updates=false), so they stay with the shell's panel. It would stay in the background as a 400 MB service, so the shell quits it a few seconds after its last window closes (`quitWithLastWindow` in the settings). Installing and removing software asks for the administrator password again, kept for 5 minutes, and importing a repository key asks every time, overriding Fedora's rules that let wheel do both silently
- [x] Notification history across restarts: saved to ~/.local/state/hyprdora/notifications.json in a directory only its owner may open, for 7 days and at most 100; a saved entry keeps its application's icon and a click opens the application, while actions and pictures stay with the sending program. Transient notices and those of screenshots and recordings are not kept

Large:

- [x] New application launcher in the shell instead of rofi: a list near the top of the screen with search that forgives diacritics and typos, most used first, a calculator, `>` to run a command and a web search; clipboard history in the same window. Opened by SUPER + SPACE, F4 and a three-finger swipe up
- [x] Light and dark theme in the settings, under Appearance: the shell, GTK and libadwaita applications, and through the settings portal Flatpaks and browsers; the terminal, login and lock screens stay dark
- [x] Online accounts in the settings, added only through the provider's own sign-in in the browser (Nextcloud Login Flow v2 for now); the app password is kept in the keyring and revoked on sign-out
- [x] Calendar events from Nextcloud over CalDAV, with a cache for use away from home: dots on days with events, today's events shown at once and another day's on a click; adding events with a description, repetition (with an optional last day) and attendees invited by Nextcloud; deleting an event, or one occurrence or the whole series of a repeating one; details on a click; reminders as notifications. Editing existing events is left to Nextcloud. GNOME Calendar with evolution-data-server was tried first and dropped: it adds CalDAV only through GNOME Online Accounts in GNOME Settings
- [x] Disk encryption with one password at start (decided): not automated. LUKS for the whole disk is chosen in the installer as before; TPM unlocking is set up by hand where wanted (`systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7`, `tpm2-device=auto` in `/etc/crypttab`, `dracut -f`). An automatic first-boot setup was built and tested in a VM, then dropped as not worth it
- [x] Backup of personal files in `/home` (decided): HyprDora does nothing. Files are kept by syncing with Nextcloud, whose official desktop client is installed by hand where needed; a one-file archive was considered and dropped
- [x] Password prompt for administrator actions in the style of the shell, replacing hyprpolkitagent: the shell is the session's polkit agent and shows polkit's message and action id; polkit's own helper checks the password
- [x] Default applications in the settings: browser, mail, files, terminal, text editor, images, video, music and PDF, written to `mimeapps.list` and `xdg-terminals.list`, which SUPER+E and SUPER+T follow

Fifth round (2026-11-19):

- [x] Touchpad scrolling direction in the settings, shown only when a touchpad is present
- [x] Wi-Fi and Bluetooth tiles: the arrow to their page has a grey hover that looks off on a switched-on tile, and flashes dark green before turning grey
- [-] Renaming a file or folder in Nautilus: after a few presses of an arrow key, or holding it, the cursor jumps one character back and forth. Not HyprDora's: Nautilus's own rename popover only (Nautilus 50.4, GTK 4.22.5); its location bar, Text Editor, GNOME Software's search and the save dialog's name field behave. HyprDora's Nautilus extension only adds a menu item. Left to Nautilus; no matching report found on 2026-11-19
- [x] Removable drives on the bar (USB sticks, SD cards, USB disks): an icon while one is plugged in, a list on hover, and safe removal of each, which also powers it off as on Windows, with a clear sign when a drive cannot be removed yet
- [x] Update and restart: the download count showed 5/5 and 1 kB, then about 5/25 and a few MB, while the update panel said 600 MB
- [x] The sound icon on the bar opens a sound panel of its own, as Wi-Fi, Bluetooth and the battery have theirs; the sound controls are one component, used both there and in the action center, so the two look the same
- [x] On-screen indicators (volume, screen and keyboard brightness) only for a change the user makes: keys, a headset's buttons or another device's controls, and not for an automatic one, such as the volume of the next output after Bluetooth headphones disconnect. The indicator is started by the user's action rather than by every change of the value
- [x] With an external screen connected, an icon on the bar opens the display settings, the same as on the settings page, for quick changes (tested in a nested Hyprland; not yet with a real external screen)
- [x] Calendar in two columns: the month and the weather on the left, the selected day's events on the right, always shown, with "No events today", "tomorrow" or "on this day" when there are none; the panel is as tall as the left column, and a long list or the new event form scrolls
- [x] Weather and date on the bar as one element: hovering either lights up only itself, which suggests two separate things, while both open the same panel

Review of the whole project (2026-11-19), in stages, each decided on before anything changes; what one stage finds may change the next:

- [x] 0. A map: every module, component, service and script, and what uses what
- [x] 1. What belongs where: settings that deserve the action center or the bar, things buried too deep, things missing. Decided:
  - [x] A1. The action center's displays page goes; nothing opens it any more, and the displays live in the settings and the bar's panel
  - [x] A2. The bar's power profile icon opens the battery panel, which holds the profiles, not the whole action center
  - [x] A3. Restoring the system and taking a snapshot leave the list of setting categories as one category, "System restore", whose page holds both
  - [x] A4. The settings menu in groups: devices; look and behaviour; region; account and system
  - [x] After the review: a keyboard shortcut cheat sheet on a key (B1); keyboard layouts in the settings, with a bar indicator for more than one (C1); "Mouse and touchpad" with pointer speed and tap to click (C2); choosing the wallpaper in the settings (C3), built in commit f6e2fb5
  - Not done: a do-not-disturb tile and a dark theme tile in the action center, night light. Kept as they are: Wi-Fi, Bluetooth and VPN open the action center's pages from the bar; the system card stays in the action center
- [x] 2. Shared components: one component wherever two places show the same thing (Wi-Fi, Bluetooth, sound, buttons that differ only in their icon), with what differs passed in; values written in place of Theme's tokens
  - [x] S1. One frame for the panels at the bar (BarPanel): the window, closing by a click outside and Esc, the delay before the window goes, the slide in, the background
  - [x] S2. One way to open panels in Panels.qml instead of a copy of open, close, toggle and IPC per panel; the IPC names change, and every script and binding that called the old ones changes with them
  - [x] S3. Font sizes and corner radii as named tokens in Theme instead of numbers written in place
  - [x] S4. One list row (ItemRow): icon, title, subtitle, buttons on the right, hover and the active row's highlight
  - [x] S5. One delete button that asks for a second click; deleting a VPN connection or a printer, one click so far, asks for it too
  - [x] S6. One row with a slider for brightness and volume
  - [x] S7. ConfirmButton among the shared components
  - [x] S8. Wi-Fi's, Bluetooth's and VPN's icon and summary worked out in their services, with a shared base where their logic overlaps
  - [x] S9. Shared empty and loading states
  - [x] S10. One page header with a back arrow: only the action center has one, so instead Title, the bold title nine panels, windows and pages drew on their own
  - [x] S11. One scrolling area with the thin scroll bar, used by the action center, notifications, updates and the calendar
- [x] 3. Code quality: better ways to solve a problem, clean code, dead code, translation keys unused or missing in one language, background processes, timers and polling, keyboard use (Esc, arrows) the same in every panel
  - [x] EventSources in shell/base: every watch of the local system goes through it, one process, file watch or poll per source however many listen, started on the first listener and stopped after the last, ending with the shell and restarted if it fails (nmcli monitor, udisksctl monitor, pactl subscribe, the settings file, monitors.lua, backlight, update progress, Caps Lock, VPN counters)
  - [x] B3. The camera watched with inotify (inotify-tools) instead of a process every 4 seconds
  - [x] settings.json and monitors.lua made by the shell when missing, at start or after being deleted, with a note on top: watching needs a file, and a deleted folder ends the watch
  - [x] Memory: measured, nothing changes. The shell's ~128 MB RSS is ~105 MB of its own (56 in RAM, 30 swapped out, 20 of graphics buffers); a bare Quickshell takes 26, the JavaScript heap ~4, the rest is QML objects; no leaks. The one large saving, software rendering (about 55 MB), crashes the window overview and gives up the media cover's rounded corners and any GPU effect, so it is not worth it
  - Kept: B5, the Bluetooth discovery retry every 3 seconds; it runs only while the Bluetooth page is open and discovery is off, and a discovery BlueZ refuses right after power-on changes no state an event could follow
  - [x] B6. ScheduledTask: one policy for when downloads run (not offline, waiting on a metered network unless allowed, catching up after the network returns or after waking); weather downloads on a metered network, updates wait, the calendar reads its local calendars offline too and reads again when the network returns; the data stays in its services
  - [x] A1. The media panel's position moves while the panel is open, not the action center; A2. notification times refresh with the notification panel
  - [x] C1, C2. Unused icons and translation keys removed
  - [x] D1. The calendar's event form in a file of its own; D2. the display layout's geometry out of Displays.qml into DisplayGeometry.js, moved without changes
  - Kept: Capture.qml and Network.qml whole; arrows in the action center's lists
- [x] 4. Security, on the code as it stands after the stages above; anything serious found earlier is reported at once
  - [x] S1. The launcher passes what it runs to Hyprland as a Lua string the text cannot leave; a clipboard entry, which any web page may fill, could close the old long string and run a command of its own (shown in a nested Hyprland)
  - [x] S2. Online accounts: https only, in the shell and the calendar helper; the server typed is kept, the sign-in and poll addresses must lead back to it, a login has no control characters, and every value given to curl is escaped
  - [x] S3. ptrace limited to a program's own children (kernel.yama.ptrace_scope = 1), so a program running as the user cannot read the memory of the shell, the keyring or a browser
  - [x] S4. Installing a Flatpak runtime passes without a password because Flatpak's app-update implies it; adding a remote still asks, so it stays, and the rule no longer lists it
  - [x] S5. Ten wrong passwords lock the account for five minutes on new installs (faillock); the lock screen shows PAM's reason
  - [x] S7. Clipboard history in memory only ($XDG_RUNTIME_DIR), so a password copied by hand never reaches the disk; it ends with the session
  - Kept: disk encryption stays the installer's choice; Hyprland's permission system and fake password windows, which the shell cannot prevent
- [x] 5. Documentation: docs/ and the README describe what the code does after the review
  - [x] The README's layout and links, the architecture (folders, EventSources and ScheduledTask, panels, root helpers), make install, the testing checklist, known issues, every installed file, and hardware quirks found in stages 3 and 4
  - [x] docs/security.md, and decisions 10 (EventSources and ScheduledTask) and 11 (stricter security settings)
  - [x] The nested test runner in the repository: tools/nested-test.sh
  - [x] Comments that still placed the notification history in the action center
  - [x] Toasts end when the notification panel opens, which lists them, and a notification arriving while it is open shows only there
- The whole project is in scope: the shell, the Hyprland config, scripts, packaging and the kickstart

Terminal and editor (2026-11-22), as VS Code takes too much of 8 GB:

- [x] Zed from Flathub on new installs, beside VS Code
- [x] Alacritty opens in tmux: one shared session, each window its own view of it and a new tab in its folder; tmux's own key bindings, with the mouse on and tabs counted from 1
- [x] LazyVim as Neovim's default config from hyprdora-extras, with the languages used here, QML through qmlls, and Diffview; its tools (ripgrep, fd, lazygit, tree-sitter, gcc) as dependencies

Fixes from daily use (2026-11-22):

- [x] Every text file type opens in the text editor: the package writes them from the MIME database, leaving out tables, mail, playlists and other text not meant for an editor; a new editor in the settings takes them all, except types given an application of their own
- [x] Wi-Fi, Bluetooth and VPN open their action center page in a panel of their own under their bar icon, which lights up; the sound and battery icons light up too, and the power profile joins the battery as one button
- [x] Ctrl+C takes a screenshot of the selected area, as Enter does
- [x] The shell's own notifications show a glyph of its icon font, colored by their tone, instead of a theme icon
- [x] Translations in alphabetical order, checked by make lint

Analysis of items 6, 8 and 4 (2026-11-22):

- [x] A busy drive names each program with what it does there: writing, running from it, a folder open in a terminal, a file open. Programs that only read a file there and write nowhere can be closed with "Close and remove" (a second click confirms, SIGTERM only, then one more try); one that writes is never closed, as a copy cut short looks whole. No forced (lazy) unmount and no waiting on a program to end
- [x] "Can be removed safely" and "Restore point created" show for a few seconds and leave nothing in the history
- [x] Notifications with a `device.*`, `network.*` or `presence.*` category, from any application, are kept only for the session
- [x] Logging in categories `hyprdora.<service>`; a development copy shows debug messages, an installed shell leaves out other components' noise (1644 of 1935 journal lines in two days were one Fedora desktop file); streams that end and run again, and files made again, leave one info line
- [-] "Can be removed safely" closing when the drive is pulled out: after UDisks powers a USB drive off it is gone from the system, and pulling it out reports nothing, neither through udev nor the port's `state` file in sysfs (tried with a USB stick on 2026-11-22)
- [x] A `udisksctl monitor` outliving shell restarts (once, on 2026-11-22): not reproduced, as every stream ended with the shell in a test; to look at again if the journal reports a left-over process that stays

Step 2, features held back during the review (2026-11-22):

- [x] One `Input` service writes `input.lua` whole from the settings: keyboard layouts, pointer speed, the touchpad's scrolling and tap to click; without layouts chosen, the installer's (localectl) apply, so the first-login step no longer writes `settings.lua`
- [x] "Mouse and touchpad" in the settings, always shown: one pointer speed for both, the touchpad's settings when there is one (C2)
- [x] "Keyboard" in the settings: layouts and variants by name from xkeyboard-config, in the interface's language through gettext; added by searching, moved up to be the default, removed. With more than one, the bar shows the active one, a click or `SUPER + CTRL + Space` switches, and the OSD names the new one (C1)
- [x] Wallpapers in the appearance settings: HyprDora's own as thumbnails, and "+" for a picture of one's own through a file dialog; the path is kept in `settings.json` (C3)
- [x] A cheat sheet of the shortcuts on `SUPER + /`, over the whole screen in columns; groups come from headings in `binds.lua`, which the shortcut list in the settings shows too (B1)

Licenses and the welcome screen (2026-11-23/24):

- [x] Decided: no ready ISO is published, only the code, the packages (through COPR, once it exists) and `make iso`, which builds an ISO for one's own use. Whoever builds it downloads the packages from their makers, so the vendors' applications, Apple's camera firmware, the GPL sources and the patented codecs are not HyprDora's to distribute
- [x] The welcome screen at a user's first session, and later under Applications in the settings: the applications beyond the base in groups, "Select all" and "Select none", installed from their makers' repositories with signatures checked (`configs/extras/catalog.json`, `install-extras` through pkexec). A second step chooses the default applications (browser, mail, editor, images, video, music, PDF) among those installed and those ticked; nothing chosen, nothing set. The base has no browser any more: Firefox, Chrome, Chromium and Zen are on the list. The `hyprdora-extras` package is gone; its Neovim config moved into `hyprdora`. The ISO no longer carries VS Code, Discord, ONLYOFFICE, Docker or the codecs, and setup no longer turns on Docker or zsh for everyone
- [x] `THIRD-PARTY.md` (the font and its glyph sets, Fedora's files, lazy.nvim's lines, the AI-made wallpapers, the signing keys), in the package with the licenses, and a sentence by `make iso` that passing a built ISO on makes one responsible for its licenses

**Next, in this order** (agreed 2026-11-22; each analysis is decided on before anything is built):

1. Analyses of the three (done 2026-11-22, see above):
   - **Drives held by a program (item 6):** when removing a drive fails because Nautilus or another program still holds it, could the shell end that program? First the risks: a copy or a write still running (data loss), unsaved work, how to tell an idle file manager window from one that is busy, and what GNOME and Windows do. `services/Drives.qml` already names the holders through `fuser`.
   - **Notifications kept out of the history (item 8):** which ones have no use later, such as "safe to remove" for a drive, battery warnings, screenshots, the update screen. The shell has two ways already: `--transient` (not kept at all; the battery warnings use it) and the hint `x-hyprdora-session-only` (kept until the session ends; screenshots use it). Decide per notification, the shell's own and other applications' (by hint or by application).
   - **Logging in two modes (item 4):** development logs more; normal use logs only what matters, such as a crash, a failure, or the shell recovering by itself (a stream restarted by EventSources, a file made again). How the mode is chosen (`HYPRDORA_SHELL` is set in development) and what goes where (`qs log`, the journal).
2. Features held back during the review (done 2026-11-22, see above): B1, a cheat sheet of the key bindings on a key (descriptions are in `hypr/binds.lua`); C1, keyboard layouts in the settings, with a bar indicator when there is more than one; C2, "Mouse and touchpad" with pointer speed and tap to click; C3, choosing the wallpaper in the settings.
3. Before publishing, the list below, starting with a review of the licenses (the Fedora files in `packaging/release`, the font, the logo, everything the ISO carries) and of the docs against the code.

To check by hand when the chance comes: the display panel and bar icon with a real external screen; the editor taking every text type after a MIME database update.

Publishing (closed on 2026-11-24: the repository and the COPR project are public):

- [x] Updates for installed systems: the COPR project gbujanski/hyprdora, built by Packit for each GitHub release (`.packit.yaml`); versions from `base_version` in the spec, local builds as snapshots after the last release; an ISO install enables the repository. The first release, 0.1.0, was built on 2026-11-24 and tried the same day on a clean minimal Fedora 44 in a VM, following the README: 710 packages installed without a conflict, the login screen, the session and the welcome screen came up, and its helper installed mpv, the codecs (bringing in RPM Fusion through its pinned key) and Docker (its repository with the pinned key, the service and the group)
- [x] CI: `make lint` on GitHub Actions for every push to main and every pull request, in a Fedora 44 container (2026-11-24)
- [x] Review for personal content (2026-11-24): no secrets, home paths, addresses or network names in the files or the history, and no metadata in the images. The author's name and address stay in the commits and the license; a personal example host name became `hyprdora`. hyprdora-extras became the welcome screen

Open after publishing:

- [ ] An install from the ISO on real hardware, with a full `make iso` after the release identity change and the welcome screen: the Broadcom and FaceTime drivers from the ISO not yet seen, and the welcome screen not yet clicked through
- [ ] README: screenshots and a short tour of the shell; how many pictures, and where, is still to be decided (shots from the COPR test VM exist)

For 0.2.0, released on 2026-11-24 (0.1.1 the same day, with the update screen, boot splash and ISO fixes):

- [x] Updates downloaded in the background, as GNOME Software does, so powering off with updates only installs them (2026-11-24): `hyprdora-update-download.service` after each successful `dnf5-makecache` (no new timer or package), on AC power, off metered networks, at low priority and with 5 GB free; all package updates, and Flatpaks pulled without deploying; installed and month-old packages removed from the cache; "Update and power off" stops a running background download first; the update panel says "Ready to install". Checked in the COPR VM: an interrupted download keeps the finished packages, `--offline` takes them from the cache (0 B to download), `dnf5 offline clean` keeps them, and an update at restart installs packages and the Flatpak without downloading. A hook after the offline transaction is not reliable, as dnf5 restarts the system itself, so cleaning happens on the next download run. Found on the way: the shell missed Flatpak updates where Fedora's OCI remote exists (a user cannot read it, and the error hid the other remotes), and scheduled tasks (updates, weather, calendars) never ran over a cable, as only Wi-Fi counted as online
- [x] An Updates section in the settings (2026-11-24): how often to look (every 3 hours, Fedora's own timer, once a day or once a week, through a drop-in for `dnf5-makecache.timer`); a pause until restart, for 1, 4 or 12 hours, 1, 3 or 7 days, or for good, after a warning, during which nothing refreshes, downloads or reminds, not even of security updates, as the user looks after them; Check now, which works while paused, needs no password and opens the update list when it finds something. Changes ask for the administrator password, as they hold for the whole computer. Checked in the COPR VM: the timer for each choice, the pause stopping the refresh, its end, resuming without a second password, and Check now with and without updates

For 0.3.0, released on 2026-11-30:

- [x] GNOME applications take the shell's green accent (2026-11-25): Nautilus's password window for an encrypted drive, among others, was blue. HyprDora's portal backend gives libadwaita the accent, which xdg-desktop-portal-gtk does not, and the first-login step writes the shell's exact green to `~/.config/gtk-4.0/gtk.css`
- [x] Headset profiles (2026-11-25): not a limitation after all. Tried with EDIFIER X5 Pro earbuds: the shell lists their microphone, and WirePlumber switches to HFP while something records and back to A2DP a few seconds after; the entry left the known issues
- [x] Do Not Disturb survives a shell restart and a new login (2026-11-25), kept in `~/.local/state/hyprdora/dnd.json`; a schedule still turns it on when its hours start and off when they end. Tried in a nested Hyprland, which now has a state folder of its own (`tools/nested-test.sh`, `STATE=` to start from an earlier test's)
- [x] Small debts (2026-11-25): the idle, default applications and VPN automation rows use `ChoiceRow`, which gained a compact form and a row with nothing to choose; the download screen before an offline update no longer counts Flatpaks the background download has pulled; the review's B1, C1, C2 and C3 ticked, as built on 2026-11-22
- [x] CI builds the packages too (2026-11-25): `make rpm` next to `make lint` in `.github/workflows/ci.yml`, so a package that would not build in COPR fails before a release
- [x] Keyboard light off and on from its icon in the action center, as the speaker's icon mutes (2026-11-25)
- [x] Tiles for Do Not Disturb and the dark theme in the action center (2026-11-25), so there are six; the review had left both out, but Do Not Disturb now lasts across restarts
- [x] HyprDora's own updates (2026-11-25): a group of their own at the top of the update list, with what is new from the packages' changelog (`dnf5 changelog --upgrades`, from HyprDora's repository alone); shown on the bar at once rather than after a week, and each new version announced once in a notification with a button to the list; nothing while updates are paused
- [x] `make install` also updates HyprDora's other packages where they are installed (2026-11-25)
- [x] The welcome screen takes the whole screen (2026-11-25), with the groups in up to three columns; the default applications are one row per kind with a list to open, rather than every candidate under each kind; after installing, Back comes first and Close is the main button; a click beside it no longer closes it, as there is nothing beside it
- [x] Unfolded lists stand out (2026-11-25): `Expandable` opens what a row unfolds in a box of its own under it, as GNOME's quick settings do, a little lighter than the panel (`Theme.surfaceLow`), with room inside and an optional title; the row itself does not move or narrow, and it is clear where the unfolded rows end. Used by `Dropdown` (the welcome screen's default applications, accounts, the calendar's event form, displays) and by the sound sections in the action center and the sound panel
- [x] Wired connection settings (2026-11-25): the cable's icon on the bar while a cable is in, dimmed while not connected, opens its page: the state, address, gateway, DNS and link speed, a click to connect, the cross to disconnect, metered, and the IP settings. `Wired` reads it all from nmcli, as Quickshell.Networking knows only Wi-Fi, and replaces the bare check in `Network`. The IP settings (`IpSettings` over `IpConfig`): IPv4 automatic or by hand (address with prefix, gateway), DNS automatic or own servers, IPv6 automatic or off; saving is offered only for a change with valid fields, and applies at once by bringing the connection up again. A saved Wi-Fi network's gear unfolds the same settings under it. Tried in the COPR VM: metered, own DNS and IPv6 off saved and in use (`resolvectl`), an invalid address keeping Save off, Cancel, disconnecting and connecting again from the page
- [x] More in the Updates settings (2026-11-25): when ordinary updates show on the bar (at once, after a day, after a week, the shell's own setting), the background download on or off (`update-settings download`, checked by `updates-allowed download`), and when the system last looked for updates under Check now, from the package cache timer or a check by hand; a choice row's list can carry a note above the choices (`ChoiceRow.note`), here saying what "Ordinary updates" means
- [x] Review of the other places that unfold rows (2026-11-25): a calendar event's details (repetition, reminder, description, attendees) open in an `Expandable` box under it; Wi-Fi rows already use it for their IP settings; Bluetooth and VPN rows unfold nothing; the update list's "show all" brings in more rows rather than unfolding one, so it stays as it is
- [x] Sleep after inactivity woke the MacBook after 8 to 10 seconds, so the locked screen seemed to turn on by itself and the laptop never stayed asleep (2026-11-27): the lid (`LID0`) reported an event seconds after sleeping with the lid open. Found by its wakeup time matching the last wake to the second; with its wakeup off, a sleep lasted until woken by hand. `hyprdora-lid-wake` in `/usr/lib/systemd/system-sleep` turns it off for a sleep with the lid open and back on after; with the lid closed, opening it still wakes the computer. Replaces the known issue that blamed touch
- [x] Animations under Appearance (2026-11-27): a switch turns them all off, which greys out the others; otherwise each kind on its own: panels and the bar (the shell's `Theme.anim*`, 0 when off; a spinner keeps turning), windows and workspaces (Hyprland, through `animations.lua` the shell writes in the user's Hyprland folder, loaded by `init.lua`), and applications and web pages (GTK's `enable-animations`, which browsers pass to web pages as reduced motion). One can keep the browser's animations with the rest off
- [x] Idle on battery and on mains power (2026-11-27): a switch "Same on battery and mains power"; off, as it starts, each has its own dim, lock and suspend, mains power suspending never unless set, as before; on, one set under "On battery and mains power". A computer without a battery shows one set with no title. Suspend now has a time on mains power too
- [x] The keyboard light when idle (2026-11-27), after a look at macOS (off after 5 s to 5 min, or never), ChromeOS (30 s), GNOME and KDE (with the screen) and Windows (each maker's own): "With the screen", as it starts, turns it off while the screen is dimmed; off, it goes out on its own time (5 s to 5 min, or never). It comes back at its level on any activity
- [x] A safe clipboard, checked (2026-11-29): nothing to change. A copy a password manager marks as sensitive (`x-kde-passwordManagerHint`, which wl-paste passes on as `CLIPBOARD_STATE=sensitive`) is already left out of the history by cliphist 0.7, tried with `wl-copy --sensitive`; the history lives in `XDG_RUNTIME_DIR`, so it ends with the session. Clearing the clipboard after a while is the password manager's own job, as KeePassXC does; one that does not mark its copies, such as Bitwarden today, is not worked around in HyprDora
- [x] Notes (2026-11-29): a panel under its button next to the clock and on SUPER + N, with a search, the notes the last changed first, and a note opened in the same panel. Kept on this computer in an SQLite database through Qt's `QtQuick.LocalStorage` (in `~/.local/share/quickshell/QML/OfflineStorage/Databases`, where Qt keeps it; no new package). An ordinary note's title is its first line; it shows its Markdown, links in the accent, and is edited as plain text, saved a moment after typing stops and when the panel closes. A secret note has its own title, and its text only in the keyring; see security.md. Either turns into the other. Syncing is left out. Tried in a nested Hyprland with a database of its own (`tools/nested-test.sh` now keeps data apart too, `DATA=` to start from one): the list, a Markdown note, a secret note hidden
- [x] The calendar as a place to organize one's work (2026-11-29): its right column has tabs, Day, Tasks and Notes, rather than a third column, which would have made the panel nearly as wide as the MacBook's screen. The clock opens it on the day, SUPER + N on the notes (`panel calendar TAB`, again on the same tab closes it); the notes' own panel and bar button are gone. Tasks come from Nextcloud through the calendar's helper (`tasks`, `add-task`, `complete`, `add-list`): the task lists Nextcloud Tasks keeps (calendars that hold VTODO), their tasks not yet done, those due first and overdue in amber, a field to add one to the list chosen under it, and a circle to tick one off. An account with no task list is offered to make one, as the author's had none; without an account the tab points to the settings. A development copy of the shell runs the repository's calendar helper. Tried in a nested Hyprland: the three tabs, SUPER + N twice, the author's account with no task list
- [x] Tasks as Nextcloud Tasks keeps them (2026-11-29), after the author tried the first version with tasks made there: a subtask sits under its task (RELATED-TO of the parent kind), indented with its details; ticking a task off ticks off its subtasks too; under the title its start and due day, with a time when they have one; a click unfolds its notes, its list and Edit. The quick field adds a bare task; + opens the form, which also changes a task: title, start and due day, a time for both or neither (iCalendar wants the two of one kind), notes, the list, and the task it belongs under. Tasks also show in the calendar: a dot on the day they are due, and under the day's events, today with the overdue ones; a start and due span shows on its due day only, as in Nextcloud's calendar. The helper gained `edit-task` and completes several tasks in one call. Tried in a nested Hyprland with the author's tasks: the tree, the notes, the dates, the day view and the form
- [x] Date and time fields (2026-11-29): a day or a time is typed or picked, rather than set with arrows on each part. Typing goes through a mask, as QML has no date or time field of its own: only digits go in, the dots or the colon stay, and a day or a time that does not exist (31.02, 25:00) marks the field red and is not taken. Two small arrows stacked at the field's right edge, as in a number input, move it a day or a minute, and held, repeat faster the longer they are held, up to about 25 steps a second (`StepButton`, `StepperInput`); the up and down keys do the same. A click on the field opens a window of its own under it (`Picker`), closed by Escape, by typing, which means the value is typed by hand, or by a click anywhere else: outside the panel through Hyprland's focus grab, which keeps the panel so typing still reaches the field, and in the panel through a catcher laid over it while the picker is open; another field's picker closes the first. For a date, a month whose day is taken on a click (`MonthGrid`, now a shared component, without the calendar's marks); for a time, the hours and the minutes as two wheels with a colon between, as on a digital clock: five values each, the chosen one in a frame in the middle, turned by the scroll wheel, the arrows above and below (held, faster) or a click on a nearer value, and taken with Choose; a click outside leaves the time as it was (a clock face, as on Android, has no ready Qt control, so it was not built). Used in the event form, the task form and the automations' schedules; `DateInput` and `TimeInput` are gone. The calendar marks a day with tasks due by a ring beside the dot for events. Tried in a nested Hyprland: the fields in the task form, both pickers under their fields, the second closing the first

Later, postponed on 2026-11-24:

- [x] The phone on the desktop (2026-11-29), through KDE Connect and its own window rather than a panel in the shell: the package requires `kde-connect` (with KDE Frameworks, about 200 MB), the session starts its tray icon, which opens the window, and its service starts from its XDG autostart entry, for pairing, sending files, ringing the phone and its settings. The phone's notifications come as the desktop's own, its music as an MPRIS player in the media panel (the panel leaves out players with no track that are not playing, such as the idle session of Nothing OS's widgets that KDE Connect passes on), the clipboard is shared by the service. KDE applications follow the theme: the shell writes its palette, dark or light, into the color groups of `kdeglobals` with `kwriteconfig6`, leaving the rest of the file; a window already open keeps its colors until it opens again. The firewall: firewalld's `kdeconnect` service (1714-1764 TCP and UDP) opened in the default zone, as openSUSE does and as Fedora Workstation's zone already allows, once at the first install or update that brings it (a marker in `/var/lib/hyprdora`), so a user who closes it keeps it closed; closed again when HyprDora is removed. Tried in a nested Hyprland: the window, unpacked from the packages, dark and light with the written colors. Left to the author on real hardware: pairing, notifications (actions, replies), music, files and the clipboard
- [ ] KDE Connect's ports only on trusted networks: today they are open in the default zone, on every network, so a stranger on public Wi-Fi sees the computer's name and may ask to pair (pairing still needs consent on both sides). To think over: marking a network as trusted in the shell, NetworkManager giving it the `home` zone, and the `kdeconnect` service opened there alone
- [ ] KDE Connect's remote input, presentation remote and sent keys do not work (known limitation, 2026-11-29): outside Plasma KDE Connect moves the pointer and types through the portal's RemoteDesktop interface, which `xdg-desktop-portal-hyprland` (1.5.0) does not provide: it has screenshots, screen casting, global shortcuts and InputCapture only, and the GTK portal has none either. The daemon logs "Could not create the remote control session … org.freedesktop.portal.RemoteDesktop". A bridge to Hyprland's virtual pointer and keyboard protocols would be a workaround with its own package, so it waits for RemoteDesktop in Hyprland's portal: check each new version, then it works with no change here
- [x] XDG autostart (2026-11-29): Hyprland, as a compositor, ran nothing from `/etc/xdg/autostart` and `~/.config/autostart`, so "start at login" in applications did nothing. `hyprdora-session.target` now pulls in `xdg-desktop-autostart.target`, as Plasma's session does, and systemd's `systemd-xdg-autostart-generator` starts the entries; `kdeconnectd` left `hypr/autostart.lua` for its own entry, the tray icon stays there. Settings → Startup apps lists what starts in this session, read by the generator's rules (checked against it with test entries): Exec and the Application type, TryExec installed, neither Hidden nor X-systemd-skip, OnlyShowIn and NotShowIn against `XDG_CURRENT_DESKTOP`, a GNOME startup phase as NotShowIn=GNOME; `X-GNOME-Autostart-enabled` is not read, as the generator does not read it. A system entry has a switch: off writes the user's entry of the same name with `Hidden=true`, as the XDG Autostart specification says, and on removes it when it differs only by that. The user's own entries, added there or by an application, have a bin that deletes the file, so the application sees its own option off. Add application copies an installed application's desktop entry (mode 644, as exported Flatpak entries are executable). The folders are watched through `EventSources` while the page is open. Changes apply from the next login. Tried in a nested Hyprland: the list, switching KDE Connect off and on, removing, adding GNOME Calculator and a Flatpak, and the generator's units from the result
- [x] Flatpak applications starting at login and running in the background (2026-11-29, xdg-desktop-portal 1.22): a Flatpak asks through the portal's Background interface, which xdg-desktop-portal offers only when a backend implements `org.freedesktop.impl.portal.Background` (GNOME's, KDE's and COSMIC's do; Hyprland's and GTK's do not), so today "start at login" in a Flatpak does nothing. The frontend does most of it: it keeps a yes/no/ask permission per app in the permission store, writes the autostart entry itself (`~/.config/autostart/<app>.desktop` with X-XDP-Autostart, which Startup apps already lists), and asks through the Access backend (GTK's here) only for "ask"; an app with no permission yet is allowed, as in GNOME. It also watches running Flatpak instances and, for one with no window twice in a row, notifies the user (no permission yet, or ask) or kills it (no). The backend must give: GetAppState, each app's state from the compositor (0 no window, 1 a window, 2 focused), RunningApplicationsChanged when windows open, close or change focus, and NotifyBackground, a notification that an app runs in the background with Allow, Forbid and Allow this time (EnableAutostart is deprecated and no longer called). In HyprDora's portal backend: Hyprland's clients mapped to Flatpak apps by their cgroup (`app-flatpak-<app>-<n>.scope`, checked with Zen), the window events from Hyprland's event socket, and the backend running for the session rather than leaving when idle, as the frontend calls it every few seconds while apps change. Wrong states would notify about, or with Forbid kill, an app with an open window, so the mapping needs care.

  Done in HyprDora's portal backend (`configs/portal/hyprdora-portal.py`), chosen for Background in `hyprland-portals.conf`: GetAppState from Hyprland's request socket, each window's application from its process's cgroup, else its initial class; RunningApplicationsChanged from Hyprland's event socket (a window opened, closed or focused), after 300 ms for a burst to settle; NotifyBackground as a notification with Allow and Forbid, a dismissed one letting the app be this time, and the portal's Close closing it; EnableAutostart answers false, as it is no longer called. The backend stays for the session rather than leaving after a minute idle. Tried in a nested Hyprland on a private bus with a stand-in notification server: the states with a window opening and closing, both signals, Forbid, the portal's Close, a dismissed notification, the Polish texts; and the real session's states read, Zen as app.zen_browser.zen. Left to the author: a Flatpak asking to start at login after the next login, when xdg-desktop-portal reads the new choice
- [x] The background permission of each Flatpak in the settings (2026-11-30), as GNOME's app settings have it: under Startup apps, In the background lists the installed Flatpak applications with a switch, on for allowed ("yes"), off for forbidden ("no"), and "asks" under one not decided yet. Read with `flatpak permissions background` and set with `flatpak permission-set`, as Flatpak's tools do; the permission store's signals are watched through `EventSources` while the page is open, so a choice in the notification shows at once. Tried in a nested Hyprland on its own bus and store: a permission set from outside showing, forbidding and allowing from the shell, and the store's contents after
- [x] Applications on workspaces of their own, and ready to work after login (asked 2026-11-29, done 2026-11-30): Settings → Application workspaces lists applications with the workspace each opens on, 1 to 10, and Add application; with Startup apps, which shows an application's workspace and opens this page on a click, everything is in its place after logging in. Researched first: Hyprland's `exec_cmd` with rules follows only the started process, so it misses Flatpaks, Electron and single-instance applications, and autostart is started by systemd anyway; KDE ("apply initially"), GNOME (Auto Move Windows) and i3 place by window class. Decided: one mechanism for both, a named Hyprland window rule per application on its initial class (the desktop entry's StartupWMClass, else its id; a Flatpak's app id), static, so a window moved by hand stays; only an application's first window, as Cinnamon's option does: the shell turns an application's rule off while it has a window, so further windows and dialogs open where one works; in the session's first minute (from Hyprland's instance signature) windows open silently, later the view follows. The shell writes `workspaces.lua` in the user's Hyprland folder, as with `animations.lua`, which `init.lua` loads, and applies it at once with `hyprctl eval`, keeping the rule handles in a Lua table, again after a config reload. Tried in a nested Hyprland: the first window on its workspace with the view staying in the first minute, a second window where one works, the rule back after the last window closed, the view following after the first minute, a config reload, and the file after removing
- [x] Notes: text selectable in the read view (2026-11-29), without Edit, and the selection copied with Ctrl+C, as plain text. The read view is a read-only TextEdit showing the Markdown rather than a Label. Known limitation: links in it are Qt's blue rather than the accent, since a TextEdit has no link color and Markdown links take the application's palette (the item's and the window's palette do not reach them, tried); converting to HTML and swapping the color would be a workaround, left out as not worth it. A shown secret note's Ctrl+C and Ctrl+X now copy the selection as sensitive, as the copy button does, rather than through Qt's clipboard, which the clipboard history recorded. Tried in a nested Hyprland: a selection in the read view and in a secret note copied with Ctrl+C, the latter with x-kde-passwordManagerHint
- [ ] A widescreen monitor stretched (asked 2026-11-29): the author's LG UltraWide is 3440×1440 (21:9, from its EDID, which also offers 3440×1440 at 50 Hz, 266 MHz), but the MacBook lists modes up to 1920×1080 only, which the monitor stretches. The connection is a DisplayPort-to-HDMI adapter (the output shows as HDMI-A-1); a passive one limits the HDMI signal, often to 165 MHz, so the driver leaves out every 21:9 mode. Black bars instead of stretching cannot come from the computer while it sends 16:9: Hyprland has no per-output fit with bars, and the driver's scaling-mode property is for the built-in panel only; the monitor's own menu has it (LG: picture ratio "Original"). Ways: a mini DisplayPort to DisplayPort cable, which carries 3440×1440 at 60 Hz; or a 21:9 mode within the adapter's limit, such as 2560×1080 at 50 Hz (about 150 MHz), set as a custom mode. To decide: whether Displays offers adding a custom mode, with the confirm-or-revert it already has for a change
- [x] The boot splash while drivers build (2026-11-30): after a kernel update akmods builds the MacBook's `wl` and `facetimehd` for it at the next start, about a minute, as its hook skips offline updates (Red Hat bug 1518401). The login screen waited for it, but the splash had already quit, leaving a still screen. `plymouth-quit` now waits for `akmods.service`, so the splash stays and shows which driver builds, as Fedora Workstation's GDM keeps its splash; SDDM, as in Fedora KDE, did not
- [ ] Drivers built before the restart, as DKMS does on Ubuntu: after an update's packages are in, the update screen builds the akmods drivers for the new kernel, so the next start is not held up. To check first why Fedora's hook leaves offline updates out (bug 1518401: akmods installs its RPMs, which a running transaction cannot take), and that building after the transaction, still before the restart, avoids it
- [x] Snapshots without btrfs quota (2026-11-30): the laptop hung after its lid closed. The daily snapper cleanup deleted snapshots, which under quota made btrfs rescan its quota groups for minutes; the kernel could not freeze its tasks, the suspend failed three times ("Device or resource busy"), and systemd fell back to s2idle, from which this MacBook never returns. The installer no longer sets quota up; snapper keeps a number of snapshots, the 10 newest and 4 important, as Fedora's own setup does, rather than space limits. A system installed before has quota turned off once by the package, only where the configuration is still the installer's (`snapshots-without-quota`, a marker in /var/lib/hyprdora). Tried in a Fedora container with stand-in commands: the installer's configuration changed, a second run doing nothing, and a configuration of one's own left alone
- [x] Bluetooth audio quality on the MacBook (2026-11-29): stutter, hiss and poor sound in the earbuds, while the same sound was clean over HDMI and the earbuds clean with the phone. The cause was KDE Connect's Bluetooth backend, on by default in Fedora's build: it turned on Bluetooth discovery for about 40 seconds every minute or so, and the MacBook's old Broadcom BCM20702 (Apple's ROM firmware, no packet completion reports, SBC only with these earbuds) cannot stream while it scans. Switched off on the author's laptop in KDE Connect's Settings → Backends; HyprDora leaves KDE Connect's defaults as they are, since the trouble is this adapter's. SBC-XQ was worse on this link and is not used
- [ ] The laptop as the phone's hands-free set (Bluetooth HFP, as a car is): calls heard and spoken on the laptop, the caller shown, answer, reject, mute and hang up in the shell. PipeWire (1.6) has the hands-free role (`hfp_hf`) and a telephony service on D-Bus, off by default; contact names would need the phonebook profile (PBAP), and the laptop's own speakers and microphone an echo canceller. Uncertain on the MacBook: call audio goes over SCO, often troublesome with Broadcom chips on Linux, and shares the radio with the headphones that already stutter, so after that is solved. Notifications stay with KDE Connect, as Android has no Bluetooth profile for them (MAP carries text messages only)
- [ ] Finding files by name as a launcher mode (may need a package for an index: the author's decision)
- [ ] Text from the screen: select a part of the screen and get its text in the clipboard, next to screenshots (OCR with `tesseract`, a new package: the author's decision)
- [ ] Night light: warmer colors in the evening; postponed on 2026-11-30, as the tools are a trade-off and an HDR laptop may come. `hyprsunset` (0.4.0, in the Hyprland COPR) is Hyprland's own, through its color protocol and steered with hyprctl, which matters with HDR and color management, but its package requires build tools at run time (cmake, gcc-c++, development headers, systemd-rpm-macros), which a new install would pull in; to report to the COPR's maintainer, or to build it in HyprDora's own COPR. `wlsunset` (Fedora, 35 KB, no dependencies) works through the standard gamma protocol, which Hyprland also offers, with set evening and morning times, but goes through the gamma ramp and is restarted to change its settings
- [ ] Fedora 45 (released 2026-11-03), in the same COPR project as a second chroot: no second branch or package. The COPR project (`fedora-45-x86_64`, enabled by the author) and `.packit.yaml` build every release for both; `hyprdora-release` takes its version from `%{fedora}`, and the files it copies from Fedora (presets, dnf's defaults, the greeting, `SUPPORT_END`) move to one directory per release, chosen by the spec. Differences between releases go into `%if 0%{?fedora}` in the spec, or into checks of behaviour in scripts, never into copies of code. Also: CI for `fedora:44` and `fedora:45`, an upgrade from 44 to 45 in the COPR VM, and how to upgrade by hand in `installation.md`. Until then, a system upgraded to 45 gets no HyprDora updates, and one installed from the ISO cannot upgrade, as `hyprdora-release` 44 requires `fedora-repos(44)`. The other repositories (Hyprland, cursors, FaceTime, RPM Fusion, Docker) already build for 45. Fedora 44 is supported until 2027-05-19, Fedora 45 until about December 2027; HyprDora builds for the same releases, so at most two at a time
- [ ] Upgrading to a new Fedora release from the shell, as GNOME Software's banner does: download, then install at restart with the update screen; it keeps to the update pause. After Fedora 45 support

From a comparison with GNOME, KDE and Cinnamon (2026-11-30), what they have and HyprDora lacked, by priority:

- [x] Window keybindings (2026-11-30): SUPER + F fullscreen, SUPER + SHIFT + F maximized (the bar and gaps stay), SUPER + V floating on and off, SUPER + C centers a floating window, SUPER + SHIFT + P pins a floating window to every workspace; under Arranging windows, SUPER + SHIFT + arrows move a window (a tiled one swaps places, a floating one goes to that edge) and SUPER + CTRL + arrows resize it by 40 px, held to repeat. Before, only closing, pseudotiling and the split had keys. The cheat sheet and Shortcuts list them in both languages. Tried in a nested Hyprland: the keybindings registered, and each action on a window
- [x] More pointer settings (2026-11-30): under Mouse and touchpad, a left-handed mouse, the acceleration profile (adaptive or flat), the scrolling speed of the mouse and of the touchpad (slow, normal, faster, fast), the touchpad off while typing and a middle click's paste, written to `input.lua` with the rest and applied at once
- [x] The touchpad off while a mouse is plugged in, and the touchpad's key (2026-12-01): under Mouse and touchpad, the touchpad on or off, and off while a mouse is plugged in. Hyprland has no such option, so the shell finds the touchpads and mice from udev (ID_INPUT_TOUCHPAD, ID_INPUT_MOUSE), watches input devices come and go through `EventSources` (a new `inputDevices` stream, only while the option is on), and turns the touchpad off with a per-device rule (`hl.device` with `enabled`) in `input.lua`. The touchpad's key, as XKB names it (XF86TouchpadToggle, On, Off) and as laptops made for Windows send it (CTRL + SUPER + F24), turns it on or off and shows it in the indicator; these are standard, not one laptop's. Tried in a nested Hyprland: the MacBook's touchpad found, the rule written, the key's action off and on, the indicator; a mouse plugged in not tried, as there was none
- [x] More keyboard settings (2026-11-30): under Keyboard, Typing: how soon and how fast a held key repeats, a Compose key (right Super, right Ctrl, Menu or Caps Lock; right Alt left out, as it types Polish letters) and what Caps Lock does (Ctrl, Escape or nothing), as XKB options in `kb_options`. Tried in a nested Hyprland with all of them changed: the written `input.lua` and Hyprland's options after it, and both pages
- [x] Notifications per application (2026-11-30): Settings → Notifications has Do Not Disturb and the applications that sent notifications (in this session or the saved history) or were set, each with All, History only (no pop-up), Pop-ups only (gone once the pop-up closes) or Off; a critical notification shows whatever the setting, as during Do Not Disturb. Kept in the settings by desktop entry id, else the application's name. Tried in a nested Hyprland on a bus of its own (`OWN_BUS=1`, added to `tools/nested-test.sh` with `tools/test-bus.conf`, which starts no services, as a plain `dbus-run-session` started the portals, whose document portal unmounted the real session's `/run/user/UID/doc` on leaving and kept Flatpaks from starting): five notifications, one per mode and a critical one from an application set to Off, and where each showed
- [x] Date and time (2026-11-30): Settings → Date and time sets the time zone (a search of all zones), the time from the network, and while that is off, the date and time by hand, through systemd's timedated (timedatectl, an administrator's password as its polkit rules ask); the shell's clocks follow a new zone at once (`Date.timeZoneUpdated()`). The clock's format, 24- or 12-hour, and the first day of the week, Monday or Sunday, show the language's own until another is chosen, as GNOME and KDE show the region's; choosing the language's own again leaves the setting out, so it follows a change of language. A 12-hour clock reaches the whole shell through `I18n.time()` and `I18n.clock()` (bar, notifications, calendar, tasks, weather, battery, notes, updates), the time fields (02:30 PM typed through the mask, and a third AM/PM wheel, which stops at its ends) and GNOME applications (`clock-format`); the month grid starts on the chosen day, with weekends by day and the row's Monday's ISO week. Tried in a nested Hyprland with a 12-hour clock and Sunday: the bar, the weather, the calendar, a time field and its wheels, the settings page with the zone search and the manual time
- [ ] An automatic time zone by location, as GNOME has: the location from Geoclue (asking for consent), then the zone of the nearest place in the system's zone table (zone1970.tab has a place for each zone), which may err near zone borders; to look at how GNOME does it first
- [x] The laptop's screen off while its lid is closed with an external monitor (2026-11-30): Hyprland kept the built-in screen on, so windows could open on a screen no one sees. The Displays service knows the lid, from logind's LidClosed at start and from Hyprland's lid switch after (`switch:on/off:Lid Switch` in `hypr/input.lua`, also while locked, calling `displays lid`); while it is closed and another screen is on, the laptop's screen is off in the running session, not in monitors.lua, and it comes back, as saved or as Hyprland chooses, when the lid opens or the other screen goes, only if the shell turned it off, so one turned off in the settings stays off. Hyprland's FALLBACK output does not count as a screen. Tried in a nested Hyprland, the nested output standing in for the laptop's and a headless output for the external one: closing, opening, closing again, unplugging the external one with the lid closed, and closing with the laptop's screen alone
- [x] Volume above 100% and the balance (2026-11-30): Settings → Sound has the current output's balance between left and right, and volume above 100%, to 150% as GNOME's over-amplification, for an output and an application playing (a microphone stays at 100%); turned off, what is above comes down to 100%. A volume is now the loudest channel's, and a change of volume scales every channel alike, so it keeps the balance (setting PipeWire's volume would even the channels out). The sliders, the bar and the indicator span the limit. The balance and scaling worked out in Qt's JavaScript on a stand-in device (left 30%, 120% keeping it, the 150% limit, the microphone's 100%); the page tried in a nested Hyprland, without changing the real output, which the nested shell shares
- [x] Closing the laptop's lid (2026-11-30): under Idle and lock, on a laptop, what closing the lid does on battery, with mains power and with a monitor connected: suspend, lock or nothing, as logind's HandleLidSwitch, HandleLidSwitchExternalPower and HandleLidSwitchDocked (read over D-Bus). `lid-settings`, through pkexec and its own polkit action, writes a logind drop-in, or removes it for logind's defaults, and logind reads it again on SIGHUP, so it applies at once; mains power the same as battery stays unset. The helper tried in a Fedora container (each case, the defaults removing the file, wrong values refused); the section in a nested Hyprland, reading the real values
- [x] A magnifier around the pointer (2026-11-30): Hyprland's own zoom (`cursor:zoom_factor`), under Settings → Accessibility, on or off and 1.5× to 6×, and on keybindings as in GNOME: SUPER + ALT + 8 on and off, SUPER + ALT + = and − more or less (less from the smallest turns it off). Kept in the settings and written to `accessibility.lua` in the user's Hyprland folder for the next session, which `init.lua` loads; a change applies at once with the zoom alone, so the keyboard's settings are not set again. Tried in a nested Hyprland: the zoom after each step and the file after it
- [x] Larger text and a larger pointer (2026-11-30): under Settings → Accessibility, the text size, normal, large (125%) or larger (150%), and the pointer's size, 24 to 64. The shell grows as a whole through Qt's own scale (`QT_SCALE_FACTOR`, set by shell-start from the settings at the shell's start, so a change restarts it), text, icons and spacing alike, rather than its fonts alone, which its fixed heights would cut; GTK applications get the text scaling (`text-scaling-factor`). The pointer's size goes to Hyprland at once (`hyprctl setcursor`), to GTK (`cursor-size`), and as XCURSOR_SIZE and HYPRCURSOR_SIZE in `accessibility.lua` to applications started after. Tried in a nested Hyprland at 125% and 150%: the action center, the calendar and the settings, nothing cut (the test window, 718 px wide, crowds the bar at 150%); the pointer's size written. Qt applications outside the shell keep their size
- [ ] The shell's sizes from one scale, changed live: fonts and the 130 or so fixed sizes (rows, panels, icons, spacing) derived from a scale in the theme, so a new text size applies without restarting the shell, as GTK does in GNOME, rather than through Qt's scale read at start. Worth it with what it would allow: a quick toggle of a larger shell from a keybinding or the action center, as GNOME's accessibility menu has; a compact or comfortable density; larger targets for a touchscreen; and the look tuned in one place. Every new size would go through the scale from then on
- [x] Recently used files in the launcher (2026-12-01): a typed name finds up to five recently used files under the applications, as GNOME's search does, each with its type's icon and its folder, opened in its default application (xdg-open). They come from `recently-used.xbel`, which GTK applications and file choosers keep, read again each time the launcher opens; of its hundred newest, those that no longer exist are left out. Tried in a nested Hyprland with a copy of the author's list: a typed query, the files with their icons and folders
- [ ] The user: the password, the full name, the picture shown at login, and automatic login, as GNOME's and KDE's Users settings have them (AccountsService, and the password through PAM, never in arguments)
- [x] Own keyboard shortcuts in the settings (2026-12-01): a click on a default's keys records new ones, as in GNOME and KDE (Escape or a click elsewhere cancels, Backspace turns it off, and SUPER is added to keys pressed without it, so ' alone gives SUPER + ' and ALT + ' gives SUPER + ALT + '), with a button that puts back the default; a combination another shortcut has is refused with its name. Shortcuts of one's own, listed first as the ones most often changed, start an application, picked from the installed ones, or a command with a name. Kept in the settings and written to `shortcuts.lua` rather than the user's `binds.lua`, which is edited by hand and comes after it; a default moves there by its keys in `hypr/binds.lua` (`from`), which Hyprland gives back after its description, so the settings know a moved one. While keys are recorded Hyprland is in an empty submap, so they reach the settings rather than start what they are bound to, and Escape leaves it should the shell not. Numbered series (workspaces), mouse bindings and what `binds.lua` sets stay as they are there. Tried in a nested Hyprland: moving, a chain of moves (Files to Terminal's keys, Terminal elsewhere), turning off, putting back, a taken combination, an application on F7 alone, removing one's own, and the cheat sheet without what is off
- [x] A search in the settings (2026-12-01): a field above the categories, taking typing as soon as the menu opens, finds a setting by its words, the categories themselves first, each result with its category under it; a click or Enter opens the category beside that result. The words are the translations of each category's own keys (`searchKeys` in `SettingsMenu`), so a new setting is found with nothing more kept by hand; notes, states, errors and texts with values are left out, and a query matches without diacritics, as the launcher's does. Tried in a nested Hyprland: "glad" finding the touchpad's settings, "stref" the time zone under Date and time, the categories back once the query is cleared, a click on the last of "aktual"'s results opening Updates beside it
- [x] An emoji picker (2026-12-01), on SUPER + period as in KDE: a search over a grid of emoji in Unicode's groups, the recently used first; names and keywords in the shell's language and in English. The chosen emoji goes to the clipboard, as in KDE's picker, which the indicator shows; it is not typed into the window, as that would take another package. The data is written when the package builds (`tools/emoji-data.py`, from `unicode-emoji` and CLDR's `cldr-emoji-annotation`, both only build requirements), about 350 KB for English and Polish. Noto Color Emoji is now required, as a new install had no colour emoji font for the picker or any application. Tried in a nested Hyprland: "kot" finding cats, Enter copying 😼 to the clipboard and the recent list, the indicator, Tab through the groups
- [x] Skin tones in the emoji picker (2026-12-01), chosen once for the emoji that have them, as GNOME and Windows do: six hands beside the emoji's name, the default yellow and light to dark, the one under the pointer named there; kept in the settings (`emojiSkinTone`). An emoji of more people takes the variant with one tone throughout. The recent ones are kept without a tone, so they follow a new choice. The data carries each emoji's five variants (330 emoji, the file about 380 KB). Tried in a nested Hyprland: the people group in the medium tone, Enter copying 👋🏽 while the recent list keeps 👋
- [x] The shell restarts itself when NetworkManager comes back after a restart (2026-12-02): Quickshell's networking reads NetworkManager only when the shell starts, so after `systemctl restart NetworkManager` the Wi-Fi page showed no networks and the bar no connection while Wi-Fi was connected. The `nmcli monitor` stream says when NetworkManager stops and runs again; a development shell only logs it. Found when the Broadcom `wl` driver stuck after a run of disconnections from the router ("Association request to the driver failed" for every network) and was reloaded by hand, with the network services; a one-off of the driver, not HyprDora's
- [ ] What else the shell reads once and could be left showing a stale state after a system service restarts, as Quickshell's networking was with NetworkManager: check each service the shell talks to (UPower, BlueZ, PipeWire and WirePlumber, UDisks, the notification and tray buses, logind, power-profiles-daemon, CUPS), whether Quickshell or our code follows it coming back, and where not, watch it and recover the same way
- [ ] Flatpak applications' permissions in the settings: camera, microphone, location and files, as GNOME's app settings have them, next to the background permission done above
- [ ] Wi-Fi hotspot: sharing the laptop's connection with a password, through NetworkManager, with a QR code to join (needs `qrencode`, a new package: the author's decision)
- [ ] Sharing a saved Wi-Fi network's password as a QR code, for a phone to join (with the hotspot's `qrencode`)
- [ ] An external monitor's brightness from the shell over DDC/CI, as KDE 6 does (`ddcutil`, a new package: the author's decision)
- [ ] Accessibility beyond the magnifier: high contrast, a screen reader (Orca), sticky keys and an on-screen keyboard (new packages: the author's decision)
- [ ] System sounds: the volume and choice of alert sounds, and sounds for events (a sound theme and a player, new packages: the author's decision)
- [ ] A proxy server for the system: manual or from a configuration address

Left out at the same comparison: a window switcher on Alt+Tab, a task list on the bar, a hot corner, input methods for Chinese, Japanese and Korean, a wallpaper of its own for each monitor and a slideshow, and a color picker.

Later: battery charge limit to about 80% (this MacBook does not allow it; the Legion has a conservation mode, so it returns with the Legion). For F3, the Hyprspace overview plugin worked in a nested Hyprland 0.57.1, but a plugin must be rebuilt for every Hyprland release, which would tie Hyprland updates to it, so the overview was built in the shell.

## 12. Resolved decisions

| Topic | Decision |
|---|---|
| GitHub name | old repository renamed to `HyprDora-legacy` |
| Capture | single tool, area selection by default, options in a toolbar |
| Interface language | English by default in code; `auto` setting; `pl.json` ships |
| License | MIT; logo and SDDM theme are the author's own work, the wallpapers AI-made with no copyright claimed; the font and other material from others in `THIRD-PARTY.md` |
| Automated tests | none; linters and a manual checklist |
| Scripts | logic in QML; Python only where QML cannot reach (D-Bus objects, the Nautilus extension); shell only outside the running desktop |
