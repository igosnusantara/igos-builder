#!/usr/bin/env bash
# Builds a live ISO of a profile in builder/profiles/:
#   PROFILE=base|server|igos|almalinux   (default: igos)
# The ISO boots on BIOS and UEFI machines, from optical media or written to a
# USB stick (dd). Graphical profiles start the desktop with the profile's user
# logged in; headless profiles (base, server) boot to multi-user.target.
# Output: out/<IMAGE_NAME>-live.iso. See lib.sh for CONFIG and REPOS.
set -Eeuo pipefail
source "$(dirname "$0")/lib.sh"

if [[ $# -eq 0 || ${1:-} == "--info" || ${1:-} == "--help" || ${1:-} == "-h" ]]; then
  cat <<'EOF'
build-iso.sh - Membangun live ISO IGOS Nusantara 26 (BIOS + UEFI)
               untuk profil di builder/profiles/.

Sintak:
  ./builder/build-iso.sh --info
  ./builder/build-iso.sh --build
  ./builder/build-iso.sh PROFILE=<minimal|boot|dvd|server|bayu-mini|bayu-besar>
  PROFILE=<minimal|boot|dvd|server|bayu-mini|bayu-besar> ./builder/build-iso.sh --build
  make iso PROFILE=<minimal|boot|dvd|server|bayu-mini|bayu-besar>

Profil tersedia (default: bayu-mini):
  minimal     IGN26 Minimal (headless)                 -> out/ign26-minimal-YYYYMMDD-HHMM.iso
  boot        IGN26 Boot / netinstall (TUI)            -> out/ign26-boot-YYYYMMDD-HHMM.iso
  dvd         IGN26 DVD installer (TUI)                -> out/ign26-dvd-YYYYMMDD-HHMM.iso
  server      IGN26 Server installer (TUI)             -> out/ign26-server-YYYYMMDD-HHMM.iso
  bayu-mini   IGN26 Desktop BAYU (mini)                -> out/ign26-bayu-mini-live-YYYYMMDD-HHMM.iso
  bayu-besar  IGN26 Desktop BAYU (+firefox, libreoffice) -> out/ign26-bayu-live-YYYYMMDD-HHMM.iso

Variabel lingkungan opsional:
  PROFILE        Nama profil di builder/profiles/ (default: bayu-mini)
  CONFIG         Override file profile.conf
  REPOS          Override direktori repos.d
  BUILDER_IMAGE  Nama image container podman (default: igos-builder)
  DNF_OFFLINE    0: online (default); 1: cache dahulu lalu fallback online;
                 2: wajib gunakan repo lokal ../igos-bayu/out/repo jika paket tersedia,
                    paket yang tidak ada dapat diambil dari repo online; coba cache dulu
  REPO_BAYU      Override direktori repo lokal Bayu (default: ../igos-bayu/out/repo)
  SQUASHFS_COMP  Kompresi SquashFS: zstd atau xz (default: xz untuk MINIMAL_MODE=yes, zstd untuk lainnya)
EOF
  exit 0
fi

if [[ ${1:-} == PROFILE=* ]]; then
  export PROFILE="${1#PROFILE=}"
  shift
fi
[[ ${1:-} == --build ]] && shift
[[ ${1:-} == --inside ]] || run_in_builder

# --- inside the container ---------------------------------------------------
START_EPOCH=$(date +%s)
START_TIME=$(TZ=Asia/Jakarta date '+%Y-%m-%d %H:%M:%S WIB')
source /profile.conf
dnf -y -q --setopt=reposdir=/repos.d install grub2-tools grub2-tools-extra grub2-efi-x64-modules grub2-pc-modules \
  xorriso mtools squashfs-tools isomd5sum >/dev/null

WORK=/var/tmp/live
ROOTFS=$WORK/rootfs
TREE=$WORK/iso
TIMESTAMP=$(TZ=Asia/Jakarta date +%Y%m%d-%H%M)
if [[ $IMAGE_NAME == ign26-bayu-mini || $IMAGE_NAME == ign26-bayu || $IMAGE_NAME == ign26-cosmic-mini || $IMAGE_NAME == ign26-cosmic || $IMAGE_NAME == ign26-gnome-mini || $IMAGE_NAME == ign26-gnome ]]; then
  ISO=/out/$IMAGE_NAME-live-$TIMESTAMP.iso
else
  ISO=/out/$IMAGE_NAME-$TIMESTAMP.iso
fi
trap 'release_root "$ROOTFS"' EXIT
rm -rf "$WORK" && mkdir -p "$TREE"/{LiveOS,boot/grub}

# psi=1: Android's lmkd (lapis) needs /proc/pressure, which EL kernels keep
# off. The live system is not SELinux-labelled, so SELinux stays off there.
CMDLINE="root=live:CDLABEL=$ISO_LABEL rd.live.image rd.live.overlay.overlayfs=1 psi=1 selinux=0 inst.selinux=0 loglevel=3 rd.udev.log_level=3"
mkdir -p "$ROOTFS/etc/kernel" && echo "$CMDLINE" > "$ROOTFS/etc/kernel/cmdline"
: > "$ROOTFS/etc/fstab"
# Live media extras (e.g. nabau installer for graphical profiles, anaconda-tui
# for server, empty for minimal base/core).
install_root "$ROOTFS" dracut-live ${ISO_PACKAGES:-}
configure_root "$ROOTFS"
if [[ -d /rootfs-overlay ]]; then
  cp -a /rootfs-overlay/. "$ROOTFS/"
fi
# Refresh the desktop IGN icons after overlays so the selected profiles use
# the assets shipped in bahan/hicolor.
icon_root="$ROOTFS/usr/share/icons/hicolor"
case "$IMAGE_NAME" in
  ign26-bayu-mini|ign26-bayu|ign26-cosmic-mini|ign26-cosmic|ign26-gnome-mini|ign26-gnome)
    for icon_size in 16x16 22x22 24x24 32x32 36x36 48x48; do
      source_icon="/bahan/hicolor/$icon_size/apps/ign.png"
      [[ -f $source_icon ]] || continue
      install -d -m 0755 "$icon_root/$icon_size/apps"
      cp -f "$source_icon" "$icon_root/$icon_size/apps/ign.png"
    done
    ;;
esac
if chroot "$ROOTFS" rpm -q nabau >/dev/null 2>&1; then
  mkdir -p "$ROOTFS/etc/nabau"
  cat > "$ROOTFS/etc/nabau/nabau.conf" <<EOF
PRODUCT_NAME="$DISTRO_NAME"
SHORT_NAME="${SHORT_NAME:-$DISTRO_NAME}"
LIVE_USER="$USER_NAME"
EOF
fi

# Optionally auto-login on tty1 and launch text-mode Anaconda on boot (live ISO only).
if [[ ${AUTO_INSTALL_TUI:-no} == yes ]] && chroot "$ROOTFS" rpm -q anaconda-tui >/dev/null 2>&1; then
  mkdir -p "$ROOTFS/etc/systemd/system/getty@tty1.service.d"
  cat > "$ROOTFS/etc/systemd/system/getty@tty1.service.d/autologin.conf" <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin root --noclear %I \$TERM
EOF
  cat > "$ROOTFS/etc/profile.d/99-ign26-autoinstall.sh" <<'EOF'
if [[ $(tty 2>/dev/null) == /dev/tty1 && -z ${IGN26_AUTOINSTALL_DONE:-} ]]; then
  export IGN26_AUTOINSTALL_DONE=1
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/0}"
  if command -v anaconda >/dev/null 2>&1; then
    anaconda --text
  fi
fi
EOF
fi

# The installed kernel is the one with a vmlinuz (kmod packages create bare
# module trees for the kernel they were built against).
mkdir -p "$ROOTFS/etc/modprobe.d"
echo "alias auto off" > "$ROOTFS/etc/modprobe.d/ignore-auto.conf"
KVER=$(basename "$(dirname "$(ls -v "$ROOTFS"/lib/modules/*/vmlinuz | tail -1)")")
chroot "$ROOTFS" dracut --force --no-hostonly --add dmsquash-live --omit plymouth \
  /boot/initramfs-live.img "$KVER"
cp "$ROOTFS/lib/modules/$KVER/vmlinuz" "$TREE/boot/vmlinuz"
mv "$ROOTFS/boot/initramfs-live.img" "$TREE/boot/initrd.img"
release_root "$ROOTFS"
rm -rf "$ROOTFS"/tmp/* "$ROOTFS"/var/tmp/* "$ROOTFS"/var/cache/dnf/*

# Replace remaining AlmaLinux/Fedora logo icons with IGN logo before squashfs.
IGN_SVG="$ROOTFS/usr/share/icons/hicolor/scalable/apps/ign.svg"
IGN_PNG="$ROOTFS/usr/share/icons/hicolor/128x128/apps/ign.png"
if [[ -f $IGN_SVG ]]; then
  # GNOME's Activities button uses this icon name from the active icon theme.
  # Replace the Adwaita copy as well, which is separate from hicolor/ign.png.
  activities_icon="$ROOTFS/usr/share/icons/Adwaita/scalable/places/start-here-symbolic.svg"
  if [[ -d $(dirname "$activities_icon") ]]; then
    cp -f /bahan/ign.svg "$activities_icon"
  fi
  while IFS= read -r -d '' f; do
    case "$f" in
      *.svg) cp -f "$IGN_SVG" "$f" ;;
      *almalinux-gdm-logo*.png) cp -f /bahan/ign-gdm-monokrom-300x72.png "$f" ;;
      *.png) [[ -f $IGN_PNG ]] && cp -f "$IGN_PNG" "$f" ;;
    esac
  done < <(find "$ROOTFS/usr/share/pixmaps" "$ROOTFS/usr/share/icons" -type f \
    \( -iname '*almalinux-logo*' -o -iname '*almalinux-gdm-logo*' -o -iname '*fedora-logo*' -o -iname 'system-logo-white.*' -o -iname 'system-logo-icon.*' \) -print0 2>/dev/null)
fi

# Rebuild hicolor's cache after all logo files have reached their final paths.
if [[ -x $ROOTFS/usr/bin/gtk-update-icon-cache ]]; then
  chroot "$ROOTFS" gtk-update-icon-cache -qf /usr/share/icons/hicolor
fi

# Ensure Settings -> System -> About displays IGN branding instead of AlmaLinux.
for osrel in "$ROOTFS/usr/lib/os-release" "$ROOTFS/etc/os-release"; do
  if [[ -f $osrel && ! -L $osrel ]]; then
    sed -i \
      -e "s|^NAME=.*|NAME=\"IGOS Nusantara 26\"|" \
      -e "s|^PRETTY_NAME=.*|PRETTY_NAME=\"$DISTRO_NAME\"|" \
      -e "s|^LOGO=.*|LOGO=ign|" \
      "$osrel"
  fi
done

comp=${SQUASHFS_COMP:-}
if [[ -z $comp ]]; then
  if [[ ${MINIMAL_MODE:-no} == yes ]]; then comp=xz; else comp=zstd; fi
fi
if [[ $comp == xz ]]; then
  mksquashfs "$ROOTFS" "$TREE/LiveOS/squashfs.img" -comp xz -Xbcj x86 -noappend -quiet
else
  mksquashfs "$ROOTFS" "$TREE/LiveOS/squashfs.img" -comp zstd -noappend -quiet
fi
mkdir -p "$TREE/boot/grub/fonts"
cp -f /bahan/grub/fonts/unicode.pf2 "$TREE/boot/grub/fonts/unicode.pf2"
cp -f /bahan/grub/splash-burung.png "$TREE/boot/grub/splash-burung.png"
cat > "$TREE/boot/grub/grub.cfg" <<EOF
set default=0
set timeout=12

insmod all_video
insmod efi_gop
insmod efi_uga
insmod ext2
insmod gfxterm
insmod gzio
insmod part_gpt
insmod part_msdos
insmod png
insmod video_bochs
insmod video_cirrus

if loadfont /boot/grub/fonts/unicode.pf2 ; then
  set gfxpayload=keep
  set gfxmode=800x600,auto
  terminal_output gfxterm
fi

background_image /boot/grub/splash-burung.png

menuentry "Start $DISTRO_NAME" {
  linux /boot/vmlinuz $CMDLINE quiet
  initrd /boot/initrd.img
}
menuentry "Start $DISTRO_NAME (basic graphics)" {
  linux /boot/vmlinuz $CMDLINE nomodeset quiet
  initrd /boot/initrd.img
}
submenu "Troubleshooting -->" {
  menuentry "Start IGOS Nusantara (verbose)" {
    linux /boot/vmlinuz $CMDLINE systemd.show_status=1 rd.shell panic=0
    initrd /boot/initrd.img
  }
  menuentry "Start IGOS Nusantara (verbose, without the Broadcom wl driver)" {
    linux /boot/vmlinuz $CMDLINE systemd.show_status=1 rd.shell panic=0 modprobe.blacklist=wl
    initrd /boot/initrd.img
  }
  menuentry "Start IGOS Nusantara (basic graphics, acpi=off)" {
    linux /boot/vmlinuz $CMDLINE nomodeset acpi=off quiet
    initrd /boot/initrd.img
  }
  menuentry "Test this media & start" {
    linux /boot/vmlinuz $CMDLINE rd.live.check quiet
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
