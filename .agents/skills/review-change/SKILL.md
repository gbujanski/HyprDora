---
name: review-change
description: The review of a HyprDora change for bugs, before its commit - the built-in code-review on every file of the change, with an account of which files were read. Use whenever AGENTS.md calls for a review for bugs, instead of starting code-review by itself.
---

# Review of a change

When a review is due, and at which level, is in the section Review of `AGENTS.md`; a security review is separate from this one.

1. **List the change's files.** `tools/for-change.py` without arguments names them in its line `files:`, new and deleted ones included. Text alone (documentation, the roadmap, a skill) is not reviewed; everything else on the line is what the review has to cover. For commits already made, it is `git show --name-only --format= COMMIT...`.
2. **Run the built-in review**, `/code-review` at the level due. It goes by `git diff`, where a file git does not track yet is missing: name those files to it, and ask it to say at its end which files it read whole, which only as a diff and which not at all.
3. **Compare its answer with the list.** Count a file as read only where the answer or the review's own calls show it, never because the review came back without findings. A new file seen in no diff has to be read whole.
4. **Review what is missing**, for bugs as in step 2: run the review again on those files, or, for a few short ones, read them yourself.
5. **Close with the account**, also when nothing was found, every file of the list in one of the lines and empty lines left out:

   ```
   read whole: tools/new-check.py
   only the diff: shell/services/Weather.qml
   not read: configs/foo.conf (why)
   ```

   It is what the reviewer says it read, not a proof. A file under `not read` is told to the author when the change is handed over.
