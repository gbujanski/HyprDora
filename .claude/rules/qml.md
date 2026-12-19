---
paths:
  - "shell/**"
---

# The shell (QML)

## Before writing it, use what is there

| To | Use |
|---|---|
| put text into Lua (`hyprctl eval`, `dispatch`, a generated `.lua` file) | `Strings.luaString` |
| put text into a shell command | a separate argument after the script, `["sh", "-c", '… "$1" …', "name", text]`; `Strings.quoted` only for a command line that must stay one string |
| compare text the way a search does (case, diacritics) | `Strings.normalized` |
| watch a process, a file or a poll | a source in `EventSources` (`shell/base/`) and an `EventSubscription` |
| download on a schedule | `ScheduledTask` |
| read or save a setting | `Settings.<key>`, `Settings.set`, `Settings.setIn`; a new key gets its default in `config/Settings.qml` |
| a translated text | `I18n.t("key", { … })`; the key in every `i18n/*.json`, in alphabetical order |
| a colour, a size, a spacing | `Theme`, and `Theme.px(n)` for a size of its own (`make lint` refuses a bare number); an icon from `Icons` |
| a row of a list, a choice, a field, the buttons that settle a form | `components/`: `ActionRow`, `ItemRow`, `ListRow`, `Dropdown`, `SegmentedControl`, `Switch`, `SwitchRow`, `SliderRow`, `TextField`, `AppPicker`, `DeleteButton`, `ConfirmButton`, `ErrorBanner`, `EmptyState`, `SectionTitle` |
| a panel at the bar | `BarPanel`, opened through `Panels` |

A helper two files need lives once, in the service or component it belongs to.

## Known quirks

`docs/quirks.md` has what Quickshell and the hardware do unexpectedly, found the hard way. Before changing a service or using a Quickshell type read its section: `tools/doc.py quirks` lists them, `tools/doc.py quirks quickshell` prints files, singletons, IPC and processes; others are Audio, Bluetooth, Wi-Fi, Monitors, Power and backlight, Privacy indicators.

## Qt's JavaScript

Qt's engine lacks `Array.prototype.flatMap`, `Object.fromEntries` and `String.prototype.matchAll`; `Object.entries`, `Array.from`, spread, `?.` and `??` work. Arrays passed through a view's model become Qt lists without some array methods: look an item up by its id in the service. Try JavaScript in Qt's own runtime, not Node: `QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen /usr/lib64/qt6/bin/qml file.qml`, with `console.warn`. When a shell action does nothing, read the log for a `TypeError` first: `qs -c hyprdora log` (`qs -p shell log` for a development copy).

## Conventions

- Logs through the service's `LoggingCategory` (`hyprdora.<service>`), as `docs/development.md` sets out.
- `qmlformat` formats a file after each edit (a hook); `qmllint` runs in `make lint`.
- A singleton exists only once something uses it; its `IpcHandler` answers only after that.
- A value the author may tune is a key in `config/Settings.qml`, not a constant.

## Signs of a patch rather than a fix

Each of these is corrected, or kept as a deliberate exception with a comment that says why (and an entry in `docs/known-issues.md` when the user can notice it):

- a `Timer` or `sleep` waiting for something that has an event;
- parsing text a program prints for people where it has a D-Bus interface, JSON output or a file;
- a copy of code that exists elsewhere, instead of using or moving it;
- a linter warning turned off instead of fixed;
- a workaround without a comment saying why;
- a workaround of another program's fault, which is made only by the author's choice and registered in `docs/workarounds.md` (the `fix` skill).
