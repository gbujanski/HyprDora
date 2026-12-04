#!/bin/bash
# Writes the portal's bindings for Wayland protocols pywayland does not carry, from their XML in
# configs/portal/protocols, into DIR/wlr_layer_shell_unstable_v1 (DIR being hyprdora_portal/protocol).
# The scanner resolves the core and xdg-shell interfaces they refer to from wayland-devel and
# wayland-protocols-devel; only the new protocol's bindings are kept.
# Usage: tools/portal-protocols.sh DIR
set -euo pipefail
[ -n "${1:-}" ] || { sed -n '6p' "$0"; exit 2; }
R=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 -m pywayland.scanner -o "$work" -i /usr/share/wayland/wayland.xml \
    /usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml \
    "$R/configs/portal/protocols/wlr-layer-shell-unstable-v1.xml"
mkdir -p "$1"
rm -rf "$1/wlr_layer_shell_unstable_v1"
cp -r "$work/wlr_layer_shell_unstable_v1" "$1/"
find "$1/wlr_layer_shell_unstable_v1" -name __pycache__ -prune -exec rm -rf {} +
