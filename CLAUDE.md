@AGENTS.md

## For Claude

- What a script can check, a script checks: a lint rule, a hook, a tool in `tools/`, rather than reading or a rule to remember. When work shows that something repeats, was got wrong twice or is checked by eye, propose a script, hook, skill or rule for it, or a fix to one that turned out wrong.
- Read command output narrowed (`tail`, `grep`, `cut`, `git log --oneline`), not whole logs; check a shell's state through IPC as text, and take a screenshot only where the look changes.
- Before a feature's commit, run `/code-review` on its diff; `/security-review` too when it touches a place `.claude/rules/security.md` lists.
- One topic per session: once it is committed, update the project's state in memory, remove from memory what is out of date or now in the repository, and remind the author to `/clear`.
- The author's own way of working and private decisions are in Claude's memory, not in the repository.
