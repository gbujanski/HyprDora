#!/bin/bash
# Formats the file an agent has just written, as make lint expects: qmlformat for QML, StyLua for Lua.
# Run by the PostToolUse hook in .claude/settings.json, with the tool call as JSON on stdin; other files, and files
# outside the repository, are left alone. QT_BIN as in the Makefile.
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
file=$(python3 -I -c 'import json, sys; print(json.load(sys.stdin)["tool_input"]["file_path"])') || exit 1
case $file in
"$R"/*.qml) "${QT_BIN:-/usr/lib64/qt6/bin}/qmlformat" -i "$file" ;;
"$R"/*.lua) stylua --config-path "$R/.stylua.toml" "$file" ;;
esac
