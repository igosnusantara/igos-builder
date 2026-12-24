#!/usr/bin/env bash
# Builds a live ISO of a profile in builder/profiles/:
#   PROFILE=base|server|igos|almalinux   (default: igos)
# The ISO boots on BIOS and UEFI machines, from optical media or written to a
# USB stick (dd). Graphical profiles start the desktop with the profile's user
# logged in; headless profiles (base, server) boot to multi-user.target.
# Output: out/<IMAGE_NAME>-live.iso. See lib.sh for CONFIG and REPOS.
set -Eeuo pipefail
source "$(dirname "$0")/lib.sh"
[[ ${1:-} == --inside ]] || run_in_builder

# --- inside the container ---------------------------------------------------
START_EPOCH=$(date +%s)
START_TIME=$(TZ=Asia/Jakarta date '+%Y-%m-%d %H:%M:%S WIB')
source /profile.conf
dnf -y -q install grub2-tools grub2-tools-extra grub2-efi-x64-modules grub2-pc-modules \
  xorriso mtools squashfs-tools isomd5sum >/dev/null

WORK=/var/tmp/live
ROOTFS=$WORK/rootfs
TREE=$WORK/iso
ISO=/out/$IMAGE_NAME-live.iso
trap 'release_root "$ROOTFS"' EXIT
rm -rf "$WORK" && mkdir -p "$TREE"/{LiveOS,boot/grub}

# psi=1: Android's lmkd (lapis) needs /proc/pressure, which EL kernels keep
# off. The live system is not SELinux-labelled, so SELinux stays off there.
CMDLINE="root=live:CDLABEL=$ISO_LABEL rd.live.image rd.live.overlay.overlayfs=1 psi=1 selinux=0"
mkdir -p "$ROOTFS/etc/kernel" && echo "$CMDLINE" > "$ROOTFS/etc/kernel/cmdline"
: > "$ROOTFS/etc/fstab"
# Live media extras (e.g. nabau installer for graphical profiles, anaconda-tui
# for server, empty for minimal base/core).
install_root "$ROOTFS" dracut-live ${ISO_PACKAGES:-}
configure_root "$ROOTFS"
if chroot "$ROOTFS" rpm -q nabau >/dev/null 2>&1; then
  mkdir -p "$ROOTFS/etc/nabau"
  cat > "$ROOTFS/etc/nabau/nabau.conf" <<EOF
PRODUCT_NAME="$DISTRO_NAME"
SHORT_NAME="${SHORT_NAME:-$DISTRO_NAME}"
LIVE_USER="$USER_NAME"
EOF
fi

# The installed kernel is the one with a vmlinuz (kmod packages create bare
# module trees for the kernel they were built against).
KVER=$(basename "$(dirname "$(ls -v "$ROOTFS"/lib/modules/*/vmlinuz | tail -1)")")
chroot "$ROOTFS" dracut --force --no-hostonly --add dmsquash-live --omit plymouth \
  /boot/initramfs-live.img "$KVER"
cp "$ROOTFS/lib/modules/$KVER/vmlinuz" "$TREE/boot/vmlinuz"
mv "$ROOTFS/boot/initramfs-live.img" "$TREE/boot/initrd.img"
release_root "$ROOTFS"
rm -rf "$ROOTFS"/tmp/* "$ROOTFS"/var/tmp/* "$ROOTFS"/var/cache/dnf/*

mksquashfs "$ROOTFS" "$TREE/LiveOS/squashfs.img" -comp zstd -noappend -quiet
cat > "$TREE/boot/grub/grub.cfg" <<EOF
set default=0
set timeout=5
menuentry "Start $DISTRO_NAME" {
  linux /boot/vmlinuz $CMDLINE quiet
  initrd /boot/initrd.img
}
menuentry "Start $DISTRO_NAME (basic graphics)" {
  linux /boot/vmlinuz $CMDLINE nomodeset
  initrd /boot/initrd.img
}
submenu "Troubleshooting" {
  menuentry "Start $DISTRO_NAME (verbose)" {
    linux /boot/vmlinuz $CMDLINE systemd.show_status=1 rd.shell panic=0
    initrd /boot/initrd.img
  }
  menuentry "Start $DISTRO_NAME (verbose, without the Broadcom wl driver)" {
    linux /boot/vmlinuz $CMDLINE systemd.show_status=1 rd.shell panic=0 modprobe.blacklist=wl
    initrd /boot/initrd.img
  }
}
EOF
# No HFS+ copy for Macs: Intel Macs boot from the EFI partition anyway, and
# the HFS+ partition carries the same label as the ISO, so the initramfs
# could pick it and fail to mount it (EL kernels have no hfsplus).
grub2-mkrescue -o "$ISO" "$TREE" -- -volid "$ISO_LABEL" -hfsplus off
# Its checksum inside it: the installer checks the medium against it before it
# changes a disk (checkisomd5), as a copy on a USB stick can be damaged.
implantisomd5 --force "$ISO" >/dev/null
echo "Built $ISO ($(du -h "$ISO" | cut -f1), kernel $KVER)"
END_EPOCH=$(date +%s)
END_TIME=$(TZ=Asia/Jakarta date '+%Y-%m-%d %H:%M:%S WIB')
ELAPSED=$((END_EPOCH - START_EPOCH))
printf 'Build started : %s\n' "$START_TIME"
printf 'Build finished: %s\n' "$END_TIME"
printf 'Elapsed time  : %02d:%02d:%02d (%d s)\n' $((ELAPSED/3600)) $(((ELAPSED%3600)/60)) $((ELAPSED%60)) "$ELAPSED"
