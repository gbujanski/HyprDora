# Development

## Requirements

On a new computer, `make deps` installs what `make lint`, `make rpm` and `make install` need: the tools from Fedora, the package's build requirements read from its spec, and StyLua, which Fedora does not package, from its GitHub release into `~/.local/bin`. `make deps-iso` adds what `make iso` needs; the ISO is also built from Fedora's netinstall image, which the first build downloads into `build/iso/source/`. CI installs its tools with the same targets, so the lists in the `Makefile` stay true. A target whose tool is missing stops at once and names the `make deps` target to run.

`make dev` and `tools/nested-test.sh` run the shell from the repository on a HyprDora system: Hyprland, Quickshell and the other programs come from the installed package.

## Running the shell

`make dev` starts the shell and the Lua config from the repository in a nested Hyprland window, without touching the running session. Every keybinding uses `ALT` instead of `SUPER` there, because the outer session captures `SUPER`; one that already has `ALT`, such as the magnifier's `SUPER + ALT`, uses `CTRL` instead. For example, `ALT + A` opens the action center.

The emoji picker's data is not in the repository: the package writes it when it builds, from `unicode-emoji` and `cldr-emoji-annotation`, to `/usr/share/hyprdora/data/emoji.json`. A development shell reads it from `build/data/emoji.json`, which `make emoji` writes; with the two packages unpacked rather than installed, `make emoji UNICODE=<folder>/usr/share/unicode`.

Its config files live in `build/dev/config`, so saving monitors or a wallpaper does not change the real ones. `settings.json` and `settings.lua` are copied there on the first run. Services such as `hypridle` and the portal backend, which draws the wallpaper, are not started in a nested session, so it has none.

`make install` builds the packages and installs `hyprdora` on the running system, numbered as a snapshot after the last release, so it always installs over what is there and the next release replaces it; then it reloads Hyprland and restarts the shell and the portal backend, so a change can be tried in the real session. It asks for `sudo`.

## Releases

Nothing is committed to `main` itself. Work goes on one branch at a time, `dev`, started from `main`, a commit for each change; it reaches `main` through a pull request merged with "Rebase and merge", so `main` keeps a straight history without merge commits. GitHub rebases a pull request of at most 100 commits, so `dev` goes to `main` well before it gathers that many. Then `dev` is deleted and started again from the updated `main`: GitHub's rebase gives the commits new hashes, so a `dev` that lived on would differ from `main`. One branch at a time also keeps changes to the same files, such as the settings or the translations, from conflicting. CI checks every push to `main` and every pull request. What is released is marked by tags and GitHub releases, not by a branch: Packit builds the packages in the COPR project `gbujanski/hyprdora` only when a release is published (`.packit.yaml`). A release:

1. On `dev`, raise `base_version` in `packaging/hyprdora.spec`. In `CHANGELOG.md`, which each change fills in as it is made, Unreleased becomes the version's section, with a sentence on the release and a link comparing it with the last one; a short `%changelog` entry in the spec names its main changes. Merge it to `main` through a pull request as above.
2. Once CI passes on `main`, publish a GitHub release with a new tag `vX.Y.Z` on `main`, the same version, its notes the version's section of `CHANGELOG.md`.

Releases come when a set of changes is ready and tried, at most about once a month, and not on a Friday, a weekend or late at night; a fix that cannot wait gets a patch release.

## Keybindings

Defaults are in `hypr/binds.lua`, one per line, under group headings such as `{ group = "Windows" }`, which the shortcut list in the settings and the cheat sheet (`SUPER + /`) show.

Keyboard shortcuts in the settings change a default's keys or turn it off, and add shortcuts that start an application or a command. They are kept in `settings.json` (`shortcutChanges`, `customShortcuts`) and written to `~/.config/hypr/shortcuts.lua`, which Hyprland reads after the defaults. While new keys are recorded, Hyprland is in an empty submap, `record`, so they do not start what they are bound to; Escape leaves it.

For more, create `~/.config/hypr/binds.lua` and list only what differs. It comes after `shortcuts.lua` and wins, and what it sets the settings show but do not change. Saving the file applies it.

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

A new binding without a group heading is listed under Other.

A new named action goes in `hypr/lib/actions.lua`.

## Hyprland settings

`~/.config/hypr/settings.lua` runs after the defaults, so anything set there wins:

```lua
hl.config({ input = { repeat_rate = 40 } })
```

Keyboard layouts, pointer speed and the touchpad are chosen in the settings, which write them to `~/.config/hypr/input.lua`; the same option in `settings.lua` would win over the settings, so it is better left out there. Without layouts chosen, the system's layouts from the installer apply.

An error in a user file appears as a notification, and the defaults still load. `monitors.lua` is generated by the shell; it may be edited, and the display settings write it anew when they save a layout.

## Settings

`~/.config/hyprdora/settings.json` overrides the defaults in `shell/config/Settings.qml`, which lists every key. Every key is optional, and saving the file applies it. The settings button in the action center writes the same file, so everyday settings need no editing. The `"//"` key on top is a note for whoever opens the file and is not a setting.

The shell makes `settings.json`, and `monitors.lua` and `input.lua` in `~/.config/hypr`, when they are missing, at start or after being deleted, with no settings and no rules: watching them for changes needs a file, and a deleted folder would end the watch for good. Deleting one is therefore the same as emptying it, a return to the defaults.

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

To add a settings category, add an entry to `categories` in `modules/actioncenter/settings/SettingsMenu.qml` and a component that reads `Settings` and saves with `Settings.set` or `Settings.setIn`.

## Adding a language

Copy `shell/i18n/en.json` to `shell/i18n/<code>.json` and translate the values. A missing key falls back to English. Keys stay in alphabetical order, and every language has the same keys; `make lint` checks both.

Plurals are objects. Languages with simple plurals need `one` and `other`. If a language needs other forms, add its rule to `pluralRules` in `shell/config/I18n.qml`.

```json
"notifications.count": { "one": "{count} notification", "other": "{count} notifications" }
```

In QML: `I18n.t("notifications.count", { count: 3 })`.

## Logs

Each service that logs has a `LoggingCategory` named `hyprdora.<service>` and logs through it, as in `console.warn(log, "unreadable pactl output")`; Qt prints the category in front.

- **Warning:** something failed, and the user feels it or a feature does not work.
- **Info:** the shell put something right by itself: a watched stream that ended and runs again, a file made again, a fallback taken.
- **Debug:** details for development, such as a helper's result.

`shell-start` chooses the mode. A development copy (`-p`, as `make dev` and `tools/nested-test.sh` start it) shows the shell's debug messages too. An installed shell shows warnings and info, and leaves out warnings of other components that say nothing about the shell: Fedora desktop files Quickshell cannot parse, accessibility and PipeWire volume notices.

Where to read them: `journalctl --user -u hyprdora-shell` keeps the installed shell's log across restarts, and is what a bug report needs. `qs -c hyprdora log` (`qs -p shell log` for a development copy) reads the running instance's log file, which goes with the next restart of the computer; `-r` filters it with the same rules.

## Applications on the welcome screen

The welcome screen, at a user's first HyprDora session and later under Applications in the settings, offers what the base system leaves out. `configs/extras/catalog.json` lists it in groups. An item names its packages or Flathub applications, and can add a repository from `configs/extras/repos/` (its key pinned in `packaging/keys/`), RPM Fusion, services to enable, groups for the user, a login shell, and the kinds of default application it can be with its desktop file (`defaults`), which the screen's second step offers. Its name and description go in the translations as `extras.<id>` and `extras.<id>.description`. `/usr/libexec/hyprdora/install-extras` installs the chosen items as root through pkexec, with every package's signature checked by dnf; a step in the user's home, such as VS Code's keyring setting or Oh My Zsh, is in `services/Extras.qml`.

## Code conventions

- English everywhere in the repository: code, comments, Markdown, commit messages.
- One-line comments only where truly needed. They explain why, not what, in plain facts about the code and the system: never which other desktop or project something follows, nor that it was chosen because others do it. The same goes for the documentation and the changelog.
- Doc comments on functions: purpose, parameters, return value. JSDoc style in QML/JS, LuaLS `---@param` in Lua, docstrings in Python, a header comment in shell scripts. Required in services, libraries and scripts; trivial signal handlers are exempt.
- Logic that can run in QML is written in QML. Python is used only where QML cannot do the job, and shell only where the desktop is not running.
- Conventional Commits (`feat(shell): ...`), committed to `dev`, the first line no longer than 72 characters, as GitHub cuts a pull request's title there (see [Releases](#releases)).
- Documentation changes land in the same commit as the code they describe.
- No dead code: a change that stops using a translation key, an icon, a Theme token, a setting, a function or a file removes it in the same commit. It can always be added back.
- Watching the local system goes through `EventSources` in `shell/base/`, never straight from a module or another service: a process that prints events (`nmcli monitor`), a file watched for changes (`FileView.watchChanges`), or a poll where nothing can be subscribed to. Each source runs once however many listen, starts with its first listener and stops after its last, ends with the shell and restarts if it fails, so a change of tool happens in one place. Subscribing to an event comes before polling it.
- Downloads on a schedule (weather, updates, calendars) run through `ScheduledTask` (`shell/services/`), which decides when they may run: not while offline, waiting on a metered network unless allowed, catching up once the network returns or after waking. The data stays in the service that owns it.
- Every size in the shell goes through the text size chosen under Accessibility: a `Theme` token, or `Theme.px(8)` for a number of its own, so a new text size applies at once. Borders and 1-pixel lines keep their width. A number that is not the shell's own size, such as a window's from Hyprland, says so in a comment starting `unscaled:`.
- A new tool the system needs (a package the spec requires) is the author's decision, with its pros and cons laid out first.

## Faults of others

HyprDora does not work around a fault of another program, library or driver it is built on. Such a fault goes into `docs/known-issues.md`, with what the user notices and whose fault it is, and stays there until it is fixed where it lies.

- Before a fault is noted, the author hears whose it is, how that was found, and what HyprDora could do about it, each option named for what it is: a workaround, against this rule.
- A workaround is made only when the author chooses so. It goes into `docs/workarounds.md` with a way to tell whether it is still needed, and its code carries a comment `Workaround: NAME` with the entry's name; `make lint` checks that the two agree. Before that code is changed, and before each release, whether it is still needed is checked, and once the fault is fixed the workaround goes.
- A fix that needs another fix for its own side effects is a sign of the wrong approach: the work stops, and the cause and the right way are found, as other desktops and the program's own project do it, before anything more is built.
- What waits for others, a workaround, a known issue of another program or a roadmap item under Waiting for others, names in a `<!-- watch: PACKAGE VERSION -->` comment the package and the version last checked. Before each release `tools/check-upstream.py` lists those Fedora has a newer version of, so that a fix or new support is tried rather than waited for.

## Tools

`make lint` runs `qmllint`, `qmlformat`, `shellcheck`, `ruff` (with its security rules, `ruff.toml`) and `stylua` on the files that exist, and checks the translations; `tools/check-quoting.py` also reports a value written straight into a `sh -c` script or a Lua string in QML ([security](security.md#text-from-outside)), `tools/check-sizes.py` a size written as a bare number, and `tools/check-make-docs.py` a target in `make help` that this page and `AGENTS.md` leave out, a target neither in `make help` nor part of another, or a `make` target the documentation names that does not exist, `tools/test-host-guard.py` a command that `tools/host-guard.py`, the hook keeping Claude Code and Codex off the running system, lets through or refuses wrongly, and `tools/check-workarounds.py` a workaround in the code that `docs/workarounds.md` leaves out, or an entry there with no code, and `docs/roadmap.md` a ticked item, as a finished one leaves the roadmap in the commit that finishes it. `make lint-changed` runs the same on the files changed since the last commit, in a second or two, for checks while working. Which QML warnings count is set in `shell/.qmllint.ini`, which `qmlls` reads too, so an editor reports the same as `make lint`: neither can see Quickshell's types or the `qs.*` modules, and the categories that would only report that are off. Set `QT_BIN` if the Qt tools are not in `/usr/lib64/qt6/bin`.

The hooks for coding agents are in `.claude/settings.json` and `.codex/hooks.json`, which run the same scripts from `tools/`; a change to one goes into the other. Codex runs them only once they are approved with `/hooks`, and again after each change to `.codex/hooks.json`.

GitHub Actions runs `make lint` and `make rpm` on every push to `dev` and `main` and every pull request (`.github/workflows/ci.yml`), in Fedora 44 containers, and checks the subjects of the commits not yet on `main` with `tools/check-commits.py`, so CI uses the same linters as a local check, and a package that would not build in COPR fails before a release. StyLua comes from its release, pinned by checksum in `tools/install-stylua.sh`; moving to a new version means changing the version and the checksum there.
