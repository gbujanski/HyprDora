# shellcheck shell=bash
# with: HOOKS=updates
# The screen of an update at restart offers powering off while it prepares and downloads, not while firmware installs.

is "no update, no screen" "none" q updatescreen state
for step in "preparing true" "downloading true" "firmwareFailed false" "firmware false" "restarting false"; do
    read -r phase offered <<<"$step"
    q updatescreen follow "$phase"
    is "powering off while $phase" "$phase $offered" q updatescreen state
    sleep 1
    grim "$T/shots/$phase.png"
done
q updatescreen follow ""
is "the screen goes with the update" "none" q updatescreen state
