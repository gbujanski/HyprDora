# shellcheck shell=bash
# with: KEYRING=1
# with: HOOKS=notes
# A copied secret: in the clipboard as it is, kept out of its history, cleared 30 seconds later even after the
# shell's restart, and a later copy not cleared with an earlier one.

# The clipboard's text as it is, its line breaks at the end too; a bar alone when it is empty.
pasted() { wl-paste -n 2>/dev/null; echo "|"; }
history() { cliphist list | cut -f2- | paste -sd,; }
# Waits until SECONDS reaches the given one, at once if it has.
until_second() { [ "$1" -le "$SECONDS" ] || sleep $(($1 - SECONDS)); }

wl-copy plain
is "an ordinary copy goes into the history" plain history

q panel calendar notes
sleep 1
id=$(q notes make $'one\ntwo\n' true)
q notesview open "$id"
q notesview unveil
q notesview copy
first=$SECONDS
is "a copied secret is in the clipboard as it is" $'one\ntwo\n|' pasted
sleep 1
is "but not in the history" plain history

sleep 9
q notesview type second
q notesview copy
second=$SECONDS
is "a second secret takes its place" "second|" pasted
until_second $((first + 31))
is "and stays when the first one's time is up" "second|" pasted

relaunch
is "the shell's restart leaves it" "second|" pasted
until_second $((second + 31))
is "its own time up, it is cleared all the same" "|" pasted
is "and the history has none of them" plain history

# As the switch under Privacy saves it.
settings() { printf '%s\n' "$1" >"$T/config/hyprdora/settings.json"; }
history_file() { ls "$CLIPHIST_DB_PATH" 2>/dev/null || true; }
# A program that has not finished handing over its copy, which is being stored.
XDG_CONFIG_HOME=$T/config sh "$R/shell/scripts/clipboard-history.sh" store < <(printf unfinished; exec sleep 8) &
storing=$!
sleep 0.5
settings '{"clipboardHistory": false}'
is "turned off, the history is gone, its file too" "" history_file
wait "$storing"
is "and so is a copy that was still being stored" "" history_file
wl-copy unkept
sleep 1
is "a copy still pastes" "unkept|" pasted
is "but is not kept" "" history_file
settings '{"clipboardHistory": false,'
wl-copy unkept-either
sleep 1
is "nor while the settings are half written" "" history_file
settings '{"clipboardHistory": false}'
relaunch
is "nor after the shell's restart" "" history_file
settings '{}'
sleep 1
is "turned on again, what was copied before stays out" "" history_file
# Turned off and on while a copy hangs: the removal that waited for it leaves what is new.
XDG_CONFIG_HOME=$T/config sh "$R/shell/scripts/clipboard-history.sh" store < <(printf ""; exec sleep 4) &
storing=$!
sleep 0.5
settings '{"clipboardHistory": false}'
sleep 1
settings '{}'
wl-copy kept
wait "$storing"
sleep 0.5
is "what is copied from then on is kept" kept history
cliphist list | cliphist delete
relaunch
is "an entry removed does not come back with the shell's restart" "" history
