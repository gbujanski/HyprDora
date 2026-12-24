@AGENTS.md

## For Claude Code

Only what concerns Claude Code alone is here; a rule for any agent goes into `AGENTS.md`.

- Read and change the repository's files with Read, Edit and Write, not with `cat`, `sed` or a heredoc: the rules in `.claude/rules/` load, and the hooks on workarounds and formatting run, only with these. Searching and `tools/doc.py` stay in the shell.
- The author asks here, once and for all, for the `security-reviewer` subagent whenever `AGENTS.md` calls for a security review. Give it the change (the uncommitted diff, or the commits) and what the change is for, not what you think of its safety.
- Once a topic is committed, update the project's state in memory, remove from memory what is out of date or now in the repository, and remind the author to `/clear`.
- The author's own way of working and private decisions are in memory, not in the repository.
