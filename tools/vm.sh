#!/bin/bash
# Test machines in QEMU, each with its disk and logs in build/vm/KIND.
# Usage: tools/vm.sh KIND COMMAND [ARGS]
#   KIND     copr  a minimal Fedora from the netinst ISO in build/iso/source, to install HyprDora from COPR on
#            iso   HyprDora from the newest build/iso/hyprdora-*.iso (make iso), or ISO=file
#            enc   as iso, on an encrypted disk (passphrase tester-disk), with Secure Boot and a TPM 2.0
#   COMMAND  install       installs without questions: user tester, password tester, SSH with the test key
#            start [TEXT]  boots it in the background, types the PIN, the disk's passphrase or the recovery key
#                          where asked for, and returns once SSH answers; TEXT goes in place of the last two
#            stop          turns it off and waits until it is; one that does not answer is cut off
#            reboot [TEXT] restarts it, as start does
#            restarting CMD [TEXT]  runs CMD in it as root, which restarts it, as an update at restart does,
#                          and waits for the start as reboot does
#            run           boots it, SSH forwarded from 127.0.0.1 (copr 2226, iso 2225, enc 2224)
#            bare          boots it without a network card, SSH over vsock; `mon device_add …` adds one
#                          with USB=1 and run or bare, `mon device_add usb-host,vendorid=0x…,productid=0x…,id=NAME`
#                          passes a USB device of the host through and `mon device_del NAME` gives it back
#            ssh [CMD]     a command in it as tester, or a shell
#            root [CMD]    a command in it as root, or the script on standard input
#            script tester|root FILE [ARG…]  runs a script of this computer in it, with bash or what its first line
#                          names, and ends with its exit status; for more than one command, as an agent's line
#                          with `;`, `|` or `&&`, even in quotes, does not leave the agent's sandbox
#            push FILE…    copies files or folders into its /var/tmp
#            packages      installs the packages of the last make rpm in it, as make install does here
#            wifi [RADIOS] adds virtual Wi-Fi cards, 1 at first, until it restarts, for a hotspot or, with 2, one
#                          card joining the other; `wifi off` takes them and their driver's package out
#            cards         adds two sound cards with a microphone each, Dummy and Loopback, until it restarts, as it
#                          has none of its own
#            light [log]   adds a microphone mute key's light, platform::micmute, until it restarts, held by the kernel's
#                          audio-micmute trigger as on a laptop; `light log` prints each change of it, with its
#                          time in seconds since the start
#            dock in|out   plugs in a USB hub with a keyboard, a mouse and a tablet, which leaves once and comes again, or
#                          takes them all out
#            heard [SECONDS]  prints each sound the shell starts in SECONDS, 30 at first, with the time since the
#                          start; it needs `cards`, as a sound without an output never ends
#            log           what its last boot wrote to the console, readable
#            old-dbx       takes its Secure Boot revocation list back to the version before, as fwupd tells them
#                          apart, turned off, so fwupd offers the newer again, for an update that changes PCR 7
#            backup [NAME] copies it, turned off: the disk, the firmware's variables, the TPM and the passwords
#            restore [NAME] puts that copy back; what was there is lost
#            backups       lists its copies, each with when it was made; it changes nothing
#            ipc ARGS      the shell's IPC, as in `ipc panel open sound`
#            exec CMD      a command started in its Hyprland session
#            mon CMD       a command to QEMU's monitor, such as `info status` or `savevm before`
#            keys [TEXT]   types TEXT and Enter on its serial console, such as the disk passphrase at boot;
#                          without TEXT it asks for it unseen, for a secret typed by the author in a terminal
#            shot NAME     its screen as build/vm/KIND/shots/NAME.png; with GL=1, taken in the session
#            record [SECONDS [TEXT…]]  restarts it as a computer without a serial console starts, with the splash,
#                          and records its screen for SECONDS, 40 at first, or until the last TEXT: every frame that differs in
#                          build/vm/KIND/shots/record, their middles side by side in shots/record.png. With enc
#                          the disk's password is typed on its keyboard, or each TEXT in turn, 6 s apart, such
#                          as a wrong one first; the last has to open the disk
#            update-record [SECONDS]  readies its pending updates for the update at restart and records that
#                          restart as record does, 60 s at first; shots/update.png shows at most 16 frames of
#                          the start that installs them, up to the restart after it
#            splash MODE [COMMAND…]  draws the boot splash in the running system, in plymouthd's MODE, such as boot
#                          or updates, sends it each plymouth COMMAND, such as 'system-update --progress=45',
#                          and takes shots/splash.png; it ends the session and returns to the login screen
#            click X Y     a left click at X Y
# A test that changes the account's password writes the new one to build/vm/KIND/password, the disk's
# to build/vm/KIND/disk-password, and a recovery key to build/vm/KIND/recovery-key, where root and start read them.
# While the password typed at start, the TPM's PIN, is not the account's, it goes to build/vm/KIND/start-password.
# A command for the machine goes nowhere else: it is refused unless the machine runs and answers as another system than
# this computer. QEMU runs in a sandbox (bwrap) where it can write to build/vm/KIND alone and sees no device of the
# computer, but for USB=1, which is the author's; the network is the computer's, which the machine reaches as 10.0.2.2.
# GL=1 with start, run or bare gives it a GPU through the host's (virgl). QEMU runs under a hard memory limit,
# so the host stops it rather than freezing the desktop; the disk lives in build/, never in tmpfs.
# It gets a quarter of the computer's memory, at least 2.5 GB, and half its processors; MEMORY=MB and CPUS=N
# with start, run, bare or install choose others.
set -u
[ -n "${1:-}" ] && [ -n "${2:-}" ] || { sed -n '2,3p' "$0"; exit 2; }
KIND=$1 COMMAND=$2
shift 2
R=$(cd "$(dirname "$0")/.." && pwd)
W=$R/build/vm/$KIND
# shellcheck source=tools/confine.sh
. "$R/tools/confine.sh"
KEY=$R/build/vm/id_ed25519
case "$KIND" in
copr) PORT=2226 CID=3 ;;
iso) PORT=2225 CID=4 ;;
enc) PORT=2224 CID=5 ;;
*) echo "unknown kind: $KIND" >&2; exit 2 ;;
esac
need_numbers MEMORY CPUS
# What is written to the machine's folder stays there.
need_no_link "build/vm/$KIND"
need_no_link build/vm/id_ed25519
need_no_link build/vm/id_ed25519.pub
mkdir -p "$W"
[ -z "$(find "$W" -type l -print -quit)" ] || { echo "$W holds a link, which could lead out of it" >&2; exit 1; }

need() {
    command -v "$1" >/dev/null || { echo "$1 is missing: sudo dnf install $2" >&2; exit 1; }
}

# One command to the QEMU monitor, its answer printed.
monitor() {
    python3 -I - "$W/monitor.sock" "$1" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
time.sleep(0.2)
s.recv(4096)
s.sendall((sys.argv[2] + "\n").encode())
time.sleep(0.8)
print(s.recv(65536).decode(errors="replace").split("\n", 1)[-1].replace("(qemu)", "").strip())
s.close()
PY
}

# SSH to the machine. Only `guest` and boot_id use it.
connect() {
    local target=(-p "$PORT" tester@127.0.0.1)
    [ "$(cat "$W/mode" 2>/dev/null)" = bare ] && target=("tester@vsock/$CID")
    ssh -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
        -o ServerAliveInterval=30 -o ConnectTimeout=5 "${target[@]}" -- "$@"
}

# A command in the machine, its standard input passed on, and only there: the machine has to run, and what answers on
# its port to have booted apart from this computer.
proven=""
guest() {
    local id
    if [ -z "$proven" ]; then
        running || { echo "$KIND is off" >&2; return 1; }
        id=$(boot_id)
        [ -n "$id" ] || { echo "$KIND does not answer" >&2; return 1; }
        [ "$id" != "$(cat /proc/sys/kernel/random/boot_id)" ] || { echo "this is not $KIND but the computer itself" >&2; return 1; }
        proven=yes
    fi
    connect "$@"
}

running() {
    pgrep -f -- "^[^ ]*qemu-system-x86_64 .*-name hyprdora-$KIND " >/dev/null
}

# A name for a file or folder in build/vm/KIND, which no path can lead out of.
need_name() {
    [[ "$1" =~ ^[A-Za-z0-9_-][A-Za-z0-9._-]*$ ]] || { echo "a name takes letters, digits and . _ -" >&2; exit 2; }
}

need_off() {
    ! running || { echo "$KIND is running: tools/vm.sh $KIND stop" >&2; exit 1; }
}

# A test's password from build/vm/KIND, or the one the install set.
secret() {
    if [ -s "$W/$1" ]; then printf '%s\n' "$(<"$W/$1")"; else echo "$2"; fi
}

# The TPM's PIN: the account's password, unless a test keeps another one for the start.
start_password() {
    secret start-password "$(secret password tester)"
}

# In the machine: keeps the script on standard input in the file $f, so its commands cannot read the rest of it, and
# puts into `run` what starts it, bash unless its first line names another program.
# shellcheck disable=SC2016
KEEP='f=$(mktemp) && cat >"$f" && chmod 700 "$f" || exit 1
    run=(bash "$f"); [ "$(head -c 2 "$f" | tr -d "\0")" != "#!" ] || run=("$f")'

# The script on standard input, run as USER, tester or root, with the arguments after it.
# shellcheck disable=SC2016
run_script() {
    local user=$1
    shift
    if [ "$user" = root ]; then
        { secret password tester; cat; } | guest "IFS= read -r pw; set -- ${*@Q}; $KEEP"'
            printf "%s\n" "$pw" | sudo -k -S -p "" "${run[@]}" "$@"; rc=$?; rm -f "$f"; exit $rc'
    else
        guest "set -- ${*@Q}; $KEEP"'
            "${run[@]}" "$@"; rc=$?; rm -f "$f"; exit $rc'
    fi
}

as_root() {
    run_script root
}

push() {
    local file
    need_ours "$@"
    for file in "$@"; do
        tar -C "$(dirname "$file")" -cf - -- "$(basename "$file")" | guest 'tar -C /var/tmp -xf -' || return 1
    done
}

# Text and Enter on the serial console.
type_keys() {
    python3 -I - "$W/serial.sock" "$@" <<'PY'
import getpass, socket, sys, time
text = sys.argv[2] if len(sys.argv) > 2 else getpass.getpass("text for the serial console: ")
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
# One character at a time: sent at once, some are lost before the console reads them.
for c in text + "\r":
    s.sendall(c.encode())
    time.sleep(0.1)
s.close()
PY
}

# The boot console without escape codes, the lines redrawn at each typed character cut to the last.
console() {
    sed -E 's/\x1b\][^\x07\x1b]*(\x07|\x1b\\)//g; s/\x1b\[[0-9;?!]*[A-Za-z]//g; s/\r+$//; s/.*\r//' "$W/run.log" | grep -a -v -E '^\s*$|Job .* running'
}

boot_id() {
    connect cat /proc/sys/kernel/random/boot_id 2>/dev/null </dev/null
}

# Waits for a boot to end in SSH, answering the disk's questions on the way: the PIN, and the passphrase
# or recovery key, which follows it when the TPM refuses. Each once a start: an update at restart starts twice.
#   $1 the size of run.log before this boot, $2 the boot id before it, $3 the passphrase or recovery key, if not the usual one
wait_up() {
    local asked="" question id starts=0 now end=$((SECONDS + 240))
    while [ $SECONDS -lt $end ]; do
        running || { echo "$KIND stopped: see $W/run.out" >&2; return 1; }
        now=$(tail -c "+$(($1 + 1))" "$W/run.log" 2>/dev/null | grep -a -c -E "reboot: (Restarting system|machine restart)")
        [ "$now" = "$starts" ] || { starts=$now; asked=""; }
        for question in "LUKS2 token PIN" passphrase "recovery key"; do
            [[ "$asked" != *"$question"* ]] || continue
            tail -c "+$(($1 + 1))" "$W/run.log" 2>/dev/null | awk -v n="$starts" '/reboot: (Restarting system|machine restart)/ { seen++; next } seen >= n' |
                grep -a -c "Please enter $question" | grep -q -v '^0$' || continue
            asked="$asked${asked:+, }$question"
            case "$question" in
            passphrase) type_keys "${3:-$(secret disk-password tester-disk)}" ;;
            "recovery key") type_keys "${3:-$(secret recovery-key "")}" ;;
            *) type_keys "$(start_password)" ;;
            esac
        done
        id=$(boot_id)
        [ -n "$id" ] && [ "$id" != "$2" ] && { echo "$KIND is up"; return 0; }
        sleep 1
    done
    echo "$KIND does not answer${asked:+; it asked for: $asked}. The end of its console:" >&2
    console | tail -5 | cut -c1-200 >&2
    return 1
}

# Starts it in the background, as run does.
boot() {
    rm -f "$W/run.log"
    setsid nohup "$R/tools/vm.sh" "$KIND" run >"$W/run.out" 2>&1 </dev/null &
    for _ in $(seq 1 20); do running && break; sleep 0.5; done
}

wait_off() {
    local end=$((SECONDS + $1))
    while running; do
        [ $SECONDS -lt $end ] || return 1
        sleep 1
    done
}

# What makes up a machine, for a copy of it.
PARTS=(disk.qcow2 vars.qcow2 tpm password start-password disk-password recovery-key)

# The guest's session: its runtime folder and Hyprland instance, for commands run over SSH; expanded there.
# shellcheck disable=SC2016
SESSION='export XDG_RUNTIME_DIR=/run/user/$(id -u); export HYPRLAND_INSTANCE_SIGNATURE=$(ls "$XDG_RUNTIME_DIR/hypr" | head -1)'

source_iso() {
    if [ "$KIND" = copr ]; then
        find "$R/build/iso/source" -name 'Fedora-Everything-netinst-x86_64-*.iso' 2>/dev/null | sort | tail -1
    else
        echo "${ISO:-$(find "$R/build/iso" -maxdepth 1 -name 'hyprdora-*.iso' -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -1 | cut -d' ' -f2-)}"
    fi
}

# The kickstart: the copr one from tools/, or HyprDora's own with its questions answered.
kickstart() {
    local key
    need_ours "$R/tools/vm-copr.ks" "$R/kickstart/hyprdora.ks"
    key=$(cat "$KEY.pub")
    need_key "$key"
    if [ "$KIND" = copr ]; then
        sed "s|@SSHKEY@|$key|" "$R/tools/vm-copr.ks"
        return
    fi
    local disk="autopart --type=btrfs"
    [ "$KIND" = enc ] && disk="$disk --encrypted --luks-version=luks2 --passphrase=tester-disk"
    awk -v disk="$disk" -v key="$key" '
        $0 == "graphical" {
            print "text"; print "poweroff"
            print "lang pl_PL.UTF-8"; print "keyboard --vckeymap=pl2 --xlayouts=pl"
            print "timezone Europe/Warsaw --utc"
            print "zerombr"; print "clearpart --all --initlabel"; print disk
            print "rootpw --lock"
            print "user --name=tester --password=tester --plaintext --groups=wheel"
            print "sshkey --username=tester \"" key "\""
            print "services --enabled=sshd"
            next
        }
        { print }' "$R/kickstart/hyprdora.ks"
}

firmware=/usr/share/edk2/ovmf/OVMF_CODE_4M.qcow2 vars=/usr/share/edk2/ovmf/OVMF_VARS_4M.qcow2
machine=q35
if [ "$KIND" = enc ]; then
    firmware=/usr/share/edk2/ovmf/OVMF_CODE_4M.secboot.qcow2 vars=/usr/share/edk2/ovmf/OVMF_VARS_4M.secboot.qcow2
    machine=q35,smm=on
fi

# A quarter of the computer's memory and half its processors, but no less than the installer needs.
MEMORY=${MEMORY:-$(awk '/^MemTotal:/ { m = int($2 / 4096); print m < 2560 ? 2560 : m }' /proc/meminfo)}
CPUS=${CPUS:-$(($(nproc) < 4 ? 2 : $(nproc) / 2))}

qemu() {
    need qemu-system-x86_64 qemu-kvm
    need bwrap bubblewrap
    [ -e "$W/disk.qcow2" ] || qemu-img create -q -f qcow2 "$W/disk.qcow2" 40G
    [ -e "$W/vars.qcow2" ] || cp "$vars" "$W/vars.qcow2"
    local args=(-name "hyprdora-$KIND" -machine "$machine" -enable-kvm -cpu host -smp "$CPUS" -m "$MEMORY"
        -drive "if=pflash,format=qcow2,readonly=on,file=$firmware"
        -drive "if=pflash,format=qcow2,file=$W/vars.qcow2"
        -drive "file=$W/disk.qcow2,if=virtio,cache=unsafe"
        -monitor "unix:$W/monitor.sock,server,nowait" -device "qemu-xhci,id=usb")
    if [ "$KIND" = enc ]; then
        need swtpm swtpm-tools
        mkdir -p "$W/tpm"
        pkill -f "swtpm socket --tpmstate dir=$W/tpm" 2>/dev/null
        swtpm socket --tpmstate dir="$W/tpm" --ctrl type=unixio,path="$W/tpm/sock" --tpm2 --daemon
        for _ in $(seq 1 20); do [ -S "$W/tpm/sock" ] && break; sleep 0.2; done
        args+=(-global "driver=cfi.pflash01,property=secure,value=on"
            -chardev "socket,id=chrtpm,path=$W/tpm/sock" -tpmdev "emulator,id=tpm0,chardev=chrtpm"
            -device "tpm-tis,tpmdev=tpm0")
    fi
    if [ -n "${GL:-}" ]; then
        args+=(-vga none -device virtio-vga-gl -display egl-headless)
    else
        args+=(-display none -vga virtio)
    fi
    # QEMU writes to the machine's folder alone, and reaches neither the session's sockets nor the devices: its
    # monitor could otherwise write files, run commands and take a device over.
    local sandbox=(--ro-bind / / --dev /dev --dev-bind /dev/kvm /dev/kvm
        --dev-bind-try /dev/vhost-vsock /dev/vhost-vsock --proc /proc --tmpfs /run --tmpfs /tmp --clearenv --setenv PATH /usr/bin
        --ro-bind-try /run/systemd/resolve/stub-resolv.conf /run/systemd/resolve/stub-resolv.conf --unshare-pid --unshare-ipc --die-with-parent)
    local hidden
    hide_home
    sandbox+=("${hidden[@]}" --bind "$W" "$W")
    [ -z "${GL:-}" ] || sandbox+=(--dev-bind /dev/dri /dev/dri)
    [ -z "${iso:-}" ] || sandbox+=(--ro-bind "$iso" "$iso")
    [ -z "${USB:-}" ] || sandbox+=(--dev-bind /dev/bus/usb /dev/bus/usb --ro-bind /run/udev /run/udev)
    systemd-run --user --scope --quiet -p MemoryMax="$((MEMORY + 512))M" -p MemorySwapMax=0 \
        bwrap "${sandbox[@]}" qemu-system-x86_64 -sandbox on,obsolete=deny,elevateprivileges=deny,spawn=deny "${args[@]}" "$@"
    echo "qemu exit: $?"
}

case "$COMMAND" in
install)
    iso=$(realpath -e -- "$(source_iso)" 2>/dev/null)
    [ -f "$iso" ] || { echo "no ISO for $KIND: see the header" >&2; exit 1; }
    # The machine can read the whole file, so it has to be an ISO and not, through ISO or a link, a file of the author's.
    [ "$(dd if="$iso" bs=1 skip=32769 count=5 status=none | tr -d '\0')" = CD001 ] || { echo "$iso is not an ISO" >&2; exit 1; }
    need xorriso xorriso
    [ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N "" -C hyprdora-vm -f "$KEY"
    need_off
    rm -f "$W/disk.qcow2" "$W/vars.qcow2" "$W/password" "$W/start-password" "$W/disk-password" "$W/recovery-key"
    rm -rf "$W/tpm" "$W/serve"
    mkdir -p "$W/serve"
    kickstart >"$W/serve/ks.cfg"
    xorriso -osirrox on -indev "$iso" -extract /images/pxeboot/vmlinuz "$W/vmlinuz" \
        -extract /images/pxeboot/initrd.img "$W/initrd.img" 2>/dev/null
    label=$(blkid -o value -s LABEL "$iso")
    # Not from the folder itself, where Python would load a module an agent put there.
    python3 -I -m http.server 8089 --bind 127.0.0.1 --directory "$W/serve" >"$W/http.log" 2>&1 &
    http=$!
    echo "installing, about 10 to 20 minutes; progress in $W/install.log"
    qemu -cdrom "$iso" -kernel "$W/vmlinuz" -initrd "$W/initrd.img" \
        -append "inst.stage2=hd:LABEL=$label inst.ks=http://10.0.2.2:8089/ks.cfg inst.text console=ttyS0,115200" \
        -netdev user,id=n0 -device virtio-net-pci,netdev=n0 -serial "file:$W/install.log"
    kill "$http" ;;
old-dbx)
    need_off
    need virt-fw-vars python3-virt-firmware
    raw=$W/vars.raw
    # In a sandbox, as an image can name any other file as a part of it.
    need bwrap bubblewrap
    hide_home
    bwrap --ro-bind / / --dev /dev --proc /proc --unshare-all "${hidden[@]}" --bind "$W" "$W" \
        qemu-img convert -O raw "$W/vars.qcow2" "$raw" || exit 1
    virt-fw-vars --input "$raw" --output-json "$W/vars.json" >/dev/null 2>&1
    python3 -I - "$W/vars.json" <(zcat /usr/share/fwupd/quirks.d/builtin.quirk.gz) <<'PY' || { rm -f "$raw" "$W/vars.json"; exit 1; }
import json, re, struct, sys
path = sys.argv[1]
# fwupd tells the list's version by its last hash, which its quirks name for each version.
marks = dict(re.findall(r"\[UEFI\\CSUM_([0-9A-F]{64})\]\nVersionRaw = (\d+)", open(sys.argv[2]).read()))
store = json.load(open(path))
dbx = next(v for v in store["variables"] if v["name"] == "dbx")
data = bytearray.fromhex(dbx["data"])
# EFI_SIGNATURE_LISTs: type GUID, list size, header size, signature size, then the signatures, each an owner
# GUID and the hash. An update appends to the last or adds a list, so the newest are at the end.
entries = []
offset = 0
while offset < len(data):
    size, header, each = struct.unpack_from("<III", data, offset + 16)
    for at in range(offset + 28 + header, offset + size, each):
        entries.append((offset, at + each, marks.get(data[at + 16 : at + each].hex().upper())))
    offset += size
if not entries or entries[-1][2] is None:
    sys.exit("fwupd does not know this list's version")
older = [entry for entry in entries if entry[2] and entry[2] < entries[-1][2]]
if not older:
    sys.exit("no older version to go back to")
# Everything after the older version's last hash goes: the rest of its list and any list after it.
start, end, _ = older[-1]
del data[end:]
struct.pack_into("<I", data, start + 16, end - start)
dbx["data"] = data.hex()
json.dump(store, open(path, "w"))
print(f"dbx: {entries[-1][2]} back to {older[-1][2]}")
PY
    virt-fw-vars --input "$raw" --set-json "$W/vars.json" --output "$raw.new" >/dev/null 2>&1
    qemu-img convert -O qcow2 "$raw.new" "$W/vars.qcow2"
    rm -f "$raw" "$raw.new" "$W/vars.json" ;;
start)
    need_off
    boot
    wait_up 0 "" "$@" ;;
stop)
    running || { echo "$KIND is off"; exit 0; }
    # The command's own result says nothing: the connection may end before it does.
    if [ -n "$(boot_id)" ]; then
        as_root <<<"systemctl poweroff" >/dev/null 2>&1
        wait_off 90
    fi
    if running; then
        echo "$KIND does not turn off by itself: cut off" >&2
        monitor quit >/dev/null 2>&1
        wait_off 10 || exit 1
    fi
    echo "$KIND is off" ;;
reboot)
    id=$(boot_id)
    [ -n "$id" ] || { echo "$KIND does not answer" >&2; exit 1; }
    size=$(stat -c %s "$W/run.log")
    as_root <<<"systemctl reboot" >/dev/null 2>&1
    wait_up "$size" "$id" "$@" ;;
restarting)
    [ $# -ge 1 ] || { echo "restarting takes the command that restarts it" >&2; exit 2; }
    id=$(boot_id)
    [ -n "$id" ] || { echo "$KIND does not answer" >&2; exit 1; }
    size=$(stat -c %s "$W/run.log")
    as_root <<<"$1" >/dev/null 2>&1
    shift
    wait_up "$size" "$id" "$@" ;;
run)
    need_off
    echo run >"$W/mode"
    qemu -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:$PORT-:22" -device virtio-net-pci,netdev=n0 \
        -chardev "socket,id=ser0,path=$W/serial.sock,server=on,wait=off,logfile=$W/run.log" \
        -serial chardev:ser0 ;;
bare)
    # The guest's systemd-ssh-generator listens on vsock; the root port takes a card added later.
    need_off
    echo bare >"$W/mode"
    qemu -nic none -device "vhost-vsock-pci,guest-cid=$CID" -device pcie-root-port,id=rp1,chassis=1 \
        -chardev "socket,id=ser0,path=$W/serial.sock,server=on,wait=off,logfile=$W/run.log" \
        -serial chardev:ser0 ;;
ssh) guest "$@" ;;
root) if [ $# -gt 0 ]; then as_root <<<"$*"; else as_root; fi ;;
script)
    user=${1:-} file=${2:-}
    [[ "$user" =~ ^(tester|root)$ ]] && [ -n "$file" ] || { echo "script takes tester or root, then a file" >&2; exit 2; }
    need_ours "$file"
    [ -f "$file" ] || { echo "$file is not a file" >&2; exit 2; }
    shift 2
    run_script "$user" "$@" <"$file" ;;
push) push "$@" ;;
packages)
    rpms=("$R"/build/rpm/RPMS/noarch/hyprdora*.rpm)
    [ -f "${rpms[0]}" ] || { echo "no packages: make rpm" >&2; exit 1; }
    guest 'rm -f /var/tmp/hyprdora*.rpm' && push "${rpms[@]}" || exit 1
    # hyprdora-release and -logos replace Fedora's, so they are updated only where installed.
    as_root <<'SH' || exit 1
cd /var/tmp || exit 1
set -- ./hyprdora-[0-9]*.rpm
for p in hyprdora-repos hyprdora-logos hyprdora-release; do
    rpm -q --quiet "$p" && set -- "$@" ./"$p"-[0-9]*.rpm
done
out=$(dnf install -y -q "$@" 2>&1) || { printf '%s\n' "$out"; exit 1; }
rpm -q hyprdora
SH
    guest "$SESSION; systemctl --user daemon-reload; systemctl --user try-restart hyprdora-shell.service hyprdora-portal.service" ;;
wifi)
    radios=${1:-1}
    [[ "$radios" =~ ^([1-9]|off)$ ]] || { echo "wifi takes 1 to 9 cards, or off" >&2; exit 2; }
    # Fedora keeps the driver apart from the kernel's other modules; it has to match the running kernel.
    as_root <<SH
modprobe -r mac80211_hwsim 2>/dev/null
package=kernel-modules-internal-\$(uname -r)
if [ "$radios" = off ]; then
    ! rpm -q --quiet "\$package" || dnf remove -y -q "\$package" >/dev/null
    exit
fi
if ! rpm -q --quiet "\$package"; then
    out=\$(dnf install -y -q "\$package" 2>&1) || { printf '%s\n' "\$out"; exit 1; }
fi
modprobe mac80211_hwsim radios=$radios || exit 1
sleep 3
LC_ALL=C nmcli -t -f DEVICE,TYPE,STATE device | grep ':wifi:'
SH
    ;;
cards)
    as_root <<'SH' ;;
modprobe -a snd-dummy snd-aloop || exit 1
cat /proc/asound/cards
SH
light)
    case "${1:-}" in
    log) guest 'cat /run/test-light.log' ;;
    "") as_root <<'SH' ;;
systemctl stop test-light 2>/dev/null
modprobe -a uleds snd_ctl_led || exit 1
cat >/run/test-light.py <<'PY'
import os, struct, time
light = os.open("/dev/uleds", os.O_RDWR)
os.write(light, struct.pack("64si", b"platform::micmute", 1))
with open("/run/test-light.log", "w", buffering=1) as log:
    while True:
        level = struct.unpack("i", os.read(light, 4))[0]
        log.write(f"{time.monotonic():.2f} {level}\n")
PY
systemd-run -q --collect --unit=test-light python3 -I /run/test-light.py || exit 1
light=/sys/class/leds/platform::micmute
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -e "$light" ] && break; sleep 0.2; done
echo audio-micmute >"$light/trigger" || exit 1
grep -o '\[[^]]*\]' "$light/trigger"
SH
    *) echo "light takes nothing, or log" >&2; exit 2 ;;
    esac ;;
dock)
    running || { echo "$KIND is off" >&2; exit 1; }
    case "${1:-}" in
    in)
        for step in "device_add usb-hub,id=dock,bus=usb.0,port=1" "device_add usb-kbd,id=dock1,bus=usb.0,port=1.1" \
            "device_add usb-mouse,id=dock2,bus=usb.0,port=1.2" "device_add usb-tablet,id=dock3,bus=usb.0,port=1.3" \
            "device_del dock3" "device_add usb-tablet,id=dock4,bus=usb.0,port=1.4"; do
            monitor "$step" | grep "^Error" && exit 1
        done ;;
    out) monitor "device_del dock" | grep "^Error" && exit 1 ;;
    *) echo "dock takes in or out" >&2; exit 2 ;;
    esac
    exit 0 ;;
heard)
    [[ "${1:-30}" =~ ^[0-9]{1,4}$ ]] || { echo "heard takes seconds" >&2; exit 2; }
    guest "bash -s ${1:-30}" <<'SH' ;;
declare -A seen
end=$((SECONDS + $1))
while [ $SECONDS -lt $end ]; do
    for p in $(pgrep -x pw-play); do
        [ -z "${seen[$p]:-}" ] || continue
        sound=$(tr '\0' '\n' 2>/dev/null <"/proc/$p/cmdline" | grep -o '[^/]*\.oga$') || continue
        seen[$p]=1
        echo "$(cut -d' ' -f1 /proc/uptime) ${sound%.oga}"
    done
    sleep 0.03
done
SH
log) console ;;
backups)
    for copy in "$W"/backup/*/; do
        [ ! -f "$copy/disk.qcow2" ] || printf '%-16s %s\n' "$(basename "$copy")" "$(date -r "$copy/disk.qcow2" '+%F %R')"
    done ;;
backup | restore)
    need_off
    need_name "${1:-default}"
    copy=$W/backup/${1:-default}
    from=$W to=$copy
    [ "$COMMAND" = restore ] && from=$copy to=$W
    [ -f "$from/disk.qcow2" ] || { echo "no machine in $from" >&2; exit 1; }
    # All of it is copied before anything is replaced, so a full disk or Ctrl+C loses neither copy.
    rm -rf "$to/new"
    mkdir -p "$to/new"
    for part in "${PARTS[@]}"; do
        [ ! -e "$from/$part" ] || cp -a --reflink=auto "$from/$part" "$to/new/" || { rm -rf "$to/new"; exit 1; }
    done
    for part in "${PARTS[@]}"; do
        rm -rf "${to:?}/$part"
        [ ! -e "$to/new/$part" ] || mv "$to/new/$part" "$to/" || exit 1
    done
    rmdir "$to/new"
    echo "$COMMAND: $copy" ;;
ipc) guest "$SESSION; qs ipc --pid \$(pgrep -x hyprdora-shell) call $*" ;;
exec) guest "$SESSION; hyprctl dispatch 'hl.dsp.exec_cmd(\"$*\")'" ;;
mon) monitor "$*" ;;
keys)
    # The installer keeps the serial console on the kernel's command line, so the system asks there.
    type_keys "$@" ;;
shot)
    need_name "${1:-}"
    mkdir -p "$W/shots"
    if [ -n "${GL:-}" ]; then
        guest "$SESSION; WAYLAND_DISPLAY=\$(ls \$XDG_RUNTIME_DIR | grep -m1 '^wayland-[0-9]\$') grim -" >"$W/shots/$1.png"
    else
        need magick ImageMagick
        monitor "screendump $W/shots/$1.ppm" >/dev/null
        sleep 1
        magick "$W/shots/$1.ppm" "$W/shots/$1.png" && rm "$W/shots/$1.ppm"
    fi
    echo "$W/shots/$1.png" ;;
record)
    need magick ImageMagick
    seconds=${1:-40}
    shift
    [[ "$seconds" =~ ^[1-9][0-9]*$ ]] || { echo "record takes the seconds first, then the texts" >&2; exit 2; }
    [ -n "$(boot_id)" ] || { echo "$KIND does not answer: tools/vm.sh $KIND start" >&2; exit 1; }
    if [ "$KIND" = enc ] && [ $# -eq 0 ]; then
        # With one password at start, which leaves a recovery key, the disk asks for the TPM's PIN.
        if [ -s "$W/recovery-key" ]; then set -- "$(start_password)"; else set -- "$(secret disk-password tester-disk)"; fi
    fi
    # Checked before the restart, as a disk left asking is out of reach of the commands here.
    [[ "$*" != *[!A-Za-z0-9._!\ -]* ]] || { echo "record types only letters, digits, spaces and . _ ! -" >&2; exit 2; }
    # Taken out again once it is up: with them the disk's questions do not reach the serial console.
    splash=" rhgb quiet plymouth.ignore-serial-consoles"
    # Those a failed recording left are taken out with them.
    plain="sed -E -i '/^options /s/($splash)+\$//' /boot/loader/entries/*.conf && sync"
    as_root <<<"$plain && sed -i '/^options /s/\$/$splash/' /boot/loader/entries/*.conf && sync" || exit 1
    "$R/tools/vm.sh" "$KIND" stop || { as_root <<<"$plain"; exit 1; }
    frames=$W/shots/record
    rm -rf "$frames" "$frames.png"
    mkdir -p "$frames"
    boot
    { [ $# -eq 0 ] || printf '%s\n' "$@"; } | python3 -I "$R/tools/vm-record.py" "$W/monitor.sock" "$frames" "$seconds"
    recorded=$?
    magick mogrify -format png "$frames/*.ppm" && rm "$frames"/*.ppm
    magick montage -label '%t s' "$frames/*.png" -gravity center -crop 700x480+0+0 +repage \
        -tile 4x -geometry +2+2 "$frames.png"
    if ! wait_up 0 ""; then
        echo "its boot entries still have$splash; a backup has them as they were" >&2
        exit 1
    fi
    as_root <<<"$plain" || exit 1
    echo "$frames.png"
    exit "$recorded" ;;
update-record)
    seconds=${1:-60}
    [[ "$seconds" =~ ^[1-9][0-9]*$ ]] || { echo "update-record takes the seconds" >&2; exit 2; }
    # Only upgrades: dnf5 check-upgrade also answers 100 for a package that obsoletes an installed one, which the
    # upgrade may leave. Told not to restart, dnf5 only readies the restart.
    as_root <<<'dnf5 -q check-upgrade --json | python3 -c "import json, sys; sys.exit(not json.load(sys.stdin).get(\"upgrades\"))" ||
            { echo "no updates to install" >&2; exit 1; }
        export DNF_SYSTEM_UPGRADE_NO_REBOOT=1
        dnf5 -q upgrade --offline -y >/dev/null && dnf5 -q offline reboot -y >/dev/null 2>&1 && [ -L /system-update ]' || exit 1
    "$R/tools/vm.sh" "$KIND" record "$seconds"
    recorded=$?
    # The start that installs the updates is the first run of frames in the system's resolution, which the
    # login screen at the end has too; the firmware's frames of the restart after it have another.
    frames=$W/shots/record
    mapfile -t all < <(find "$frames" -name '*.png' -printf '%f\n' | sort)
    [ "${#all[@]}" -gt 0 ] || exit 1
    size=$(magick identify -format '%wx%h' "$frames/${all[-1]}")
    run=()
    for f in "${all[@]}"; do
        if [ "$(magick identify -format '%wx%h' "$frames/$f")" = "$size" ]; then
            run+=("$frames/$f")
        elif [ "${#run[@]}" -gt 0 ]; then
            break
        fi
    done
    picked=()
    last=''
    for i in $(seq 0 15); do
        f=${run[$((i * ${#run[@]} / 16))]}
        [ "$f" = "$last" ] || picked+=("$f")
        last=$f
    done
    magick montage -label '%t s' "${picked[@]}" -gravity center -crop 800x560+0+0 +repage \
        -resize 60% -tile 4x -geometry +2+2 "$W/shots/update.png"
    echo "$W/shots/update.png"
    exit "$recorded" ;;
splash)
    mode=${1:?a mode of plymouthd, such as boot or updates}
    shift
    {
        echo "systemctl stop sddm; pkill plymouthd; sleep 1"
        # A service, so it outlives this connection; the command line is the one of a computer with the splash.
        echo "systemd-run --quiet --collect --unit=splash-test -p Type=forking plymouthd --mode='$mode' --tty=/dev/tty1 \
            --kernel-command-line='rhgb quiet splash plymouth.ignore-serial-consoles' || exit 1"
        echo "plymouth show-splash; sleep 3"
        for command in "$@"; do echo "plymouth $command; sleep 1"; done
    } | as_root
    drawn=$?
    [ "$drawn" -ne 0 ] || GL='' "$R/tools/vm.sh" "$KIND" shot splash
    as_root <<<"plymouth quit; systemctl start sddm"
    exit "$drawn" ;;
click)
    guest "$SESSION; hyprctl dispatch 'hl.dsp.cursor.move({ x = $1, y = $2 })' >/dev/null"
    sleep 0.3
    monitor "mouse_button 1" >/dev/null
    monitor "mouse_button 0" >/dev/null ;;
*) sed -n '2,3p' "$0"; exit 2 ;;
esac
