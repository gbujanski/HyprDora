# shellcheck shell=bash
# with: HOOKS=settings
# Every settings category opens with something in it, and the panel closes.

q panel settings displays
is "the action center opens" actioncenter q panel current
is "with the displays" "displays shown" q settingsmenu shown

for name in $(q settingsmenu names); do
    q panel settings "$name"
    is "the category $name" "$name shown" q settingsmenu shown
done

q panel close
is "the panel closes" "" q panel current
