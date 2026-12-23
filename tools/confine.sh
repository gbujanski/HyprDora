# shellcheck shell=bash
# What keeps tools/nested-test.sh and tools/vm.sh off the author's files and keys, for them to source. Coding agents run
# both outside their own sandbox, so neither trusts the paths and numbers it is given. R is the repository.

# Stops unless the paths, any links in them followed, are in the repository or /tmp, or are the shell's settings.
need_ours() {
    local path real
    for path in "$@"; do
        real=$(realpath -e -- "$path") || exit 2
        case $real in
        "$(realpath "$R")" | "$(realpath "$R")"/* | /tmp/* | "$HOME/.config/hyprdora/settings.json") ;;
        *) echo "$path is outside the repository and /tmp" >&2; exit 2 ;;
        esac
    done
}

# Stops when a result folder, FOLDER in the repository, would lead out of it through a link.
need_no_link() {
    [ "$(realpath -m -- "$R/$1")" = "$(realpath "$R")/$1" ] || { echo "$1 leads elsewhere through a link" >&2; exit 2; }
}

# Stops unless the variables named, where set, are whole numbers: bash runs commands in what it calculates with.
need_numbers() {
    local name
    for name in "$@"; do
        [[ "${!name:-1}" =~ ^[1-9][0-9]{0,6}$ ]] || { echo "$name takes a whole number" >&2; exit 2; }
    done
}

# Stops unless the text is one public key: sed, which writes it into the kickstart, runs commands that it finds there.
need_key() {
    [[ "$1" =~ ^ssh-ed25519\ [A-Za-z0-9+/=]+(\ [A-Za-z0-9._@-]+)?$ ]] || { echo "the machines' public key is none" >&2; exit 2; }
}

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
