# Example Kickstart for IGOS Nusantara 26 Server (AlmaLinux 10.3 base, kernel 7.4 .ign26).
# Adjust disk layout, network, passwords/SSH keys, and package selections before use.

lang en_US.UTF-8
keyboard --vckeymap=us --xlayouts='us'
timezone Asia/Jakarta --utc
network --bootproto=dhcp --device=link --activate --hostname=ign26-server
firewall --enabled --service=ssh
selinux --enforcing
services --enabled=NetworkManager,sshd,chronyd
bootloader --append="crashkernel=no"

# Repositories (R2 / mirror IGN26)
url --url=https://r2.igos-nusantara.or.id/26/BaseOS/
repo --name=igos-appstream --baseurl=https://r2.igos-nusantara.or.id/26/AppStream/
repo --name=igos-crb --baseurl=https://r2.igos-nusantara.or.id/26/CRB/
repo --name=igos-extras --baseurl=https://r2.igos-nusantara.or.id/26/extras/
repo --name=igos-ign --baseurl=https://r2.igos-nusantara.or.id/26/ign/ --excludepkgs=kernel*
repo --name=igos-epel --baseurl=https://r2.igos-nusantara.or.id/26/epel/

# Optional external BAYU Desktop repository (uncomment only if building a desktop/hybrid server):
# repo --name=bayu --baseurl=https://repo.igos-nusantara.or.id/26/bayu/

# Default automatic partitioning (replace for production RAID/LVM layouts)
clearpart --all --initlabel
autopart --type=lvm

# Replace placeholder lock/password with your encrypted hash or SSH key!
rootpw --lock
# user --name=admin --groups=wheel --iscrypted --password=...
# sshkey --username=admin "ssh-ed25519 AAAA... user@host"

reboot --eject

%packages --ignoremissing
@core
ign-release
ign-config
kernel
chrony
NetworkManager
openssh-server
firewalld
curl
wget
git
vim-enhanced
tmux
htop
bind-utils
%end
