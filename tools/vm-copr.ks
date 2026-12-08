# A minimal Fedora to try HyprDora from COPR on, as installation.md describes: tools/vm.sh copr install.
# User tester, password tester; @SSHKEY@ is the test machines' key, put in by tools/vm.sh.
text
poweroff
url --metalink="https://mirrors.fedoraproject.org/metalink?repo=fedora-$releasever&arch=$basearch"
repo --name=updates --metalink="https://mirrors.fedoraproject.org/metalink?repo=updates-released-f$releasever&arch=$basearch"
lang en_US.UTF-8
keyboard us
timezone Europe/Warsaw --utc
network --bootproto=dhcp --activate --hostname=hyprdora-test
rootpw --lock
user --name=tester --password=tester --plaintext --groups=wheel
sshkey --username=tester "@SSHKEY@"
zerombr
clearpart --all --initlabel
autopart --type=btrfs
bootloader
services --enabled=sshd

%packages
@core
%end

%post
echo 'tester ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/tester
chmod 440 /etc/sudoers.d/tester
%end
