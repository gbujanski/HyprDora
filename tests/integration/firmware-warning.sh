# shellcheck shell=bash
# with: HOOKS=firmware
# A new recovery key made from the firmware warning; when the old one could not be removed, a notification says so,
# during Do Not Disturb too, and stays after the window.

# In place of pkexec and the helper it would run as root: it answers as boot-unlock does, by the password given.
mkdir -p "$T/bin"
cat >"$T/bin/pkexec" <<'HELPER'
#!/bin/bash
read -r request
case $request in
*wrong*) echo '{"result": "wrong", "field": "password"}' ;;
*leftover*) printf '%s\n' '{"recoveryKey": "aaaa-bbbb-cccc-dddd"}' '{"leftover": true}' '{"result": "done"}' ;;
*) printf '%s\n' '{"recoveryKey": "aaaa-bbbb-cccc-dddd"}' '{"result": "done"}' ;;
esac
HELPER
chmod +x "$T/bin/pkexec"
relaunch PATH="$T/bin:$PATH"

wrong=$(q firmwaretest translated user.passwordWrong)
leftover=$(q firmwaretest translated bootUnlock.leftover.title)
advice=$(q firmwaretest translated bootUnlock.leftover.newKey)
# The titles and texts of the notifications on the screen.
popups() {
    q notifications describe | jq -r --slurpfile saved "$T/state/hyprdora/notifications.json" \
        '.popups[] as $id | $saved[0][] | select(.key | endswith("-\($id)")) | .summary, .body'
}

make_key() {
    q firmwarewarning press updates.firmwareWarning.newKey
    is "the form opens" "form" q firmwarewarning state
    sleep 0.5
    W "$1"
    W -k Return
}

q notifications setDnd true
# Makes the history file, which is not there before the first notification.
q notifications clear
q firmwaretest warn
is "the warning shows" "choice" q firmwarewarning state
make_key wrong
is "a wrong password is said" "form | $wrong" q firmwarewarning state
q firmwarewarning press common.cancel
is "back to the choice" "choice" q firmwarewarning state

make_key fine
is "the new key shows" "key" q firmwarewarning state
sleep 1
is "nothing is said when the old key is gone" "" popups
q firmwarewarning press bootUnlock.saved
is "back to the choice with the key saved" "choice" q firmwarewarning state
q firmwaretest close
is "the warning closes" "" q firmwaretest waiting

q firmwaretest warn
is "the warning shows again" "choice" q firmwarewarning state
make_key leftover
is "the new key shows, the old one left" "key" q firmwarewarning state
is "a notification says that the old key is left" "$leftover"$'\n'"$advice" popups
sleep 0.5
grim "$T/shots/leftover.png"
q firmwaretest close
is "the warning closes, the key not saved" "" q firmwaretest waiting
is "the notification stays" "$leftover"$'\n'"$advice" popups
