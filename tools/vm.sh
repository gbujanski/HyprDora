#!/bin/bash
# Test machines in QEMU, each with its disk and logs in build/vm/KIND.
# Usage: tools/vm.sh KIND COMMAND [ARGS]
#   KIND     copr  a minimal Fedora from the netinst ISO in build/iso/source, to install HyprDora from COPR on
#            iso   HyprDora from the newest build/iso/hyprdora-*.iso (make iso), or ISO=file
#            enc   as iso, on an encrypted disk (passphrase tester-disk), with Secure Boot and a TPM 2.0
#   COMMAND  install       installs without questions: user tester, password tester, SSH with the test key
#            run           boots it, SSH forwarded from 127.0.0.1 (copr 2226, iso 2225, enc 2224)
#            bare          boots it without a network card, SSH over vsock; `mon device_add …` adds one
#                          with run or bare, `mon device_add usb-host,vendorid=0x…,productid=0x…,id=NAME`
#                          passes a USB device of the host through and `mon device_del NAME` gives it back
#            ssh [CMD]     a command in it as tester, or a shell
#            ipc ARGS      the shell's IPC, as in `ipc panel open sound`
#            exec CMD      a command started in its Hyprland session
#            mon CMD       a command to QEMU's monitor, such as `info status` or `savevm before`
#            keys [TEXT]   types TEXT and Enter on its serial console, such as the disk passphrase at boot;
#                          without TEXT it asks for it unseen, for a secret typed by the author in a terminal
#            shot NAME     its screen as build/vm/KIND/shots/NAME.png; with GL=1, taken in the session
#            click X Y     a left click at X Y
# GL=1 with run or bare gives it a GPU through the host's (virgl). QEMU runs under a hard memory limit,
# so the host stops it rather than freezing the desktop; the disk lives in build/, never in tmpfs.
set -u
[ -n "${1:-}" ] && [ -n "${2:-}" ] || { sed -n '2,3p' "$0"; exit 2; }
KIND=$1 COMMAND=$2
shift 2
R=$(cd "$(dirname "$0")/.." && pwd)
W=$R/build/vm/$KIND
KEY=$R/build/vm/id_ed25519
case "$KIND" in
copr) PORT=2226 CID=3 ;;
iso) PORT=2225 CID=4 ;;
enc) PORT=2224 CID=5 ;;
*) echo "unknown kind: $KIND" >&2; exit 2 ;;
esac
mkdir -p "$W"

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

guest() {
    local target=(-p "$PORT" tester@127.0.0.1)
    [ "$(cat "$W/mode" 2>/dev/null)" = bare ] && target=("tester@vsock/$CID")
    ssh -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
        -o ServerAliveInterval=30 "${target[@]}" "$@"
}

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
    key=$(cat "$KEY.pub")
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

qemu() {
    need qemu-system-x86_64 qemu-kvm
    [ -e "$W/disk.qcow2" ] || qemu-img create -q -f qcow2 "$W/disk.qcow2" 40G
    [ -e "$W/vars.qcow2" ] || cp "$vars" "$W/vars.qcow2"
    local args=(-name "hyprdora-$KIND" -machine "$machine" -enable-kvm -cpu host -smp 2 -m 2560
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
    systemd-run --user --scope --quiet -p MemoryMax=3G -p MemorySwapMax=0 \
        qemu-system-x86_64 "${args[@]}" "$@"
    echo "qemu exit: $?"
}

case "$COMMAND" in
install)
    need xorriso xorriso
    iso=$(source_iso)
    [ -f "$iso" ] || { echo "no ISO for $KIND: see the header" >&2; exit 1; }
    [ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N "" -C hyprdora-vm -f "$KEY"
    rm -f "$W/disk.qcow2" "$W/vars.qcow2"
    rm -rf "$W/tpm" "$W/serve"
    mkdir -p "$W/serve"
    kickstart >"$W/serve/ks.cfg"
    xorriso -osirrox on -indev "$iso" -extract /images/pxeboot/vmlinuz "$W/vmlinuz" \
        -extract /images/pxeboot/initrd.img "$W/initrd.img" 2>/dev/null
    label=$(blkid -o value -s LABEL "$iso")
    (cd "$W/serve" && exec python3 -m http.server 8089 --bind 127.0.0.1 >"$W/http.log" 2>&1) &
    http=$!
    echo "installing, about 10 to 20 minutes; progress in $W/install.log"
    qemu -cdrom "$iso" -kernel "$W/vmlinuz" -initrd "$W/initrd.img" \
        -append "inst.stage2=hd:LABEL=$label inst.ks=http://10.0.2.2:8089/ks.cfg inst.text console=ttyS0,115200" \
        -netdev user,id=n0 -device virtio-net-pci,netdev=n0 -serial "file:$W/install.log"
    kill "$http" ;;
run)
    echo run >"$W/mode"
    qemu -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:$PORT-:22" -device virtio-net-pci,netdev=n0 \
        -chardev "socket,id=ser0,path=$W/serial.sock,server=on,wait=off,logfile=$W/run.log" \
        -serial chardev:ser0 ;;
bare)
    # The guest's systemd-ssh-generator listens on vsock; the root port takes a card added later.
    echo bare >"$W/mode"
    qemu -nic none -device "vhost-vsock-pci,guest-cid=$CID" -device pcie-root-port,id=rp1,chassis=1 \
        -chardev "socket,id=ser0,path=$W/serial.sock,server=on,wait=off,logfile=$W/run.log" \
        -serial chardev:ser0 ;;
ssh) guest "$@" ;;
ipc) guest "$SESSION; qs ipc --pid \$(pgrep -x hyprdora-shell) call $*" ;;
exec) guest "$SESSION; hyprctl dispatch 'hl.dsp.exec_cmd(\"$*\")'" ;;
mon) monitor "$*" ;;
keys)
    # The serial console: the installer keeps it on the kernel's command line, so the system asks there.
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
    ;;
shot)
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
click)
    guest "$SESSION; hyprctl dispatch 'hl.dsp.cursor.move({ x = $1, y = $2 })' >/dev/null"
    sleep 0.3
    monitor "mouse_button 1" >/dev/null
    monitor "mouse_button 0" >/dev/null ;;
*) sed -n '2,3p' "$0"; exit 2 ;;
esac
