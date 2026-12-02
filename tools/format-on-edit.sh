#!/bin/bash
# Formats a file Claude Code has just written, as make lint expects: qmlformat for QML, StyLua for Lua.
# Run by the PostToolUse hook in .claude/settings.json, with the tool call as JSON on stdin; other files,
# and files outside the repository, are left alone. QT_BIN as in the Makefile.
set -u
file=$(python3 -I -c 'import json, sys; print(json.load(sys.stdin).get("tool_input", {}).get("file_path", ""))')
R=$(cd "$(dirname "$0")/.." && pwd)
case $file in
"$R"/*) ;;
*) exit 0 ;;
esac
[ -f "$file" ] || exit 0
case $file in
*.qml) "${QT_BIN:-/usr/lib64/qt6/bin}/qmlformat" -i "$file" ;;
*.lua) stylua --config-path "$R/.stylua.toml" "$file" ;;
esac
