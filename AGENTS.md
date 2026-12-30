# Notes for AI coding agents

HyprDora is a Fedora desktop on Hyprland: the shell is Quickshell (QML) in `shell/`, the Hyprland config is Lua in `hypr/`, the package and the ISO in `packaging/` and `kickstart/`. `docs/architecture.md` maps it; `docs/decisions/` says why the larger choices were made; `docs/roadmap.md`, section Next, is what to do next.

This file holds what every task needs. Read the rest when its turn comes, if your tool has not loaded it by itself:

- Before changing code: the section Code conventions of `docs/development.md`, and the files in `.claude/rules/` that `tools/for-change.py FILE...` names for what you change; it names the workarounds and tests too.
- Before a task: its procedure in `.agents/skills/NAME/SKILL.md` (`.claude/skills` is a link to the same folder). `fix` for a fault, `feature` for something new, `nested-test` for trying a change to the shell, `vm-test` for one to the system, `review-change` for the review before a commit, `roadmap` for new topics from the author, `release` only when the author asks for one.

## Keeping the author informed

- A topic starts with a message to the author, before anything is changed or tested: which topic it is, what is wrong or missing now, and how you mean to solve it, in a few plain sentences that can be followed without opening the roadmap. Read only what you need to write it. It is due every time, also when the roadmap already settles the solution or asks for no plan; then tell what it settles. End it by asking whether you may start, and wait: nothing is changed or tested before the author says yes. If the solution has to change on the way, stop: tell what came up, why the agreed one does not hold and what you propose instead, and wait for a yes again. Details that leave the agreed solution as it is need no new question.
- Before every call that will ask the author for approval, such as an edit in `tools/` or `.githooks/`, write a sentence or two right before it: what it changes or runs, and what for. The author sees the code in the prompt, but not the reason for it. Several calls in a row each get their own.

## The author's system

- Nothing is tried on the running system or session, which is the author's: not its power, network, sound, settings, packages, services, Hyprland or shell. What has to act on a system goes through `tools/nested-test.sh` or `tools/vm.sh`, which cannot reach it; where neither can do it, a script is added that reaches only the sandbox or the test machine. Before calling an IPC function in a test, read what it does.
- Shell commands run in the agent's own sandbox, which reaches neither the system's and the session's sockets nor files outside the repository and the scratchpad; edits elsewhere and of the sandbox's own settings are refused, and so is a script in `tools/` started from another folder. `USB=1` before one, which hands the author's devices to a test machine, is the author's to use. The author's keys and passwords (`~/.ssh`, `~/.gnupg`, the keyrings, Wi-Fi passwords) are not read. The rule holds where neither runs, too. `tools/` and `.githooks/` are read-only there, as they run outside it: they are changed with the editing tool alone, which asks the author each time, so put what belongs together into one edit and leave no hook broken in between. A refusal is final: never look for another way to the same effect. Something harmless refused wrongly is brought to the author.
- `tools/nested-test.sh`, `tools/vm.sh`, `tools/run-tests.py` and the system tests run outside that sandbox: a nested test, a unit test and a machine have their own, the script tests none, so nothing that acts on a system goes into those. They do so only as a command by themselves: with a pipe, a `;` or a `$(…)` in the line they stay inside and fail.
- `make dev`, `make install` and anything with `sudo` are the author's to run.

## Rules

- English in the repository; the code explains itself, comments say why.
- No dead code: what a change stops using (translation keys, icons, Theme tokens, settings, functions, files) is removed in the same commit.
- The author decides on a new package the system needs, and on any workaround: a fault of another program, library or driver is not worked around but brought to the author (the `fix` skill).
- New topics from the author, one or a list, are written into the roadmap by the `roadmap` skill, also when they come during other work; nothing is built yet, unless the author asks to have it done now. A fault you come across yourself is reported to the author, not added.
- Commits follow Conventional Commits, the first line at most 72 characters. They go to `dev`, never to `main`, and only when the author asks.
- One topic per session.
- What a script can check, a script checks. Before doing something by hand or with a throwaway script, look whether one in `tools/` does it; when something repeats, was got wrong twice or would be needed by a later session, propose a script, hook, skill or rule for it, at the latest when handing the work over: what it does and where it would go.
- `build/` holds only what scripts make and can make again. What is written for the moment, such as a plan, notes for the next few days or a file of decisions for the author, goes into `.tmp/`. The tests of a test machine keep their logs in `.log/`, as a failed run's cannot be made again. Git ignores all three.
- Read narrowly: search for the symbol, heading or error first, then read that part. Documentation, the roadmap included, is read through `tools/doc.py`, which lists the pages, shows a page's headings with their sizes, prints one section or item, or with `-s` finds where a topic comes up, in the commit messages too. Cut command output with `tail`, `grep` or `cut`. A shell's state is checked as text through IPC, with a screenshot only where the look changes.

## Checks

- `make lint-changed` while working, which names the changed files it checks and those no linter reads, `make lint` before every commit (about 17 s; it prints only what is wrong, then `lint: ok`).
- `tools/run-tests.py` after every change, before it is handed over: it runs the tests that cover the changed files, about 15 s with one in a nested session, and lists each with the changed files it covers, those left to be run by hand and the files without a test. Beside that it prints one line when all passed, otherwise only what failed. A new test is added to `tests/covers.toml` with the files it covers. `tools/run-tests.py system` for what a whole system shows.
- A fix comes with a test that fails before it and passes after, a feature with tests of what it does, each at the lowest layer that shows the real behaviour (`docs/testing.md`, Automated tests). What has to be tried and has no test gets one, kept in `tests/`, rather than a throwaway check. A failing test is not made to pass by asking less of it.
- `Hyprland --verify-config --config hypr/init.lua` for the Lua config, `tools/nested-test.sh` for the shell, `tools/vm.sh` for a whole system. Settle what a change does there before handing it over. Each script in `tools/` describes itself in its header.

## Review

- Before its commit a change to code is reviewed for bugs, by the `review-change` skill; one to text alone, such as documentation, the roadmap or a skill, is not. At the low level for a small fix in one place, at the usual one for a larger change and for anything that touches secrets, root, polkit or the disk.
- Every review, for bugs or security, ends with the change's files, new ones included: which were read whole, which only as a diff and which not. Compare them with the line `files:` of `tools/for-change.py`; what is missing is reviewed before the commit. The devices in `git status --short`, such as `.bashrc` or `.mcp.json`, are no files of the change: Claude Code's sandbox puts them where a file it protects is missing.
- A change to HyprDora itself that touches what `.claude/rules/security.md` names, or how a secret is stored, shown, copied or removed, also gets a security review. Tests, `tools/` and the agents' settings get none, and in any review of them only one thing counts as a finding of safety: an ordinary mistake that can reach the author's computer. An attack on the test environment is no finding, and nothing is added against one. Whoever wrote a change does not review its security: a separate agent does, by `.claude/agents/security-reviewer.md`.

## Documentation

`docs/` is for people, those who use HyprDora and those who change its code: what a thing does and why, briefly, and in one place. A page starts with a sentence on whom it is for and what it holds, which `tools/doc.py` lists, and has headings short enough to be read one at a time. What only an agent needs goes into a skill. How it was tested and how it is built inside go into the commit message, not into `docs/`. Documentation changes land in the same commit as the code they describe.

`CHANGELOG.md` is kept by whoever makes the change, in the same commit: a change someone using HyprDora would notice gets a line under Unreleased, in Added, Changed, Fixed, Removed or Security, written for them rather than for a developer; a fix to something not yet released amends its line instead. Refactoring, tests, tooling, CI and documentation for developers get none.
