---
name: fix
description: The procedure for a fault in HyprDora, from reproducing it to a reviewed commit, and for a fault that lies in another program. Use when the author reports something that does not work or behaves oddly, and before changing code marked as a workaround.
---

# A fault

`docs/development.md`, section Faults of others, is the rule; this is how it is followed. Small faults of one area in the roadmap, such as the hotspot's, are fixed together in one session: the code read, tested and reviewed once, each fault its own commit where they can be told apart.

1. **Reproduce it**, in a nested shell (the `nested-test` skill), a test machine (the `vm-test` skill) or, where neither shows it, on the author's hardware, where the author tries it: say what to do and which output to send back. Settle what exactly happens, from logs and the state as text before screenshots. `tools/doc.py -s WORD...` finds what is already known of it, in the documentation, the roadmap's history and the commit messages.
2. **Find the cause, not the symptom.** Follow the events to where they first go wrong: a log line, a value printed at each step, a program's own log. Then strip it down: the smallest setup that still shows it, such as a bare `qs` config, a single command or another program in place of HyprDora's. Read the program's source or documentation rather than guessing at it.
3. **Whose fault it is.** If it lies in HyprDora, fix the cause (step 5). If it lies in another program, library or driver, stop and tell the author, before writing anything:
   - whose fault it is, in which version, and how that was found (the stripped-down case);
   - what HyprDora could do about it, each option with its cost, and each named for what it is: a workaround, against the rule.

   The author decides. Without a workaround, the fault goes into `docs/known-issues.md`: what the user notices and whose fault it is. With one, it goes into `docs/workarounds.md` (its heading the name, a `<!-- watch: PACKAGE VERSION -->` line, whose fault, where, how to tell it is still needed), and the code carries `Workaround: NAME` in a comment at the workaround.
4. **When a fix needs a fix.** A change that brings a fault of its own to patch (a hold, a delay, a flag to mend what the first change did) is a sign of the wrong model. Stop; do not add the next layer. Find how the thing should work: how other desktops and the program's own project do it, what the events really are, whether the fault lies elsewhere (step 3). Bring that to the author, with a recommendation, before building on it.
5. **Fix it**, with its documentation and translations, removing what the fix stops using; a line in `CHANGELOG.md` when a user would notice, or an amended one when the fault is in something not yet released.
6. **Check it:** the reproduction of step 1 becomes a test in `tests/`, or in a test machine, which fails without the fix and passes with it (`docs/testing.md`, Automated tests). Then `make lint`, `tools/run-tests.py`, and what the fix could break around it.
7. **Review it:** as the section Review of `AGENTS.md` says: for bugs by the `review-change` skill, and for security by the `security-reviewer` agent where it applies.
8. **Hand it over** with what was tested and what was not, and wait for "commituj". The commit message says what the fault was, its cause and how it was tested.

## Code marked as a workaround

A hook names the workarounds a file holds when it is read. Before changing the code around one, do what its entry in `docs/workarounds.md` says to tell whether it is still needed, with the package's version now. If the fault is fixed, tell the author: the workaround and its entry go, in a commit of their own. If it is not, the entry's watch line takes the version checked.

## What waits for others

Before a release (the `release` skill) `python3 tools/check-upstream.py` lists the workarounds, the known issues of other programs and the roadmap's items under Waiting for others whose package Fedora now has in a newer version. Check each: the fault or the missing support, as the entry describes it, in the new version. Then update the watch line to the version checked, whatever the result, and bring what now works to the author as something that can be done.
