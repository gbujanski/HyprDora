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

## New topics from the author

New topics, one or a list, go into `docs/roadmap.md` first; nothing is built or fixed yet, and the `fix` and `feature` skills start only when an item's turn comes. The exception is a topic the author asks to have done now.

1. **Check each topic** against the whole roadmap, `docs/decisions/`, `docs/known-issues.md`, `docs/workarounds.md`, `CHANGELOG.md`, `git log --grep=<word>` and memory. One already in the roadmap is not added again; what the author's words add to it amends the item.
2. **Ask before adding** a topic that is already done, was knowingly postponed or rejected, or breaks a rule of the project: say which, where it is written and why, and ask what to do with it. Ask too when it is unclear what a topic means, rather than guess. The other topics do not wait for the answer.
3. **Group** related topics, the items already in the roadmap included, into one item where they touch the same code or are tested together; not where one would only hold up the other. No topic is lost in a group: each stays named in it.
4. **Order everything anew**, old items and new: what the author puts first goes to the top, in the order given, marked *the author's order*; an item so marked from an earlier list keeps its place unless the author says otherwise, and where two such orders collide, ask. The rest is Claude's to order: security and loss of data, then faults in what is used daily, then what other items depend on, then features by use against effort. What is not worth doing soon goes under Later, what another program holds up under Waiting for others.
5. **Write an item so that a later session understands it** without this conversation: what is wrong or wanted, where, and what the author said of it. One that needs the author's choice is marked *the author's decision*.
6. **Report** the new order briefly: what was added, grouped, moved and why, and what waits for an answer. The roadmap's change is a commit of its own, when the author asks.

Topics sent during other work are written down the same way, without interrupting that work. A fault Claude comes across itself is reported to the author, not added on its own.
