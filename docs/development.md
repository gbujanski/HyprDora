# Development

For those who change HyprDora's code, people and agents alike: running it from the repository, adding to it, the code conventions and the branches. How a change is tried is in [testing](testing.md), how the parts fit together in [architecture](architecture.md), and what can be set without touching the code in [configuration](configuration.md).

## Requirements

On a new computer, `make deps` installs what `make lint`, the tests, `make rpm` and `make install` need: the tools from Fedora, the package's build requirements read from its spec, and StyLua, which Fedora does not package, from its GitHub release into `~/.local/bin`. `make deps-iso` adds what `make iso` needs; the ISO is also built from Fedora's netinstall image, which the first build downloads into `build/iso/source/`. `make deps-nested` installs what `make test-integration` needs where HyprDora is not installed, as in CI: it adds the package's repositories and what the package requires. CI installs its tools with the same targets, so the lists in the `Makefile` stay true. A target whose tool is missing stops at once and names the `make deps` target to run.

`make dev` and `tools/nested-test.sh` run the shell from the repository on a HyprDora system: Hyprland, Quickshell and the other programs come from the installed package.

## Running the shell

`make dev` starts the shell and the Lua config from the repository in a nested Hyprland window, without touching the running session. Every keybinding uses `ALT` instead of `SUPER` there, because the outer session captures `SUPER`; one that already has `ALT`, such as the magnifier's `SUPER + ALT`, uses `CTRL` instead. For example, `ALT + A` opens the action center.

The emoji picker's data is not in the repository: the package writes it when it builds, from `unicode-emoji` and `cldr-emoji-annotation`, to `/usr/share/hyprdora/data/emoji.json`. A development shell reads it from `build/data/emoji.json`, which `make emoji` writes; with the two packages unpacked rather than installed, `make emoji UNICODE=<folder>/usr/share/unicode`.

Its config files live in `build/dev/config`, so saving monitors or a wallpaper does not change the real ones. `settings.json` and `settings.lua` are copied there on the first run. Services such as `hypridle` and the portal backend, which draws the wallpaper, are not started in a nested session, so it has none. Only one program can own the notification service, so notifications go to the session's own shell, and Wi-Fi, Bluetooth, audio and brightness act on the real hardware.

`make install` builds the packages and installs `hyprdora` on the running system, numbered as a snapshot after the last release, so it always installs over what is there and the next release replaces it; then it reloads Hyprland and restarts the shell and the portal backend, so a change can be tried in the real session. It asks for `sudo`.

## Packages

`make rpm` builds the packages of a release ([what they are](installation.md#what-the-packages-are)) from the repository, numbered as a snapshot after the last release, such as `0.1.0^20261124.153000.git045dbd0`, so the next release from COPR replaces them. They land in `build/rpm/RPMS/noarch` and install from their files as those from COPR do. Its temporary files go to `TMPDIR` when that is set, otherwise to `/var/tmp`.

Upgrading to a new Fedora release needs `hyprdora-release` built for it, since it replaces the package that names the release: `packaging/release/refresh.sh 45` takes the files that come from Fedora 45, and `make rpm FEDORA=45` builds the package as `hyprdora-release-45`.

## Branches and releases

Nothing is committed to `main` itself. Work goes on one branch at a time, `dev`, started from `main`, a commit for each change; it reaches `main` through a pull request merged with "Rebase and merge", so `main` keeps a straight history without merge commits. GitHub rebases a pull request of at most 100 commits, so `dev` goes to `main` well before it gathers that many. Then `dev` is deleted and started again from the updated `main`: GitHub's rebase gives the commits new hashes, so a `dev` that lived on would differ from `main`. One branch at a time also keeps changes to the same files, such as the settings or the translations, from conflicting.

What is released is marked by tags and GitHub releases, not by a branch: Packit builds the packages in the COPR project `gbujanski/hyprdora` only when a release is published (`.packit.yaml`). When a release comes and its steps are in `.agents/skills/release/SKILL.md`.

## Adding a shortcut or a setting

- **A default shortcut** goes in `hypr/binds.lua`, one per line, under a group heading such as `{ group = "Windows" }`, which the settings and the cheat sheet (`SUPER + /`) show. A new named action goes in `hypr/lib/actions.lua`.
- **A shortcut changed in the settings** is kept in `settings.json` (`shortcutChanges`, `customShortcuts`) and written to `~/.config/hypr/shortcuts.lua`, which Hyprland reads after the defaults. While new keys are recorded, Hyprland is in an empty submap, `record`, so they do not start what they are bound to; Escape leaves it.
- **A setting** gets its default in `shell/config/Settings.qml`, and is read through `Settings` and saved with `Settings.set` or `Settings.setIn`.
- **A settings category** is an entry in `categories` in `shell/modules/actioncenter/settings/SettingsMenu.qml` and a component.
- **The files the shell watches** in the user's folders, `settings.json`, `monitors.lua` and `input.lua`, are made when missing, at start or after being deleted: a watch needs a file, and a deleted folder would end it for good.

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
- Conventional Commits (`feat(shell): ...`), committed to `dev`, the first line no longer than 72 characters, as GitHub cuts a pull request's title there (see [Branches and releases](#branches-and-releases)).
- Documentation changes land in the same commit as the code they describe.
- A fix comes with a test that fails without it, a feature with tests of what it does ([how tests are written](testing.md#automated-tests)).
- No dead code: a change that stops using a translation key, an icon, a Theme token, a setting, a function or a file removes it in the same commit. It can always be added back.
- Watching the local system goes through `EventSources` in `shell/base/`, never straight from a module or another service: a process that prints events (`nmcli monitor`), a file watched for changes (`FileView.watchChanges`), or a poll where nothing can be subscribed to. Each source runs once however many listen, starts with its first listener and stops after its last, ends with the shell and restarts if it fails, so a change of tool happens in one place. Subscribing to an event comes before polling it.
- Downloads on a schedule (weather, updates, calendars) run through `ScheduledTask` (`shell/services/`), which decides when they may run: not while offline, waiting on a metered network unless allowed, catching up once the network returns or after waking. The data stays in the service that owns it.
- Every size in the shell goes through the text size chosen under Accessibility: a `Theme` token, or `Theme.px(8)` for a number of its own, so a new text size applies at once. Borders and 1-pixel lines keep their width. A number that is not the shell's own size, such as a window's from Hyprland, says so in a comment starting `unscaled:`.
- A new tool the system needs (a package the spec requires) is the author's decision, with its pros and cons laid out first.

## Faults of others

HyprDora does not work around a fault of another program, library or driver it is built on. Such a fault goes into `docs/known-issues.md`, with what the user notices and whose fault it is, and stays there until it is fixed where it lies. A workaround is made only when the author chooses so, knowing whose fault it is and what else could be done; it goes into `docs/workarounds.md` with a way to tell whether it is still needed, and its code carries a comment `Workaround: NAME` with the entry's name.

How such a fault is found, brought to the author and watched until it is fixed is in `.agents/skills/fix/SKILL.md`.

## Tools

`make lint` runs the linters (`qmllint`, `qmlformat`, `shellcheck`, `ruff`, `stylua`) and the project's own checks, `tools/check-*.py`; `make lint-changed` runs the same on the files changed since the last commit, in a second or two. `make test`, `make test-integration` and `make test-system` run the [automated tests](testing.md#automated-tests). Every script in `tools/` says in its header what it does and how to run it.

Which QML warnings count is set in `shell/.qmllint.ini`, which `qmlls` reads too, so an editor reports the same as `make lint`: neither can see Quickshell's types or the `qs.*` modules, and the categories that would only report that are off. Set `QT_BIN` if the Qt tools are not in `/usr/lib64/qt6/bin`.

Coding agents run their shell commands in a sandbox that keeps them off the running system, set in `.claude/settings.json` for Claude Code, which needs `bubblewrap` and `socat`, and in `.codex/config.toml` for Codex. The scripts that start a sandbox or a test machine of their own run outside it; they are listed in `excludedCommands`, in `.codex/rules/` and in `tools/sandbox-guard.py`, and `make lint` says when the lists differ.

What runs outside the sandbox must not be an agent's to rewrite unseen. So `tools/` and `.githooks/`, which hold those scripts and the hooks, are read-only in the sandbox, and Claude Code asks before each edit there; read what it shows before saying yes. Codex cannot ask from a hook, so it prepares the change and you apply it. Unit tests are free to change, as `tools/run-tests.py` gives them a sandbox of their own. The `Makefile` and the code are not held back: look through an agent's changes before you run any `make` target yourself, or commit with the git hook on, which runs `make lint` and `make test`.

The hooks for coding agents are in `.claude/settings.json` and `.codex/hooks.json`, which run the same scripts from `tools/`; a change to one goes into the other. Codex runs them only once they are approved with `/hooks`, and again after each change to `.codex/hooks.json`.

`build/` holds what scripts make and can make again: packages, the ISO, test machines and test results. Short-lived work, such as an agent's plans and notes, goes into `.tmp/`. `.log/` keeps the last log of each test of a test machine, as a failed run's cannot be made again. All three are ignored by git, so `git clean -fdx` removes them.

`make hooks`, once in each clone, turns on the git hook in `.githooks/`: every commit is then checked with `make lint` and `make test` first, about 20 s, on the files as they are committed, whatever else is changed in the folder.

`make secrets` looks for keys and passwords in all commits with Gitleaks, which `make deps-secrets` installs. One that is found counts as known to everyone once it was pushed: it is replaced, not only removed. A false find gets its line in `.gitleaksignore`.

GitHub Actions runs `make lint`, `make test`, `make secrets` and `make rpm` on every push to `dev` and `main` and every pull request (`.github/workflows/ci.yml`), in Fedora 44 containers, and checks the subjects of the commits not yet on `main`, so a package that would not build in COPR fails before a release. StyLua comes from its release, pinned by checksum in `tools/install-stylua.sh`; moving to a new version means changing the version and the checksum there.
