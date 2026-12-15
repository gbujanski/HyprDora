# Notes for AI coding agents

HyprDora is a Fedora desktop on Hyprland: the shell is Quickshell (QML) in `shell/`, the Hyprland config is Lua in `hypr/`, the package and the ISO in `packaging/` and `kickstart/`. `docs/architecture.md` maps it; `docs/decisions/` says why the larger choices were made.

Read `docs/development.md` before changing anything; its code conventions apply to every change. In short:

- English in the repository; the code explains itself, comments say why.
- Logic in QML; Python only where QML cannot do the job.
- No dead code: what a change stops using (translation keys, icons, Theme tokens, settings, functions, files) is removed in the same commit.
- Watching the local system goes through `EventSources` (`shell/base/`); scheduled downloads through `ScheduledTask` (`shell/services/`). Never a watch, poll or download timer of one's own.
- A new package the system needs is the author's decision.
- A fault of another program, library or driver is not worked around: the author hears whose it is and the options, then it goes into `docs/known-issues.md`, or by the author's choice into `docs/workarounds.md` as a marked workaround (`docs/development.md`, Faults of others). A fix that needs fixes for its own side effects means stopping to find the cause. The `fix` skill is the procedure.
- Commits follow Conventional Commits, the first line at most 72 characters (`tools/check-commits.py`, in CI). They go to `dev`, never to `main`, and only when the author asks.

## Commands

- `make deps`: installs the tools the other targets need, with `sudo`; a target names it when a tool is missing.
- `make lint`: `qmllint`, `qmlformat`, `shellcheck`, `ruff`, `stylua`, quoting, sizes and the translations, about 17 s. It prints only what is wrong, then `lint: ok`. It passes before every commit; CI runs the same. `make lint-changed` checks only the changed files, for while working.
- `Hyprland --verify-config --config hypr/init.lua`: errors in the Lua config.
- `tools/nested-test.sh NAME BODY`: runs a test file against the repository's shell in a nested Hyprland, out of the author's sight; its header lists the variables, `docs/testing.md` shows an example. Settle what a change does there before handing it over.
- `tools/vm.sh KIND COMMAND`: a whole system in QEMU, installed from COPR, the ISO or onto an encrypted disk with a TPM; `docs/testing.md` says when. `start`, `root`, `packages`, `backup` and the rest are in its header: use them rather than SSH, waiting loops or copies by hand. It takes a quarter of the computer's memory, at least 2.5 GB, under a hard limit.
- `tools/boot-log.py`: the stages of the last starts, a start's silences and its lines between two times, from the journal, in place of `journalctl` and `awk` by hand.
- `tools/thermal-log.py`: a laptop's fan, temperatures, load and power settings sampled over a while, in place of reading `/sys` by hand.
- `make emoji`: the emoji picker's data in `build/data/`, which a nested shell reads.
- Nothing is tried on the running system or session, which is the author's: not its power, network, sound, settings, packages, services, Hyprland or shell. What has to act on a system goes through `tools/nested-test.sh` or `tools/vm.sh`, which cannot reach it; where neither can do it, a script is added that reaches only the sandbox or the test machine.
- `make dev` and `make install` are the author's: a visible nested session, and an install on the running system with `sudo`.

## Documentation

`docs/` is for people: what a thing does and why, briefly. How it was tested and how it is built inside go into the commit message, not into `docs/`. Documentation changes land in the same commit as the code they describe.

`CHANGELOG.md` is kept by whoever makes the change, in the same commit: a change someone using HyprDora would notice gets a line under Unreleased, in Added, Changed, Fixed, Removed or Security, written for them rather than for a developer; a fix to something not yet released amends its line instead. Refactoring, tests, tooling, CI and documentation for developers get none.
