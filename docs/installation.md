# Installation

For those who install HyprDora: as packages on an existing Fedora 44, or a whole system from an ISO you build. What it puts where is in [system files](system-files.md), what to set afterwards in [configuration](configuration.md).

## On an existing Fedora

```bash
sudo dnf copr enable gbujanski/hyprdora
sudo dnf install hyprdora-repos
sudo dnf install hyprdora
```

`hyprdora-repos` enables the COPR repositories of Hyprland and the cursor theme, and `dnf` pulls in all dependencies from them. On a minimal Fedora this brings the firmware for Wi-Fi, sound, graphics and cameras too, about 340 MB, as recommended packages: with `install_weak_deps=False` in `dnf`'s configuration they are left out, and `sudo dnf group install hardware-support` adds them. To start the desktop at boot:

```bash
sudo systemctl enable sddm
sudo systemctl set-default graphical.target
```

Then choose the **HyprDora** session on the login screen.

The system stays Fedora. To name it HyprDora, as the ISO does ([decision 9](decisions/0009-own-release-identity.md)), swap Fedora's release and logo packages for HyprDora's:

```bash
sudo dnf install --allowerasing hyprdora-release hyprdora-logos
```

## From an ISO

`make deps-iso` installs what building needs. The first build downloads the [Fedora Everything netinstall ISO](https://fedoraproject.org/misc/#everything), about 1.2 GB, into `build/iso/source` and checks it against Fedora's signed checksum. `mkksiso` rewrites the EFI boot image, so `make iso` asks for `sudo`.

```bash
make iso
```

The result is `build/iso/hyprdora-<version>.iso`. Its packages from outside Fedora are those of the day it was built; HyprDora's COPR repository is added during setup, and the first update brings them current. The installer needs a network connection and asks only for the language, keyboard, disk layout and user account. It never wipes a disk on its own. Everything else is set up automatically, and the log is in `/root/hyprdora-setup.log`.

The ISO is for your own use. It carries packages from Fedora, RPM Fusion and other vendors under their own licenses, so passing it on makes you responsible for meeting them; see [THIRD-PARTY.md](../THIRD-PARTY.md).

Snapshots and the subvolumes kept out of them need a Btrfs root and are skipped on other file systems. Recovery is described in [recovery.md](recovery.md).

The installer also limits wrong passwords: ten in a row lock the account for five minutes. A system installed from packages has no such limit unless it is turned on as described in [security](security.md).

Encrypting the disk is chosen in the installer, and only there: a running system cannot be encrypted in place, so a disk left unencrypted needs the system installed again to be encrypted. On an encrypted disk with a TPM 2.0, one password at start can then be turned on in the settings, under User: the account's password opens the disk, logs in and opens the keyring (see [security](security.md#one-password-at-start)).

## What the packages are

Each release is built in the COPR project [gbujanski/hyprdora](https://copr.fedorainfracloud.org/coprs/gbujanski/hyprdora/). To build them from the repository, see [development](development.md#packages).

| Package | Contents |
|---|---|
| `hyprdora` | the shell, default configs, and every program the desktop needs, as dependencies |
| `hyprdora-repos` | the two COPR repositories that hold Hyprland and the cursor theme |
| `hyprdora-release` | the system's name and version, HyprDora 44, in place of `fedora-release`; numbered after Fedora's release |
| `hyprdora-logos` | HyprDora's logo where programs look for the distribution's, in place of `fedora-logos` |

Applications beyond the base, such as a browser, VS Code, Docker, ONLYOFFICE and the full codecs, are chosen on the welcome screen at the first session, followed by the default applications among those installed and chosen, or later under Applications in the settings. Each is installed from its maker's repository, added only then, with signatures checked against keys pinned in `/usr/share/hyprdora/keys`.

## First login

The first session prepares the home directory: user folders and their bookmarks in the file manager; the shell uses the keyboard layout chosen in the installer until others are chosen in the settings. Existing files are left alone. If a step fails, the step runs again at the next login. Then the welcome screen offers applications to install.

The git identity is not set, because this step has no way to ask for it.
