---
paths:
  - "hypr/**"
---

# The Hyprland config (Lua)

- Hyprland's Lua API is typed in `/usr/share/hypr/stubs/hl.meta.lua`: read it there rather than recalling it. In Lua mode `hyprctl keyword` and the old `dispatch` syntax do not work; `hyprctl eval '<lua>'` and `hyprctl dispatch 'hl.dsp.…'` do.
- Hyprland's behaviour that is easy to get wrong, such as rules that merge and what a reload drops: `tools/doc.py quirks hyprland`, and `quirks monitors` for displays.
- `init.lua` is the entry point; the user's files in `~/.config/hypr` load through `user.load` (`hypr/lib/user.lua`), which goes through `require`, because Hyprland reloads the config when a required file changes, and an error there is reported without stopping the defaults.
- Keybindings are in `hypr/binds.lua` under group headings, named actions in `hypr/lib/actions.lua`. In a nested session (`paths.dev`) every `SUPER` becomes `ALT`, or `CTRL` where `ALT` is already there.
- Check a change with `Hyprland --verify-config --config hypr/init.lua`. StyLua formats a file after each edit (a hook) and `make lint` checks it.
