---
name: vm-test
description: Test HyprDora as a whole system in a virtual machine with tools/vm.sh - installing, starting, updating, the login and lock screen, disk encryption and the TPM, polkit and PAM, Wi-Fi, sound, devices. Use for what a nested session cannot show, and before handing over a change to packaging/, kickstart/ or configs/.
---

# Testing in a test machine

`tools/vm.sh KIND COMMAND` runs a whole system in QEMU, which cannot reach the author's. A nested session (the `nested-test` skill) is enough for the shell's look and logic; a machine is for what needs a system bus, root, a network, a device, a package or a restart.

| KIND | What it is | For |
|---|---|---|
| `copr` | a minimal Fedora, HyprDora from COPR | packages, updates, an existing system |
| `iso` | installed from HyprDora's ISO | the installer, the first login, what only the ISO sets |
| `enc` | as `iso`, on an encrypted disk with Secure Boot and a TPM | one password at start, recovery keys, firmware |

## The usual order

```bash
tools/vm.sh iso backups           # what copies there are; the machine may be installed already
tools/vm.sh iso backup before     # turned off, before a test that could break it
tools/vm.sh iso start             # returns once it answers
make rpm && tools/vm.sh iso packages   # the repository's version in it
tools/vm.sh iso root journalctl -b -p err -n 20
tools/vm.sh iso script tester SCRATCHPAD/look.sh   # or root; arguments may follow
tools/vm.sh iso ipc panel open wifi
tools/vm.sh iso shot wifi
tools/vm.sh iso stop
tools/vm.sh iso restore before
```

The header of `tools/vm.sh` lists every command: `grep -A4 '^#  *update-record' tools/vm.sh`. Use them rather than SSH, waiting loops or copies by hand. There are stand-ins for hardware (`wifi`, `cards`, `light`, `dock`), recordings of a start or an update (`record`, `update-record`) and an older revocation list for a real firmware update (`old-dbx`).

## Rules

- **More than one command goes into a script** in the scratchpad, started with `script`: a line with `;`, `|` or `&&`, even inside quotes, stays in your sandbox and never reaches the machine.
- **A command to `tools/vm.sh` stands alone**, without a redirect either: with `> FILE` it stays in your sandbox too, and the machine never starts, with no clear message.
- **What runs where:** the shell's calendar helper runs from `/usr/libexec/hyprdora`, not from `/usr/share/hyprdora/configs`, so that is the copy to break when a test has to fail. The login screen takes no `wtype`: type there with `mon sendkey`, the login name first.
- **A copy is not overwritten by mistake:** look at `backups` first and give a new one a name of its own. A copy the author keeps stays as it is.
- **Leave the machine as it was:** put back, and turned off.
- **Memory:** it takes a quarter of the computer's, at least 2.5 GB. On a computer with 8 GB ask the author to close the browser first. Its disk stays in `build/vm`, never in `/tmp`, which is in memory.
- **A long test** is announced with how long it takes, and runs in the background, as a command by itself without a redirect. A test below keeps its own log, `.log/NAME.log`, anew at each run: every step and what it printed, with the time. Read it there, and copy it to `.tmp/` before another run when it is still needed. A step that prints nothing for 15 minutes is noted as stuck and goes on; no time limit ends the machine, as its state then is what has to be looked at. Its end wakes you, so the turn may end meanwhile; "stuck" does not, so look into the log now and then, and on "stuck" at the machine: `shot`, the journal, the service. A new test of the machine gets the log from `copied` and `vm` in `tools/test_vm.py`.

## Tests that are there

Each lists its scenarios in its header; after a small change run those it touches.

| After a change to | Run |
|---|---|
| `configs/boot-unlock/` | `tools/test-boot-unlock.py`, in `enc` |
| firmware updates and the TPM, `configs/update/` | `tools/test-firmware-binding.py`, in `enc`, after `make rpm`; about 4 minutes a scenario |
| the lock screen, its marker, `configs/pam/`, the administrator prompt and `configs/polkit/` | `tools/test-lock.py`, in `enc` with one password at start turned on, after `make rpm`; about 9 minutes |
| changing the password, the form in the user's settings, `configs/pam/`, `configs/sddm/`, the keyring | `tools/test-password.py`, in `enc` with one password at start turned on, after `make rpm`; about 10 minutes |
| what is saved and read at start: settings, the sound, the time zone, shortcuts, notes, the clipboard's history | `tools/test-restart.py`, in `enc` with one password at start turned on, after `make rpm`; about 6 minutes |
| how the shell takes or passes on a password or key: Wi-Fi, the hotspot, VPN, drives, online accounts, the recovery key, the lock screen, the administrator prompt | `tools/test-secrets.py`, in `enc` with one password at start turned on, after `make rpm`; about 7 minutes |
| `shell/scripts/nm-connect.py` | `tools/test-hotspot.py`, in `enc`, or in any that runs; under a minute |
