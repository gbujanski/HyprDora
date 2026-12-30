---
name: feature
description: The procedure for a new HyprDora feature or a larger change, from research to a reviewed commit. Use when starting a feature, a new setting or service, or a fix that changes how something works.
---

# A new feature

1. **Earlier choices.** `tools/doc.py -s WORD...` finds what was decided on the subject, what is known of it and what waits on another program, in the documentation, the roadmap's history and the commit messages. Try another word for it when one finds little.
2. **How others do it**, only when the feature has a design choice to make (what to show, which tool, what is the default): how other desktops and the tool's upstream project do it. What is learned there shapes the choice; it is not cited in the code, the documentation or the changelog. A plain fix skips this.
3. **Read the API at its source**, not from memory: Hyprland's stubs (`/usr/share/hypr/stubs/hl.meta.lua`), Quickshell's documentation, the freedesktop specification, the program's `--help` or man page, its D-Bus introspection (`busctl --user introspect …`, in a nested test or a test machine, as the agent's sandbox reaches no bus).
4. **Prefer a standard** to parsing output meant for people: a D-Bus service, a portal, a freedesktop specification, JSON output, a file in a known format. A watch goes through `EventSources`, a scheduled download through `ScheduledTask`.
5. **Choices with a trade-off go to the author first**, with the options, their pros and cons, and a recommendation: a new package, a different default, dropping something that exists. Several at once go in a decision file in `.tmp/`, in the author's format (see memory). Do not build before the answer.
6. **Build it**, with its documentation in `docs/` (what and why, for people) and its translations in every language, and remove what it stops using. Decide whether a user would notice it: if so, a line under Unreleased in `CHANGELOG.md`, in the same commit, which also removes its item from `docs/roadmap.md`. A change to how HyprDora is installed (the spec's `Requires`, the repositories, the kickstart) is checked against `docs/installation.md` too, and a file it adds to the system against `docs/system-files.md`, which no script can read for it.
7. **Check it:** with tests of what it does, kept in `tests/` (`docs/testing.md`, Automated tests), then `make lint` and `tools/run-tests.py`, and the `nested-test` skill for the shell, the `vm-test` skill for the system, or `Hyprland --verify-config --config hypr/init.lua` for the config.
8. **Review it:** as the section Review of `AGENTS.md` says: for bugs by the `review-change` skill, and for security by the `security-reviewer` agent where it applies. Fix what is right, and bring to the author what needs a decision.
9. **Hand it over** with what was tested and what was not, and wait for "commituj". The commit message says what and why, and how it was tested.
