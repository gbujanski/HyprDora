# Configuration

For those who use HyprDora and want more than its settings window offers: the files behind it, how to change them by hand, and which one wins. Everyday settings need none of this; the settings button in the action center writes the same files.

| File | What it holds | Who writes it |
|---|---|---|
| `~/.config/hyprdora/settings.json` | the shell's settings | the settings, or you |
| `~/.config/hypr/settings.lua` | Hyprland's options | you |
| `~/.config/hypr/binds.lua` | keyboard shortcuts | you |
| `~/.config/hypr/shortcuts.lua` | shortcuts changed in the settings | the settings |
| `~/.config/hypr/input.lua` | keyboard layouts, pointer, touchpad | the settings |
| `~/.config/hypr/monitors.lua` | the monitors' layout | the settings, or you |

Saving a file applies it. An error in one of Hyprland's appears as a notification, and the defaults still load.

## The shell's settings

`settings.json` overrides the defaults in `shell/config/Settings.qml`, which lists every key. Every key is optional. The `"//"` key on top is a note for whoever opens the file and is not a setting.

A few of them:

```json
{
  "language": "auto",
  "weather": { "place": "Warsaw", "latitude": 52.23, "longitude": 21.01 },
  "idle": { "dim": 240, "lock": 300, "suspend": 900 },
  "capture": { "systemAudio": false, "microphone": false },
  "terminalCommand": ["alacritty", "--class", "systui", "-e"],
  "brightnessMinimum": 0.016,
  "calendarScrollDelay": 100
}
```

Weather stays hidden until `weather` has coordinates. `idle` times are in seconds, and 0 turns a step off; suspend applies only on battery.

## Keyboard shortcuts

The settings change a default shortcut's keys or turn it off, and add shortcuts that start an application or a command. `SUPER + /` shows them all.

For more, create `~/.config/hypr/binds.lua` and list only what differs. It comes after `shortcuts.lua` and wins, and what it sets the settings show but do not change.

```lua
return {
    { "SUPER + T", act.exec("kitty"), "Terminal" }, -- replaces the default, in its group
    { "SUPER + C", false },                         -- disables it
    { "SUPER + Return", from = "SUPER + T" },       -- moves a default to other keys
    { group = "Mine" },
    { "SUPER + B", act.exec("zen"), "Browser" },    -- adds a new one, under Mine
    { "SUPER + G", act.app("org.gnome.Calculator"), "Calculator" }, -- an application by its desktop entry
}
```

A new shortcut without a group heading is listed under Other.

## Hyprland's options

`~/.config/hypr/settings.lua` runs after the defaults, so anything set there wins:

```lua
hl.config({ input = { repeat_rate = 40 } })
```

Keyboard layouts, pointer speed and the touchpad are chosen in the settings, which write them to `input.lua`; the same option in `settings.lua` would win over the settings, so it is better left out there. Without layouts chosen, the system's layouts from the installer apply.

`monitors.lua` may be edited, but the display settings write it anew when they save a layout.

## Back to the defaults

Delete the file. The shell makes `settings.json`, `monitors.lua` and `input.lua` again, with no settings and no rules, because watching them for changes needs a file.
