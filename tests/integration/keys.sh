# shellcheck shell=bash
# The author's home folder, with their keys, passwords and logins, is not in a nested session, but for the repository.
for name in .ssh .gnupg .local/share/keyrings .claude .claude.json .codex .docker .pki .config/gh .config/google-chrome; do
    is "$name is hidden" "" find "$HOME" -path "$R" -prune -o -path "$HOME/$name" -print
done
is "the repository can be read" "$R/AGENTS.md" ls "$R/AGENTS.md"
