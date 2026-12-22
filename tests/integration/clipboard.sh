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

# The session's history, which the nested one does not start, as hypr/autostart.lua does.
wl-paste --type text --watch cliphist store &
watcher=$!
sleep 1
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
kill "$watcher"
