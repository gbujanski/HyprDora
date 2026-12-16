#!/bin/bash
# Updates Flatpaks, downloads system updates, installs firmware from LVFS and restarts into Fedora's offline
# update, which installs the packages before the system starts and then restarts or powers off. fwupd leaves
# most firmware for the computer to install at that start. The shell's update screen shows the progress.
#
# Usage: offline-update start|start-firmware reboot|poweroff
#   Run as root through pkexec by the shell. Starts the download as a system service, so it does not depend
#   on the shell or the session, and passes the shell's stdin to it. With one password at start on, firmware
#   that may change what the disk's TPM measures at start, Secure Boot's keys and revocations and firmware the
#   computer installs at start, waits for a later update, unless the user was warned of it and chose to
#   install it: start-firmware, its own polkit action, which always asks for the password. Its service then
#   prints "firmware" on stdout and reads a line from stdin: the releases the warning named, as ID=VERSION
#   with fwupd's device id, separated by spaces. Where the TPM can be bound to the next start's PCR 7
#   (boot-unlock), it prints "password" and reads {"password": ...} as JSON, the account's, typed in the
#   polkit prompt; otherwise it prints "no password", and the start asks for the recovery key, as the
#   warning said.
# Usage: offline-update run reboot|poweroff [firmware]
#   The service itself. Sleep and the lid switch are held off while it runs. Progress goes to $status as
#   JSON: { mode, state, done, total, bytes, totalBytes, firmwareWaiting, firmwareHeld, message }, with state
#   one of preparing, downloading, restarting or failed; firmwareWaiting counts firmware left for a later
#   update as it needs AC power, firmwareHeld firmware left as the user was not warned of it. After a
#   failure it reads one command from stdin: "retry" tries again, "quit" or the end of input gives up and
#   leaves the system as it was.
set -u

mode=${2:-}
case "$mode" in
    reboot | poweroff) ;;
    *)
        echo "usage: $0 start|start-firmware|run reboot|poweroff" >&2
        exit 2
        ;;
esac
firmwareChosen=${3:-}

export LC_ALL=C
status=/run/hyprdora/offline-update.json

case "${1:-}" in
    start | start-firmware)
        chosen=()
        [ "$1" = start-firmware ] && chosen=(firmware)
        # A second start while one runs fails here, as the unit name is taken.
        exec systemd-run --quiet --wait --pipe --collect --unit=hyprdora-offline-update \
            --description="HyprDora update download" "$0" run "$mode" "${chosen[@]}"
        ;;
    run) [[ $firmwareChosen == "" || $firmwareChosen == firmware ]] || exit 2 ;;
    *)
        echo "usage: $0 start|start-firmware|run reboot|poweroff" >&2
        exit 2
        ;;
esac

if [ -z "${HYPRDORA_INHIBITED:-}" ]; then
    export HYPRDORA_INHIBITED=1
    exec systemd-inhibit --what=sleep:handle-lid-switch --who=HyprDora --why="Downloading updates" \
        --mode=block "$0" run "$mode" "$firmwareChosen"
fi

# A background download still running would hold dnf's lock; what it has downloaded so far is kept and used.
systemctl stop hyprdora-update-download.service 2>/dev/null

state=preparing done=0 total=0 bytes=0 totalBytes=0 firmwareWaiting=0 firmwareHeld=0 message=""
# Decided once, kept for every attempt: firmware-updates's options for what the TPM measures, the account's
# password while the TPM can be bound ahead, and whether that has been decided.
tpmOptions=() unlock="" decided=""

# Writes the progress for the shell, replacing the file in one step so it never reads half of it.
write_status() {
    local text=${message//\\/\\\\}
    text=${text//\"/\\\"}
    install -d -m 755 /run/hyprdora
    printf '{"mode":"%s","state":"%s","done":%d,"total":%d,"bytes":%d,"totalBytes":%d,"firmwareWaiting":%d,"firmwareHeld":%d,"message":"%s"}\n' \
        "$mode" "$state" "$done" "$total" "$bytes" "$totalBytes" "$firmwareWaiting" "$firmwareHeld" "$text" >"$status.new"
    chmod 644 "$status.new"
    mv -f "$status.new" "$status"
}

# Prints a size such as 15 MiB, 685.2 MB or 12 kB in bytes. Flatpak puts a no-break space before the unit,
# so everything but letters is dropped from it.
to_bytes() {
    awk -v s="$1" 'BEGIN {
        if (!match(s, /[0-9.]+/)) { print 0; exit }
        n = substr(s, RSTART, RLENGTH); u = substr(s, RSTART + RLENGTH); gsub(/[^A-Za-z]/, "", u)
        p = index("KMGT", toupper(substr(u, 1, 1)))
        printf "%d\n", n * ((u ~ /i/) ? 1024 : 1000) ^ p
    }'
}

# Says a line to the shell. In a subshell, so a shell no longer reading cannot end the update with SIGPIPE.
say() {
    (printf '%s\n' "$1") 2>/dev/null || true
}

# Decides what of the firmware that the TPM measures may install. With one password at start off, all of it;
# otherwise only the devices the user was warned of and chose, with the password to bind the TPM ahead of the
# restart when that can be worked out. Nothing is written yet.
decide_tpm() {
    local line result release releases=()
    decided=yes
    result=$(/usr/libexec/hyprdora/boot-unlock firmware-ready </dev/null)
    if [[ $result == *'"off"'* ]]; then
        [ "$firmwareChosen" = firmware ] && say "no password"
        return
    fi
    tpmOptions=(--hold-tpm)
    [ "$firmwareChosen" = firmware ] || return
    say firmware
    read -r -t 60 -a releases || return
    for release in "${releases[@]}"; do
        # The version is only compared with fwupd's own, so any text but "=" will do.
        if [[ $release =~ ^[0-9a-f]{40}=[^=]{1,128}$ ]]; then
            tpmOptions+=(--allow "$release")
        else
            echo "firmware held, as its release was not read: $release" >&2
        fi
    done
    if [[ $result != *'"done"'* ]]; then
        say "no password"
        echo "no binding ahead of the restart: $result" >&2
        return
    fi
    say password
    read -r -t 60 line || return
    result=$(/usr/libexec/hyprdora/boot-unlock firmware-check <<<"$line")
    if [[ $result == *'"done"'* ]]; then
        unlock=$line
    else
        echo "no binding ahead of the restart: $result" >&2
    fi
}

# Binds the TPM to the next start's PCR 7 once fwupd has written Secure Boot's variables. Should that fail,
# the next start asks for the recovery key, as the warning said.
bind_ahead() {
    local result
    result=$(/usr/libexec/hyprdora/boot-unlock firmware-bind <<<"$unlock")
    unlock=""
    [[ $result == *'"result": "done"'* ]] || echo "no binding ahead of the restart: $(tail -n 1 <<<"$result")" >&2
}

finish() {
    rm -f "$status" "$status.new"
}
trap finish EXIT

attempt() {
    state=preparing done=0 total=0 bytes=0 totalBytes=0 firmwareWaiting=0 firmwareHeld=0 message=""
    write_status
    # Tells the shell the file is there to follow.
    say started
    [ -n "$decided" ] || decide_tpm

    # Everything is counted before anything downloads, so the totals on the screen stay put and match the
    # update panel. Flatpaks count as one item each, with the sizes Flathub lists; they often download less,
    # as only the changes come down. One the background download has pulled (update-download) needs none.
    local apps=0 appBytes=0 size commit line pulled errors
    pulled=$(cat /var/lib/hyprdora/flatpak-pulled 2>/dev/null)
    while IFS=$'\t' read -r _ size commit; do
        apps=$((apps + 1))
        [ -n "$commit" ] && grep -qxF "$commit" <<<"$pulled" || appBytes=$((appBytes + $(to_bytes "$size")))
    done < <(flatpak remote-ls --system --updates --columns=application,download-size,commit 2>/dev/null)
    total=$apps totalBytes=$appBytes
    # The system's packages, as dnf would download them now; ones downloaded earlier are not counted.
    while IFS= read -r line; do
        if [[ $line =~ ^\ *(Installing|Upgrading|Downgrading|Reinstalling):\ +([0-9]+)\ packages? ]]; then
            total=$((total + BASH_REMATCH[2]))
        elif [[ $line =~ Need\ to\ download\ ([0-9.]+\ ?[KMGT]?i?B) ]]; then
            totalBytes=$((totalBytes + $(to_bytes "${BASH_REMATCH[1]}")))
        fi
    done < <(dnf5 upgrade --assumeno --refresh 2>&1)
    # Firmware from LVFS, one item per device. On battery, firmware that needs AC power is left for a later
    # update, as fwupd would refuse it.
    local options=("${tpmOptions[@]}") firmware=0 firmwareBytes=0 keys=-
    systemd-ac-power || options+=(--battery)
    # What the shell listed may be older than this refresh: firmware the warning did not name waits.
    fwupdmgr refresh --assume-yes >/dev/null 2>&1
    read -r firmware firmwareBytes keys firmwareWaiting firmwareHeld < <(/usr/libexec/hyprdora/firmware-updates "${options[@]}")
    total=$((total + ${firmware:-0})) totalBytes=$((totalBytes + ${firmwareBytes:-0}))
    write_status

    if [ "$apps" -gt 0 ]; then
        state=downloading
        write_status
        if ! errors=$(flatpak update --system -y --noninteractive 2>&1 >/dev/null); then
            message=$(tail -n 1 <<<"$errors")
            return 1
        fi
        done=$apps bytes=$appBytes
        write_status
    fi

    # A transaction left from an earlier attempt would be installed instead of the current updates.
    dnf5 offline clean >/dev/null 2>&1

    local downloading=0 last="" problem=""
    while IFS= read -r line; do
        last=$line
        [[ ${line,,} =~ error|failed ]] && problem=$line
        if [[ $line == "Downloading Packages:"* ]]; then
            downloading=1 state=downloading
        elif [ "$downloading" = 1 ] && [[ $line =~ 100%\ \|.*\|\ +([0-9.]+\ [KMGT]?i?B)\ \| ]]; then
            done=$((done + 1))
            bytes=$((bytes + $(to_bytes "${BASH_REMATCH[1]}")))
        else
            continue
        fi
        write_status
    done < <(dnf5 upgrade --offline -y 2>&1; echo "HYPRDORA-EXIT $?")

    if [ "$last" != "HYPRDORA-EXIT 0" ]; then
        message=${problem:-"dnf5: ${last#HYPRDORA-EXIT }"}
        return 1
    fi

    # Last, so powering off while the packages download leaves the firmware as it was. fwupd downloads each
    # release, writes Secure Boot's variables at once and leaves the rest for the computer to install at the
    # next start; 2 means nothing was left to do. A device that fails does not stop the update: what fwupd
    # wrote for the others takes effect at this restart, and the failed one stays in the update list.
    if [ "${firmware:-0}" -gt 0 ]; then
        local result device
        state=downloading
        write_status
        while IFS= read -r device; do
            result=0
            errors=$(fwupdmgr update "$device" --assume-yes --no-reboot-check --no-unreported-check \
                --no-metadata-check 2>&1 </dev/null) || result=$?
            if [ "$result" -ne 0 ] && [ "$result" -ne 2 ]; then
                echo "firmware update of $device failed ($result): $(tail -n 1 <<<"$errors")" >&2
            fi
        done < <(/usr/libexec/hyprdora/firmware-updates "${options[@]}" --ids)
        # Once: after a failed restart, a retry finds them written.
        [ "$keys" = yes ] && [ -n "$unlock" ] && bind_ahead
    fi
    # Packages already downloaded earlier are not listed, so the count may stop short of the total.
    done=$total bytes=$totalBytes state=restarting
    write_status

    # Without packages to update there is no offline transaction, so the system just restarts or powers off.
    if dnf5 offline status 2>/dev/null | grep -qi 'no offline transaction'; then
        errors=$(systemctl "$mode" 2>&1) && return 0
    else
        local option=()
        [ "$mode" = poweroff ] && option=(--poweroff)
        errors=$(dnf5 offline reboot -y "${option[@]}" 2>&1) && return 0
    fi
    message=$(tail -n 1 <<<"$errors")
    return 1
}

while ! attempt; do
    state=failed
    write_status
    read -r command || command=quit
    [ "$command" = retry ] || exit 1
done
# The system is going down; the status stays for the screen until then.
trap - EXIT
