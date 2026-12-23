---
paths:
  - "tests/**"
  - "tools/test-*"
  - "tools/test-*/**"
  - "tools/test_*.py"
---

# Tests

A test does what a user would and checks what comes of it. How each kind is written and run: `docs/testing.md`, Automated tests.

- Only made-up data: passwords, keys, accounts and texts made for the test, or those of the test machine, never the author's.
- A protection is tested by what it refuses as well as by what it lets through: a wrong password, the limit on tries and its end, an action that has to ask. Where a secret is handled, the test also looks for it where it must not be left, as `leaks` in `tools/test_session.py` does in the journal and in files.
- A test does not weaken what it tests: HyprDora's code gets no way in for a test, and what a test adds to the shell stays in `tools/test-hooks/`, out of the package.
