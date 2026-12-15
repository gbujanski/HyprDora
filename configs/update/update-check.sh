#!/bin/bash
# Looks for updates now, when asked to in the shell, even while updates are paused or on a metered
# network: refreshes the package cache and the firmware metadata, then starts the background download, which
# keeps to the pause and the network's limits itself. Run as root through pkexec; polkit lets the active user do it without a
# password, as it changes nothing on the system.
set -u
export LC_ALL=C

dnf5 makecache --refresh --quiet || exit 1
# LVFS's metadata even when less than a day old; a failure leaves the firmware list as it was.
fwupdmgr refresh --force --assume-yes >/dev/null 2>&1
systemctl start --no-block hyprdora-update-download.service
