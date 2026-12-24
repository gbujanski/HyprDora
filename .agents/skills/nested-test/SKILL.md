---
name: nested-test
description: Test a change to HyprDora's shell or Hyprland config in a nested Hyprland, out of the author's sight, with tools/nested-test.sh. Use before handing over any change to shell/ or hypr/, and to find out how the shell behaves.
---

# Testing in a nested Hyprland

`tools/nested-test.sh NAME BODY [SHELL_DIR]` starts a nested Hyprland with the repository's shell and config, sources the bash file BODY once the shell answers, and closes it, in a few seconds. Results go to `build/test/NAME` (`config/`, `state/`, `data/`, `shots/`, `hyprland.out`); errors from the shell's log are printed at the end.

With `SCRATCH` set to the session's scratchpad, where the body is kept:

```bash
cat > "$SCRATCH/sound.sh" <<'BODY'
q panel open sound; sleep 1.5
q audio describe | head -5
W -k Escape; sleep 1
printf 'open after Esc: %s\n' "$(q panel current)"
BODY
tools/nested-test.sh sound "$SCRATCH/sound.sh"
```

## In the body

- `q ARGS` is the nested shell's IPC (`q panel open sound`, `q panel settings displays`, `q panel launcher clipboard`), `W ARGS` is `wtype` (`W -k Escape`, `W "text"`), `hyprctl` talks to the nested Hyprland. `$T` is the result folder, `$R` the repository, `$SH` the shell's folder.
- Check state as text first: most services answer `q <target> describe`, and `q eventsources describe` lists the running sources. A service the test needs but lacks a `describe` gets one in its `IpcHandler`. A screenshot (`grim "$T/shots/name.png"`) only where the look changes, and one rather than several.
- What the shell would do outside is only noted, and printed since the last time by `opened` (files and addresses opened) and `power` (restarts, power offs, suspends).
- `relaunch` ends the shell and starts it again, to see what it kept. Tests started at once wait for each other, so nothing is won by it.
- `is WHAT EXPECTED COMMAND` checks, and waits up to 5 s for it, in place of a `sleep` and a `printf`. That nothing came of what is noted and emptied as it is read (`opened`, `power`, `openmeteo asked`) is checked with `nothing WHAT COMMAND`, after a `sleep`: `is` would read it a second time and find it empty. The runner exits with 1 when a check failed, the shell logged an error or anything did not start.

## A test that is kept

What a later change could break, or what is run a second time, goes into `tests/integration/NAME.sh`, with what it needs in its head (`# with: HOOKS=notes`), and `tools/run-tests.py` runs it. See that it fails with the fix taken out. After a change to the runner itself, `tools/test-run-tests.py integration`.

## What the sandbox lacks

No system bus, network, sound or devices, so no Wi-Fi, Bluetooth, sound, drives or NetworkManager: those are tried in a test machine (the `vm-test` skill). The body writes only to `$T` and `/tmp`. The author's session cannot be reached from it, and no test may be changed so that it can.

What a test needs of these, it gets from a variable, which stands in the body on a line of its own: `# with: KEYRING=1`. Before the command it would keep the runner in the agent's sandbox, where it fails. The files of `SETTINGS`, `STATE` and `DATA` are named there from the repository's folder. Each is described in the runner's header alone: `grep -A14 '^#   KEYRING ' tools/nested-test.sh`.

| Variable | For |
|---|---|
| `SETTINGS`, `STATE`, `DATA` | starting with given settings, or with what an earlier test left, as after a restart |
| `EMPTY_CONFIG` | a new account, with no config folders |
| `KEYRING` | passwords and secret notes: a keyring of the test's own, never the session's |
| `HOOKS` | driving what has no IPC and cannot be clicked: `notes`, `restart`, `launcher`, `settings`, `firmware` |
| `OPENMETEO` | the weather and the automatic time zone |
| `SCREENS` | brightness, dimming when idle, the light sensor |
| `UPOWER` | the battery panel, its warnings, the charge limit |
| `LAYOUT` | the display layout and its modes, a laptop's lid |
| `TIMEOUT` | a test longer than 120 s, after which Hyprland and the shell are ended, which looks like the shell dying |

## Pitfalls

- A test starts as a new account, so the welcome screen opens by itself and stays open. To measure memory or take a screenshot without it, give `STATE` a folder with `hyprdora/welcome-done` in it.
- NAME is wiped first: never give a test the name of another folder in `build/test` (such as an unpacked package).
- The window goes to workspace 10 silently and the nested Hyprland draws on a headless output, `HYPRDORA-TEST` 1440x900. Never show a test window on the author's screen; `make dev` is the author's visible session.
- Every `SUPER` bind is `ALT` there (`CTRL` where `ALT` is taken), so `W -M logo` does nothing: open panels through `q panel …` and check a bind with `hyprctl binds -j`.
- `wtype`'s first key comes as keycode 9, Escape: in a submap such as `record` it leaves the submap. Send bare keys there through IPC, not `wtype`.
- A singleton exists only once something uses it: open the panel that uses a service before calling its IPC, or `q` says "Target not found".
- No hover: `hyprctl dispatch 'hl.dsp.cursor.move({x=700,y=724})'` moves the pointer, but the shell gets no motion from it, so whatever hovering opens or closes is left to `make dev`.
- No click tool: what a later test needs again gets `HOOKS`; to click an item once, copy `shell/` to the scratchpad, add a one-shot `Timer` that calls the item's `clicked()`, and pass the copy as SHELL_DIR.
- Programs the shell asks, such as `flatpak` or `dnf`, can be stood in for by scripts in a folder beside the body, put first in `PATH`. `cliphist` is the nested session's, which keeps text copied there as a real one does; `printf x | cliphist store` adds to it without copying.
- A package the system lacks: `dnf download` it and unpack it with `rpm2cpio | cpio` into `build/test/<name>-pkg`, then run it with `LD_LIBRARY_PATH`; installing is the author's decision.
- The emoji picker needs `make emoji` first (`UNICODE=build/emoji-src/usr/share/unicode` for an unpacked copy).
- The Neovim config is tried headless, with the `XDG_*` folders in the scratchpad and `HYPRDORA_NVIM=$PWD/configs/nvim`; load a file with `+"lua dofile(...)"`, not `+luafile`.
- The Bash tool's shell is zsh: unquoted variables do not split, a glob that matches nothing aborts the command, `echo` reads backslashes (use `printf`), and a heredoc ends at the first line equal to its marker, even inside Lua.
