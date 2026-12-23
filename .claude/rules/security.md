---
paths:
  - "shell/scripts/**"
  - "shell/services/**"
  - "shell/base/**"
  - "configs/**"
  - "packaging/**"
  - "kickstart/**"
  - "tools/emoji-data.py"
  - "tools/portal-protocols.sh"
---

# Where text, commands and root meet

`docs/security.md` is the threat model; this is what each change to HyprDora itself keeps, the scripts that build its package included. A change to a root helper, a polkit rule or policy, an `IpcHandler`, or code that builds a command or Lua from text gets a security review before its commit, by the `security-reviewer` agent (`.claude/agents/`).

- A command is a list of arguments. In `["sh", "-c", script, name, …]` text goes in as an argument after the script (`"$1"`), never into the script itself through `${…}`.
- Text into Lua only through `Strings.luaString`.
- A password or a token goes on standard input, never in a command's arguments (other programs see those), an environment variable, a log, IPC or a notification. The one exception is `systemd-cryptenroll`'s PIN and new passphrase, set by a root helper for its own child, which takes them no other way without a terminal.
- No `IpcHandler` function runs anything as root or returns a secret.
- A helper run as root through pkexec checks its own input: every argument against a fixed set or a strict pattern, paths it is given resolved and confined, nothing passed on to a shell.
- A polkit rule or policy grants as little as it can, to the user who is at the computer, and never without a password where Fedora asks for one. The exceptions are the time zone (decision 14) and the password at start following the account's, which the TPM checks instead (`docs/security.md`).
- Data from the network or a file is parsed, never evaluated; HTTPS only.
- A protection that is added or changed comes with a test that it refuses when it should: a wrong password, a try over the limit, an action without permission.
