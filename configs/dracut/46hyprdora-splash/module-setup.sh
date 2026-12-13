#!/usr/bin/bash
# The boot splash's font in the initramfs. Plymouth's own module puts the system's monospace font there, a
# variable one, which the splash can draw only in its regular weight before the disk is mounted.

font=/usr/share/fonts/hyprdora/JetBrainsMonoNerdFont-Bold.ttf

# called by dracut
check() {
    [ -e "${dracutsysrootdir-}$font" ] || return 1
    return 0
}

# called by dracut
depends() {
    echo plymouth
}

# called by dracut
install() {
    inst_simple "$font"
    ln -sf "$font" "${initdir:?}/usr/share/fonts/Plymouth-monospace.ttf"
}
