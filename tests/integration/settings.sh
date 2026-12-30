# shellcheck shell=bash
# with: HOOKS=settings
# with: SETTINGS=tests/integration/settings.json
# Every settings category opens with something in it, from IPC, the menu and the search, as wide as it needs,
# and the panel closes.

q panel settings displays
is "the action center opens" actioncenter q panel current
is "with the displays" "displays shown" q settingsmenu shown

wide=""
for name in $(q settingsmenu names); do
    q panel settings "$name"
    is "the category $name" "$name shown" q settingsmenu shown
    [[ $(q settingsmenu width) == menu ]] || wide+="$name $(q settingsmenu width), "
done
is "the wide ones" "displays panel, printers panel, automations panel, shortcuts panel, accounts panel, about panel, " \
    printf '%s' "$wide"

q settingsmenu press "Sound"
is "a click in the menu" "sound shown" q settingsmenu shown
is "at the usual width" menu q settingsmenu width
q settingsmenu press "Display"
is "a click on a wide one" "displays shown" q settingsmenu shown
is "as wide as a panel" panel q settingsmenu width

W "touchpad on"
W -k Return
is "Enter opens the first result, a setting of another category" "pointer shown" q settingsmenu shown
is "at its width" menu q settingsmenu width
W -M ctrl -k a -m ctrl
W "automatic brightness"
is "the search finds a setting" "Automatic brightness" q settingsmenu rows
q settingsmenu press "Automatic brightness"
is "a click on a result" "displays shown" q settingsmenu shown
is "as wide as from the menu" panel q settingsmenu width

q panel close
is "the panel closes" "" q panel current
