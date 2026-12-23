# shellcheck shell=bash
# with: HOOKS=launcher
# What the launcher finds, and which row Enter runs: the first for a new text, the same one when files come later.

selected() { q launcherlist selected; }
# The selected row's number alone, where the rows depend on the applications installed.
place() { selected | cut -d/ -f1; }
# Opened again while it still fades out, it keeps its text.
gone() { is "the launcher is gone from the screen" closed selected; }
clear_text() { W -M ctrl -k a -m ctrl -k BackSpace; }

touch -d "3 days ago" "$HOME/zqplan.txt"
touch -d "2 days ago" "$HOME/zqplan-b.txt"
touch -d "1 day ago" "$HOME/my-zqplan.txt"

q panel launcher apps
is "the files are found" 3 q launchertest files
is "the first row is selected" 0 place
is "a command alone after >" command q launchertest rows ">ls"
is "nothing after > alone" "" q launchertest rows ">"
is "a sum is calculated" calc q launchertest rows "2*(3+4)"
is "an unknown word goes to the web" web q launchertest rows zqnothing

W zqplan
is "a text selects its best and newest file" "0/4 file $HOME/zqplan-b.txt" selected
W -k Down
is "Down goes to the next" "1/4 file $HOME/zqplan.txt" selected
W -k Down
is "a name that only contains the text comes later" "2/4 file $HOME/my-zqplan.txt" selected
W -k Up
is "Up goes back" "1/4 file $HOME/zqplan.txt" selected

touch "$HOME/zqplan-c.txt"
q launchertest load
is "a file found later leaves the same row selected" "2/5 file $HOME/zqplan.txt" selected

W -- -c
is "a longer text selects the first row again" "0/2 file $HOME/zqplan-c.txt" selected
W -k Down
is "the web search is last" "1/2 web " selected
clear_text
is "clearing the text selects the first row" 0 place
W -k Up
is "Up stays on the first row" 0 place

W zqplan-b
is "the file is found" "0/2 file $HOME/zqplan-b.txt" selected
W -k Return
is "Enter opens the selected file" "open $HOME/zqplan-b.txt" opened
is "and closes the launcher" "" q panel current
gone

q panel launcher apps
is "it opens again with no text left" 0 place
W zqplan-b
is "the file is found again" "0/2 file $HOME/zqplan-b.txt" selected
W -M ctrl -k Return -m ctrl
is "Ctrl+Enter shows it in its folder" "show file://$HOME/zqplan-b.txt" opened
is "and closes the launcher too" "" q panel current
gone

q panel launcher apps
is "the launcher opens for a sum" 0 place
W "2*(3+4)"
is "the sum is the first row" "0/1 calc " selected
W -k Return
is "Enter copies the result" 14 wl-paste -n
is "which goes into the clipboard's history" 14 sh -c 'cliphist list | cut -f2-'

for text in "zq first" "zq second" "other"; do printf %s "$text" | cliphist store; done
clip() { cliphist list | grep -F "$1"; }
q panel launcher clipboard
is "the clipboard shows the newest first" "0/4 clip $(clip other)" selected
W zq
is "the clipboard's newest match is selected" "0/2 clip $(clip "zq second")" selected
W -k Down
is "then the older" "1/2 clip $(clip "zq first")" selected
W -M shift -k Delete -m shift
is "Shift+Delete removes it, and the one left is selected" "0/1 clip $(clip "zq second")" selected
is "from the history as well" "" sh -c 'cliphist list | grep "zq first" || true'
W -k Return
is "Enter copies the entry" "zq second" wl-paste -n
