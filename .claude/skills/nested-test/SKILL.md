---
name: nested-test
description: Test a change to HyprDora's shell or Hyprland config in a nested Hyprland, out of the author's sight, with tools/nested-test.sh. Use before handing over any change to shell/ or hypr/, and to find out how the shell behaves.
---

# Testing in a nested Hyprland

`tools/nested-test.sh NAME BODY [SHELL_DIR]` starts a nested Hyprland with the repository's shell and config, sources BODY once the shell answers, and closes it. Its header lists every variable. Results go to `build/test/NAME` (`config/`, `state/`, `data/`, `shots/`, `hyprland.out`); errors from the shell's log are printed at the end.

## Writing the body

Keep the body in the scratchpad, not in `/tmp` or the repository. Inside it:

- `q ARGS`: the nested shell's IPC, as in `q panel open sound`, `q panel settings displays`, `q panel launcher clipboard`, `q panel current`.
- `W ARGS`: `wtype`, as in `W -k Escape`, `W "text"`.
- `$T` the result folder, `$R` the repository, `$SH` the shell folder, `$TPID` the nested Hyprland.
- `hyprctl` talks to the nested Hyprland: `hyprctl -j clients`, `hyprctl binds -j`.

Check state as text first: most services answer `q <target> describe` (`q network describe`, `q audio describe`), and `q eventsources describe` lists the running sources. Take a screenshot (`grim "$T/shots/name.png"`) only where the look changes, and one rather than several. A service the test needs but lacks a `describe` gets one in its `IpcHandler`.

## Variables

- `SETTINGS=~/.config/hyprdora/settings.json`: start with real settings, such as a weather location.
- `EMPTY_CONFIG=1`: no config folders, as on a new account.
- `STATE=build/test/OTHER/state`, `DATA=build/test/OTHER/data`: start with an earlier run's, to try what a restart keeps.
- `OWN_BUS=1`: a session bus of its own, so the nested shell is the notification server and `notify-send` reaches it. Never wrap a test in a plain `dbus-run-session` instead: it starts the session's portals on that bus, and the document portal unmounts the real `/run/user/UID/doc` when it ends, after which no Flatpak starts. Should that happen: `systemctl --user restart xdg-document-portal.service`.
- `KEYRING=1`: a bus and an empty, unlocked keyring of its own, for anything that reads or writes the keyring, never the session's; `keyring lock`, `keyring stop` and `keyring start` in the body. No prompt can show there, so an unlock the shell asks for fails, as a cancelled one does; after `keyring prompter` the real one shows, `keyring answer test` unlocks it and `keyring cancel` closes it. Use it when a change touches what is on the screen while the keyring asks: a panel can cover the prompt or take its keys, which `hyprctl -j activewindow` shows. `keyring refuse draft|note|lookup` fails the next such call alone, after a second.
- `HOOKS=notes`: the shell from a copy with IPC for the test alone, from `tools/test-hooks/notes`: `q notes make TEXT true`, `q notes list`, `q notes held`, and with the notes open (`q panel calendar notes`) `q notesview open ID`, `unveil`, `type TEXT`, `hide`, `save`, `state`. With `KEYRING=1` for secret notes. Another part of the shell gets a folder of its own there. Never name a function `show`: `qs ipc` takes it for its own command.
- `HOOKS=restart`, or `HOOKS="notes restart"` for both: `q restarttest ask` asks for the shell's own restart, `q restarttest pending` says whether it waits, and `restarted` in the body says whether it came, then forgets it. The real service is never restarted: `tools/test-bin/systemctl` only notes it.
- `OPENMETEO=1`: a server of the test's own for Open-Meteo and a time zone of its own, for the automatic time zone and the weather; never try a zone change without it, as it would change the real one. `openmeteo answer 503`, `openmeteo asked`, `zone changes` and `zone slow 3` in the body, and `q location located 35.1 139.7 100` for a place. It needs `SETTINGS` with `{"location": true, "automaticTimezone": true}`, or a `weather` place.
- `SCREENS=1`: monitors, a backlight and a light sensor of the test's own, for the brightness, dimming when idle and the automatic brightness, which otherwise act on the real screens or are only logged. `screen plug DP-7 80`, `screen unplug DP-7`, `screen deaf DP-7`, `screen level DP-7` and `light 100` in the body, with `SETTINGS` of `{"idle": {"dim": 3, "ac": {"dim": 3}}}`; compare with what `q brightness describe` and `q idle describe` say. The light needs `screen plug eDP-1`, and 2 s before the level moves.
- `LAYOUT=1`: for the display layout and its modes: the nested window, `WAYLAND-1`, is not counted as a monitor, and a reload does not put `HYPRDORA-TEST` back. `hyprctl output create headless eDP-1` adds a laptop's screen, `q displays lid true` closes its lid; read the result from `q displays describe`.
- `TIMEOUT=300`: the nested Hyprland is ended after 120 s otherwise, and the shell with it, which looks like the shell dying; the test says so at its end.

## Pitfalls

- A test starts as a new account, so the welcome screen opens by itself and stays open. To measure memory or take a screenshot without it, give `STATE` a folder with `hyprdora/welcome-done` in it.
- NAME is wiped first: never give a test the name of another folder in `build/test` (`wtype`, an unpacked package).
- The window goes to workspace 10 silently and the nested Hyprland draws on a headless output, `HYPRDORA-TEST` 1440x900. Never show a test window on the author's screen; `make dev` is the author's visible session.
- Every `SUPER` bind is `ALT` there (`CTRL` where `ALT` is taken), so `W -M logo` does nothing: open panels through `q panel …` and check a bind with `hyprctl binds -j`.
- `wtype`'s first key comes as keycode 9, Escape: in a submap such as `record` it leaves the submap. Send bare keys there through IPC, not `wtype`.
- A singleton exists only once something uses it: open the panel that uses a service before calling its IPC, or `q` says "Target not found".
- No hover: `hyprctl dispatch 'hl.dsp.cursor.move({x=700,y=724})'` moves the pointer, but the shell gets no motion from it, so whatever hovering opens or closes is left to `make dev`.
- No click tool: what a later test needs again gets `HOOKS`; to click an item once, copy `shell/` to the scratchpad, add a one-shot `Timer` that calls the item's `clicked()`, and pass the copy as SHELL_DIR.
- Wi-Fi, Bluetooth, sound, drives, brightness (without `SCREENS=1`) and NetworkManager act on the real hardware: say so before such a test, and never one that could cut the connection or darken the screen without a way back by itself.
- A screenshot through the real shell's capture lands in `~/Pictures/Screenshots`: delete what the test made.
- A package the system lacks: `dnf download` it and unpack it with `rpm2cpio | cpio` into `build/test/<name>-pkg`, then run it with `LD_LIBRARY_PATH`; installing is the author's decision.
- The emoji picker needs `make emoji` first (`UNICODE=build/emoji-src/usr/share/unicode` for an unpacked copy).
- The Neovim config is tried headless, with the `XDG_*` folders in the scratchpad and `HYPRDORA_NVIM=$PWD/configs/nvim`; load a file with `+"lua dofile(...)"`, not `+luafile`.
- The Bash tool's shell is zsh: unquoted variables do not split, a glob that matches nothing aborts the command, `echo` reads backslashes (use `printf`), and a heredoc ends at the first line equal to its marker, even inside Lua.

## Example

With `SCRATCH` set to the session's scratchpad:

```bash
cat > "$SCRATCH/sound.sh" <<'BODY'
q panel open sound; sleep 1.5
q audio describe | head -5
grim "$T/shots/sound.png"
W -k Escape; sleep 1
printf 'open after Esc: %s\n' "$(q panel current)"
BODY
tools/nested-test.sh sound "$SCRATCH/sound.sh"
```
