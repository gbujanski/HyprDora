---
paths:
  - "tools/sandbox-guard.py"
  - "tools/edited_files.py"
  - "tools/confine.py"
  - "tools/confine.sh"
  - "tools/headless-session.sh"
  - "tools/nested-test.sh"
  - "tools/vm.sh"
  - "tools/run-tests.py"
  - "tools/format-on-edit.sh"
  - "tools/workaround-guard.py"
  - ".claude/settings.json"
  - ".codex/**"
---

# What keeps tests and agents off the author's system

These files stand between a test or a coding agent and the computer it runs on. A change here answers one question: can an ordinary fault in a test, or an agent's mistake, reach the real system, such as its account, keyring, session, network or files outside the repository? It must not.

- The measure is a mistake, not an attack: this is the development environment, and nobody who uses HyprDora runs it. An attack made up against it, such as one that has to win a race, is no finding.
- What is refused rightly today stays refused; `tools/test-sandbox-guard.py` and `tools/test-confine.py` get a case for each change.
