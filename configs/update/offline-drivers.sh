#!/bin/bash
# Builds the akmods drivers for the kernel an update installed at restart, before the computer restarts into
# it, so the first start of the new kernel does not stop for a minute or two to build them.
#
# akmods' own kernel hook does nothing during an update at restart (rhbz#1518401): the build it starts in the
# background was killed by the restart that ends the update, and it cannot run inside the update's
# transaction, as it installs the driver it built as a package of its own. dnf5 is told not to restart
# (DNF_SYSTEM_UPGRADE_NO_REBOOT, in HyprDora's addition to dnf5-offline-transaction.service); after its
# transaction succeeds this builds the drivers and then restarts or powers off as the update asked. A failed
# transaction is left to dnf5's own cleanup service, which restarts.
#
# Usage: offline-drivers remember   before the transaction: keeps whether it ends in a power off
#        offline-drivers finish     after it: builds the drivers, then restarts or powers off
#        offline-drivers hide       hides akmods' messages on the boot splash
set -u
export LC_ALL=C

poweroff=/run/hyprdora/offline-poweroff
state=/usr/lib/sysimage/libdnf5/offline/offline-transaction-state.toml

# akmods shows "Building" and "Installing" on the boot splash, but never hides them, as its check for a
# message to hide is the wrong way round. A failure's message stays.
hide() {
    plymouth --ping || return 0
    local f step
    for f in /usr/src/akmods/*-kmod.latest; do
        for step in Building Installing; do
            plymouth hide-message --text="akmod: $step $f..."
        done
    done
}

case "${1:-}" in
    remember)
        # dnf5 removes its state once the transaction is done, so the choice is read before.
        install -d -m 755 /run/hyprdora
        rm -f "$poweroff"
        if [ ! -r "$state" ]; then
            echo "offline-drivers: no $state; restarting after the update" >&2
        elif grep -Eq '^\s*poweroff_after\s*=\s*true' "$state"; then
            touch "$poweroff"
        fi
        exit 0
        ;;
    finish)
        # Only for a new kernel, the default one the computer starts next. Left to itself akmods would build
        # for the running kernel too, which the start does anyway. A driver for the running kernel that the
        # update changed is still built at the start, as before.
        kernel=$(grubby --default-kernel 2>/dev/null)
        kernel=${kernel##*vmlinuz-}
        if command -v akmods >/dev/null && [ -n "$kernel" ] && [ -d "/lib/modules/$kernel" ] &&
            [ "$kernel" != "$(uname -r)" ]; then
            # The key that signs the drivers for Secure Boot, made at a start otherwise.
            systemctl start akmods-keygen.target
            # A build that hangs must not keep the computer from restarting; the start then builds it.
            timeout 20m akmods --kernels "$kernel"
            hide
        fi
        if [ -e "$poweroff" ]; then
            systemctl --no-block poweroff
        else
            systemctl --no-block reboot
        fi
        ;;
    hide) hide ;;
    *)
        echo "usage: $0 remember|finish|hide" >&2
        exit 2
        ;;
esac
