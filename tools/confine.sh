# shellcheck shell=bash
# What keeps the tests off the author's screen and home folder, for the scripts that run them to source. R is the
# repository.

# Prints the kernel's virtual screen (vkms), which no one sees, where it is the only graphics device, as in CI; fails on
# a computer with a graphics card or a screen of its own. The folders are for tools/test-confine.py.
virtual_screen() {
    local devices=${1:-/dev/dri} drivers=${2:-/sys/class/drm} name found=""
    for name in "$devices"/card* "$devices"/renderD*; do
        [ -e "$name" ] || continue
        case $(readlink -f -- "$drivers/${name##*/}") in
        */vkms/drm/card*) found=$name ;;
        *) return 1 ;;
        esac
    done
    [ -n "$found" ] && echo "$found"
}

# Puts into the array `hidden` what empties the author's home folder for bwrap, but for the repository.
hide_home() {
    # shellcheck disable=SC2034
    hidden=(--tmpfs "$HOME" --ro-bind "$R" "$R")
}
