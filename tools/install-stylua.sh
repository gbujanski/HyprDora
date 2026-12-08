#!/usr/bin/env bash
# Installs StyLua, which make lint and the format-on-edit hook use, into the folder given (~/.local/bin by
# default). It is not packaged in Fedora, so it comes from its GitHub release, pinned by checksum; a new
# version means a new version and checksum here, for CI and every computer alike.
set -euo pipefail

version=2.6.0
sha256=a485f72bbfa22e4642e77a84b5edc2611a5cab7477b34e2e709dd8f78e919895
dir=${1:-$HOME/.local/bin}

if [ "$("$dir/stylua" --version 2>/dev/null)" != "stylua $version" ]; then
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    curl -fsSL -o "$work/stylua.zip" \
        "https://github.com/JohnnyMorganz/StyLua/releases/download/v$version/stylua-linux-x86_64.zip"
    echo "$sha256  $work/stylua.zip" | sha256sum -c --quiet -
    mkdir -p "$dir"
    unzip -oq "$work/stylua.zip" -d "$dir"
    echo "StyLua $version is in $dir"
fi

# Another copy earlier on PATH would be the one make lint runs, formatting otherwise than CI.
found=$(command -v stylua || true)
if [ "$found" != "$dir/stylua" ]; then
    echo "warning: make lint runs ${found:-no stylua}, not $dir/stylua: put $dir first on PATH" >&2
fi
