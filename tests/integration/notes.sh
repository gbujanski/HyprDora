# shellcheck shell=bash
# with: KEYRING=1
# with: HOOKS=notes
# Secret notes: the text in the test's keyring alone, its draft beside it until saved or discarded, what the
# keyring refuses kept in memory rather than lost or saved over the secret, and nothing left behind.

# The keyring's text of a note of this database, or of its draft.
kept() { secret-tool lookup application hyprdora notes-db "$db" "$1" "$2" || echo "(none)"; }
texts() { printf '%s | %s\n' "$(kept note "$1")" "$(kept note-draft "$1")"; }
view() { q notesview state | jq -c "$1"; }
note() { q notes list | jq -c ".[] | select(.id == $1) | [.title, .body, .draft, .secret]"; }

q panel calendar notes
sleep 1
id=$(q notes make "pin 1234" true)
sleep 1
db=$(secret-tool search --all application hyprdora 2>&1 | sed -n 's/^attribute.notes-db = //p')
is "a secret note's text is in the keyring" "pin 1234 | (none)" texts "$id"
is "and in the database neither as its title nor its body" '["","",null,true]' note "$id"
is "nor in the keyring item's label" "label = HyprDora: note" \
    sh -c "secret-tool search --all application hyprdora 2>&1 | grep '^label'"

q notesview open "$id"
is "it opens hidden" '[false,""]' view '[.revealed, .text]'
q notesview unveil
is "shown, it is read from the keyring" '[true,"pin 1234",false]' view '[.revealed, .text, .dirty]'
q notesview type "pin 5678"
q notesview hide
is "hidden with a change, the change becomes its draft" "pin 1234 | pin 5678" texts "$id"
is "which the database marks with the title alone" '["","","",true]' note "$id"
q notesview unveil
is "shown again, it is the draft" '[true,"pin 5678",true]' view '[.revealed, .text, .dirty]'
q notesview save
is "saved, the note leaves for the list" -1 view .open
is "the draft becomes the secret" "pin 5678 | (none)" texts "$id"
is "and the database has no draft" '["","",null,true]' note "$id"

q notesview open "$id"
q notesview unveil
q notesview type "pin 0000"
q notesview hide
is "a second draft" "pin 5678 | pin 0000" texts "$id"
q notesview discard
is "discarded, it goes from the keyring" "pin 5678 | (none)" texts "$id"
is "and from the database" '["","",null,true]' note "$id"

q notesview open "$id"
q notesview unveil
q notesview type "pin 9"
keyring refuse note
q notesview save
is "a save the keyring refuses stays open with its text" '[1,true,"pin 9",false]' view '[.open, .failed, .text, .saving]'
is "the secret stays as it was" "pin 5678 | (none)" texts "$id"
is "the text is held in memory" '{"'"$id"'":"pin 9"}' q notes held
q notesview save
is "the next save takes it" -1 view .open
is "into the keyring" "pin 9 | (none)" texts "$id"
is "and lets go of it" "{}" q notes held

q notesview open "$id"
q notesview unveil
q notesview type "pin 77"
keyring refuse draft
q notesview hide
is "a draft the keyring refuses is held in memory" '{"'"$id"'":"pin 77"}' q notes held
is "the keyring keeps the secret alone" "pin 9 | (none)" texts "$id"
q notesview unveil
is "shown again, the held draft comes back" '[true,"pin 77"]' view '[.revealed, .text]'
q notesview hide
is "hidden, the keyring takes it now" "pin 9 | pin 77" texts "$id"
is "and the memory lets go of it" "{}" q notes held
q notesview back
is "leaving with a draft asks about it" true view .confirming
q notesview discard
is "discarded, the draft goes" "pin 9 | (none)" texts "$id"

q notesview open "$id"
q notesview unveil
q notesview type "pin 42"
q notesview hide
is "a draft before a restart" "pin 9 | pin 42" texts "$id"
q panel close
# Items the database does not back: another note's text and draft, left over from work cut short, and a
# note of another database, as a test's, with the same id.
printf orphan | secret-tool store --label=left application hyprdora notes-db "$db" note 99
printf orphan | secret-tool store --label=left application hyprdora notes-db "$db" note-draft 99
printf other | secret-tool store --label=other application hyprdora notes-db elsewhere note "$id"
is "items left over" "orphan | orphan" texts 99
relaunch
# The service starts with the notes.
q panel calendar notes
is "the items left over go at the start" "(none) | (none)" texts 99
is "another database's item stays" other secret-tool lookup application hyprdora notes-db elsewhere note "$id"
is "the note keeps its secret and draft" "pin 9 | pin 42" texts "$id"
q notesview open "$id"
q notesview unveil
is "shown after the restart, it is the draft" '[true,"pin 42",true]' view '[.revealed, .text, .dirty]'
q notesview hide

q notes ordinary "$id" "now plain"
is "made ordinary, its text goes back to the database" '["now plain","now plain",null,false]' note "$id"
is "and the keyring's text and draft go" "(none) | (none)" texts "$id"

second=$(q notes make "key abc" true)
is "a second secret" "key abc | (none)" texts "$second"
q notes remove "$second"
is "deleted, it goes from the keyring" "(none) | (none)" texts "$second"
is "and from the database" "" note "$second"
