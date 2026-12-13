@AGENTS.md

## For Claude

- What a script can check, a script checks: a lint rule, a hook, a tool in `tools/`, rather than reading or a rule to remember. When work shows that something repeats, was got wrong twice or is checked by eye, propose a script, hook, skill or rule for it, or a fix to one that turned out wrong.
- Each time something is done by hand or with a throwaway script (in the scratchpad, `build/` or a long command) that a later session would need again, tell the author at the latest when handing the work over: what it does, which script in `tools/` it would go into or a new one, and ask whether to add it. Look first whether a script there already does it.
- `tools/host-guard.py`, a hook, refuses commands that would act on the author's system and writes outside the repository and the scratchpad. A refusal is final: never look for another way to the same effect. Before calling an IPC function in a test, read what it does. A harmless command refused wrongly is fixed in the hook with a case in `tools/test-host-guard.py`, and the author told.
- Read command output narrowed (`tail`, `grep`, `cut`, `git log --oneline`), not whole logs; check a shell's state through IPC as text, and take a screenshot only where the look changes.
- Before a feature's commit, run `/code-review` on its diff; `/security-review` too when it touches a place `.claude/rules/security.md` lists, or how a secret is stored, shown, copied or removed.
- The review fits the change: `/code-review low` for a small fix in one place; the usual level for a larger change, and for anything that touches secrets, root, polkit or the disk.
- Whoever wrote a change does not review its security: `/security-review` goes to one independent subagent, which the author asks for here once and for all, on Opus or a stronger model. It gets the change alone (the uncommitted diff, or the change's own commits), not the whole branch, and what the change is for, not what its writer thinks of its safety.
- Small faults of one area in the roadmap, such as the hotspot's, are fixed together in one session: the code read, tested and reviewed once, each fault its own commit where they can be told apart.
- One topic per session: once it is committed, update the project's state in memory, remove from memory what is out of date or now in the repository, and remind the author to `/clear`.
- The author's own way of working and private decisions are in Claude's memory, not in the repository.
