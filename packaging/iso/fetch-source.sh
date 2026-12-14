#!/bin/bash
# Downloads Fedora's netinstall ISO, which HyprDora's is built from, and keeps it only if its checksum is in
# Fedora's list, signed with the release's key from the installed fedora-gpg-keys package.
#
# Usage: fetch-source.sh ISO    where to put it, under Fedora's own file name
# A download cut short goes on from where it stopped.
set -euo pipefail

iso=$1
name=${iso##*/}
[[ $name =~ ^Fedora-Everything-netinst-x86_64-([0-9]+)-([0-9.]+)\.iso$ ]] ||
    { echo "$iso is missing, and its name is not one of Fedora's netinstall ISOs to download" >&2; exit 1; }
release=${BASH_REMATCH[1]}
list=Fedora-Everything-$release-${BASH_REMATCH[2]}-x86_64-CHECKSUM
folder=pub/fedora/linux/releases/$release/Everything/x86_64/iso
key=/etc/pki/rpm-gpg/RPM-GPG-KEY-fedora-$release-primary

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The list comes from Fedora's own server, the ISO from a mirror near by. Only what the signature covers is read.
curl -fsSL --proto '=https' -o "$work/list" "https://dl.fedoraproject.org/$folder/$list"
gpg --homedir "$work" --batch --quiet --dearmor --output "$work/key" "$key"
gpgv --quiet --keyring "$work/key" --output "$work/signed" "$work/list" 2>"$work/gpgv.out" ||
    { cat "$work/gpgv.out" >&2; echo "$list has no valid signature from Fedora $release" >&2; exit 1; }
sum=$(sed -n "s/^SHA256 ($name) = \([0-9a-f]\{64\}\)\$/\1/p" "$work/signed")
[ -n "$sum" ] || { echo "$list does not name $name" >&2; exit 1; }

check() { echo "$sum  $iso.part" | sha256sum --check --status -; }

mkdir -p "$(dirname "$iso")"
# A whole file left by a build stopped before the check has nothing more to download.
if [ ! -f "$iso.part" ] || ! check; then
    echo "Downloading $name"
    curl -fL --proto '=https' --progress-bar --continue-at - -o "$iso.part" "https://download.fedoraproject.org/$folder/$name"
    check || { rm "$iso.part"; echo "$name does not match Fedora's checksum, so it was removed" >&2; exit 1; }
fi
mv "$iso.part" "$iso"
