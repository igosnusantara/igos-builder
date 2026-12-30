# Shared by build-image.sh and build-iso.sh; sourced, not run.

# Outside the container: pick the profile and re-run the calling script with
# --inside in a privileged AlmaLinux container (loop devices and chroots).
#   PROFILE=minimal|boot|dvd|server|bayu-mini|bayu-besar   profile under builder/profiles/ (default bayu-mini)
#   CONFIG=file REPOS=dir                override the profile's profile.conf / repos.d
# A rootfs/ directory next to profile.conf is copied over the system.
run_in_builder() {
  local here root profile config repos overlay rootfs_overlay podman image
  here=$(realpath "$(dirname "$0")")
  root=$(realpath "$here/..")
  profile=$here/profiles/${PROFILE:-bayu-mini}
  [[ -d $profile ]] || { echo "Unknown profile: ${PROFILE:-bayu-mini} ($profile)" >&2; exit 1; }
  config=$(realpath "${CONFIG:-$profile/profile.conf}")
  repos=$(realpath "${REPOS:-$here/repos.d}")
  overlay=$(dirname "$config")/rootfs
  if [[ -d $overlay ]]; then overlay=$(realpath "$overlay"); else overlay=$(mktemp -d); fi
  rootfs_overlay=$root/rootfs
  if [[ -d $rootfs_overlay ]]; then rootfs_overlay=$(realpath "$rootfs_overlay"); else rootfs_overlay=$(mktemp -d); fi
  local dnf_cache=${DNF_CACHE:-$root/.cache/dnf}
  local dnf_offline=${DNF_OFFLINE:-0}
  case "$dnf_offline" in
    0|1|2) ;;
    *) echo "DNF_OFFLINE harus 0, 1, atau 2 (dapat: $dnf_offline)" >&2; exit 1 ;;
  esac
  if [[ $dnf_offline == 2 && $(basename "$0") != build-iso.sh ]]; then
    echo "DNF_OFFLINE=2 hanya berlaku untuk build-iso.sh" >&2
    exit 1
  fi
  mkdir -p "$root/out/repo" "$dnf_cache"
  image=${BUILDER_IMAGE:-igos-builder}
  podman=podman; [[ $EUID == 0 ]] || podman="sudo podman"
  $podman image exists "$image" ||
    $podman build -t "$image" -f "$root/packaging/Containerfile" "$root/packaging"
  local wallpaper_dir=$root/wallpaper
  if [[ -d $wallpaper_dir ]]; then wallpaper_dir=$(realpath "$wallpaper_dir"); else wallpaper_dir=$(mktemp -d); fi
  local bahan_dir=$root/bahan
  local repo_builder_mount=()
  local repo_bayu_mount=()
  if [[ $(basename "$0") == build-iso.sh ]]; then
    local repo_bayu=${REPO_BAYU:-$root/../igos-bayu/out/repo}
    if [[ $dnf_offline == 2 && ! -d $repo_bayu/repodata ]]; then
      echo "DNF_OFFLINE=2 memerlukan repo lokal Bayu dengan repodata: $repo_bayu" >&2
      exit 1
    fi
    repo_builder_mount=(-v "$root/out/repo":/repo-builder:ro)
    echo "Repositori lokal (host):"
    if [[ -d $root/out/repo/repodata ]]; then
      echo "  - repo-builder-lokal : $root/out/repo -> /repo-builder (aktif)"
    else
      echo "  - repo-builder-lokal : $root/out/repo (repodata tidak ada, dilewati)"
    fi
    if [[ -d $repo_bayu ]]; then
      repo_bayu=$(realpath "$repo_bayu")
      repo_bayu_mount=(-v "$repo_bayu":/repo-bayu:ro)
      if [[ -d $repo_bayu/repodata ]]; then
        echo "  - repo-bayu-lokal : $repo_bayu -> /repo-bayu (aktif)"
      else
        echo "  - repo-bayu-lokal : $repo_bayu (repodata tidak ada, dilewati)"
      fi
    else
      echo "  - repo-bayu-lokal : $repo_bayu (direktori tidak ditemukan, dilewati)"
    fi
  fi
  exec $podman run --rm --privileged --network host -v /dev:/dev \
    ${SQUASHFS_COMP:+-e SQUASHFS_COMP="$SQUASHFS_COMP"} \
    ${MINIMAL_MODE:+-e MINIMAL_MODE="$MINIMAL_MODE"} \
    ${GNOME_MODE:+-e GNOME_MODE="$GNOME_MODE"} \
    -e KEEP_CACHE="${KEEP_CACHE:-1}" -e DNF_OFFLINE="${DNF_OFFLINE:-0}" \
    -v "$here":/builder:ro -v "$here/profiles":/profiles:ro -v "$root/packaging":/packaging:ro -v "$config":/profile.conf:ro \
    -v "$repos":/repos.d:ro -v "$overlay":/overlay:ro -v "$rootfs_overlay":/rootfs-overlay:ro -v "$wallpaper_dir":/wallpaper:ro \
    -v "$bahan_dir":/bahan:ro \
    "${repo_bayu_mount[@]}" \
    "${repo_builder_mount[@]}" -v "$root/out":/out -v "$dnf_cache":/var/cache/dnf \
    "$image" bash "/builder/$(basename "$0")" --inside
}

# install_root DIR: installs $PACKAGES (plus any arguments) into DIR from
# /repos.d (and optional local out/repo for kernel/companion RPMs built here),
# with /dev, /proc and /sys mounted for package scriptlets.
# BAYU Desktop packages are pulled from the external repository configured in
# bayu.repo (https://repo.igos-nusantara.or.id/26/bayu/).
install_root() {
  local dir=$1; shift
  mkdir -p "$dir"/{dev,proc,sys,etc/kernel,etc/sysconfig}
  mount --bind /dev "$dir/dev" && mount -t proc proc "$dir/proc" && mount -t sysfs sys "$dir/sys"
  # Kernel installs and updates become the boot default.
  printf 'UPDATEDEFAULT=yes\nDEFAULTKERNEL=kernel-core\n' > "$dir/etc/sysconfig/kernel"
  # The container image keeps only C.utf8 translations (%_install_langs);
  # the system gets them all.
  rm -f /etc/rpm/macros.image-language-conf
  # Make bundled repo GPG keys available to dnf inside the builder container.
  if [[ -d /rootfs-overlay/etc/pki/rpm-gpg ]]; then
    mkdir -p /etc/pki/rpm-gpg
    cp -a /rootfs-overlay/etc/pki/rpm-gpg/. /etc/pki/rpm-gpg/
  fi
  local extra_repos=()
  local active_local_repos=()
  # Local repo-builder-lokal (kernel 7.4 .ign26, kernel-headers, akmod-wl, usb_modeswitch,
  # lapis built by igos-builder) takes part at build time when repodata exists.
  if [[ -d /repo-builder/repodata ]]; then
    extra_repos+=(--repofrompath="repo-builder-lokal,file:///repo-builder" --setopt=repo-builder-lokal.gpgcheck=0)
    active_local_repos+=("repo-builder-lokal (file:///repo-builder)")
  fi
  # Local repo-bayu-lokal (e.g. /home/github/igosnusantara/igos-bayu/out/repo)
  # takes part at build time when mounted and repodata exists.
  if [[ -d /repo-bayu/repodata ]]; then
    extra_repos+=(--repofrompath="repo-bayu-lokal,file:///repo-bayu" --setopt=repo-bayu-lokal.gpgcheck=0)
    active_local_repos+=("repo-bayu-lokal (file:///repo-bayu)")
  elif [[ ${DNF_OFFLINE:-0} == 2 ]]; then
    echo "DNF_OFFLINE=2 memerlukan repo lokal Bayu dengan repodata di /repo-bayu" >&2
    return 1
  fi
  if [[ ${DNF_OFFLINE:-0} == 2 ]]; then
    # Refresh the local Bayu repository and prefer it for every package it
    # contains. Keep the configured online Bayu repo enabled for packages that
    # are not in the local build repo (for example lapis and nabau).
    dnf -y --setopt=reposdir=/repos.d "${extra_repos[@]}" \
      --disablerepo='*' --enablerepo=repo-bayu-lokal --refresh makecache
    local local_bayu_pkgs
    local_bayu_pkgs=$(dnf -q --setopt=reposdir=/repos.d "${extra_repos[@]}" \
      --disablerepo='*' --enablerepo=repo-bayu-lokal \
      repoquery --available --qf '%{name}' | sort -u | paste -sd, -)
    if [[ -z $local_bayu_pkgs ]]; then
      echo "DNF_OFFLINE=2 tidak menemukan paket di repo lokal Bayu (/repo-bayu)" >&2
      return 1
    fi
    # Prevent the online Bayu repo from replacing a locally built package
    # with a different build; packages absent locally remain available online.
    extra_repos+=(--setopt="igos-bayu.excludepkgs=$local_bayu_pkgs")
  fi
  if (( ${#active_local_repos[@]} > 0 )); then
    echo "Repositori lokal aktif untuk dnf: ${active_local_repos[*]}"
  else
    echo "Repositori lokal aktif untuk dnf: (tidak ada)"
  fi
  # Allow overriding the external Bayu repository URL via BAYU_REPO_URL.
  if [[ -n ${BAYU_REPO_URL:-} && -f /repos.d/bayu.repo ]]; then
    extra_repos+=(--setopt="bayu.baseurl=$BAYU_REPO_URL")
  fi
  # --- Minimal ISO optimization (enabled by MINIMAL_MODE=yes in profile.conf) ---
  local dnf_opts=(--setopt=install_weak_deps=False --setopt=cachedir=/var/cache/dnf)
  if [[ ${KEEP_CACHE:-1} == 1 ]]; then
    dnf_opts+=(--setopt=keepcache=1)
  fi
  if [[ ${MINIMAL_MODE:-no} == yes ]]; then
    dnf_opts+=(--setopt=tsflags=nodocs --setopt=override_install_langs=en:id)
  fi
  local pkg
  for pkg in ${EXCLUDE_PACKAGES:-}; do
    dnf_opts+=(--exclude="$pkg")
  done
  if [[ ${DNF_OFFLINE:-0} == 1 || ${DNF_OFFLINE:-0} == 2 ]]; then
    # Try cache-only first; fall back to online repos if any RPM/metadata is missing.
    # DNF_OFFLINE=2 requires local Bayu repo packages and can fetch packages
    # absent locally from the configured online Bayu repo.
    # shellcheck disable=SC2086
    if ! dnf -y --installroot="$dir" --releasever="$RELEASEVER" --setopt=reposdir=/repos.d "${extra_repos[@]}" \
      "${dnf_opts[@]}" --cacheonly install $PACKAGES "$@"; then
      echo "Cache lokal belum lengkap; beralih ke repositori online..." >&2
      # shellcheck disable=SC2086
      dnf -y --installroot="$dir" --releasever="$RELEASEVER" --setopt=reposdir=/repos.d "${extra_repos[@]}" \
        "${dnf_opts[@]}" install $PACKAGES "$@"
    fi
  else
    # shellcheck disable=SC2086
    dnf -y --installroot="$dir" --releasever="$RELEASEVER" --setopt=reposdir=/repos.d "${extra_repos[@]}" \
      "${dnf_opts[@]}" install $PACKAGES "$@"
  fi
  if [[ ${MINIMAL_MODE:-no} == yes && -f $dir/etc/dnf/dnf.conf ]]; then
    {
      echo "tsflags=nodocs"
      echo "install_weak_deps=False"
      echo "override_install_langs=en:id"
    } >> "$dir/etc/dnf/dnf.conf"
  fi
  # The installed system updates from the repositories configured in /repos.d.
  rm -f "$dir"/etc/yum.repos.d/*.repo && cp /repos.d/*.repo "$dir/etc/yum.repos.d/"
  if [[ -n ${BAYU_REPO_URL:-} && -f $dir/etc/yum.repos.d/bayu.repo ]]; then
    sed -i "s|^baseurl=.*|baseurl=$BAYU_REPO_URL|" "$dir/etc/yum.repos.d/bayu.repo"
  fi
}

# configure_root DIR: locale, users, login and services from the profile.
# Supports both graphical profiles (igos, almalinux) and headless profiles
# (base, server).
configure_root() {
  local dir=$1
  chr() { chroot "$dir" "$@"; }
  # wl, the Broadcom Wi-Fi driver of older MacBooks, built for the image's
  # kernels now: akmods would build it at the first boot only, too late for
  # the live session and for that boot's Wi-Fi.
  if chr rpm -q akmod-wl >/dev/null 2>&1; then
    local kernel
    for kernel in $(chr rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core); do
      chr akmods --force --kernels "$kernel" >/dev/null 2>&1 &&
        ls "$dir"/lib/modules/"$kernel"/extra/wl/wl.ko* >/dev/null 2>&1 ||
        echo "WARNING: wl did not build for $kernel; MacBook Wi-Fi waits for akmods at boot." >&2
    done
  fi
  echo "$HOSTNAME" > "$dir/etc/hostname"
  echo "LANG=$LOCALE" > "$dir/etc/locale.conf"
  echo "KEYMAP=$KEYMAP" > "$dir/etc/vconsole.conf"
  ln -sf "../usr/share/zoneinfo/$TIMEZONE" "$dir/etc/localtime"
  [[ -f $dir/etc/selinux/config ]] && sed -i "s/^SELINUX=.*/SELINUX=$SELINUX/" "$dir/etc/selinux/config"

  # Owned by root, without group or other write, and without touching the
  # directories the system already has. Copy before useradd -m so /etc/skel
  # contents (e.g. COSMIC panel config, mc skin) populate the live user's home.
  tar -C /overlay -cf - --owner=0 --group=0 --numeric-owner --mode=go-w . |
    tar -C "$dir" -xf - --no-overwrite-dir --same-owner
  if [[ -d /rootfs-overlay ]]; then
    cp -a /rootfs-overlay/. "$dir/"
  fi

  if [[ ${CREATE_USER:-yes} == yes ]]; then
    chr useradd -m -G wheel "$USER_NAME"
    if [[ -n ${USER_PASSWORD:-} ]]; then
      echo "$USER_NAME:$USER_PASSWORD" | chr chpasswd
    else
      chr passwd -d "$USER_NAME"
    fi
    if [[ ${SUDO_NOPASSWD:-no} == yes ]]; then
      echo "$USER_NAME ALL=(ALL) NOPASSWD: ALL" > "$dir/etc/sudoers.d/90-$USER_NAME"
      chmod 440 "$dir/etc/sudoers.d/90-$USER_NAME"
      # Allow wheel members (e.g. igos) to use `su` without a password.
      if [[ -f $dir/etc/pam.d/su ]]; then
        if grep -qE '^#auth\s+sufficient\s+pam_wheel\.so\s+trust\s+use_uid' "$dir/etc/pam.d/su"; then
          sed -i -E 's/^#(auth\s+sufficient\s+pam_wheel\.so\s+trust\s+use_uid)/\1/' "$dir/etc/pam.d/su"
        elif ! grep -qE '^auth\s+sufficient\s+pam_wheel\.so\s+trust\s+use_uid' "$dir/etc/pam.d/su"; then
          sed -i '/^auth\s\+sufficient\s\+pam_rootok\.so/a auth\t\tsufficient\tpam_wheel.so trust use_uid' "$dir/etc/pam.d/su"
        fi
      fi
    fi
    if [[ ${AUTOLOGIN:-no} == yes && $(chr rpm -q bayu-dm >/dev/null 2>&1; echo $?) -eq 0 ]]; then
      printf '[Autologin]\nUser=%s\nSession=bayu-wayland\n' "$USER_NAME" > "$dir/etc/bayu-dm.conf"
    fi
  fi
  if [[ -n ${ROOT_PASSWORD:-} ]]; then echo "root:$ROOT_PASSWORD" | chr chpasswd; else chr passwd -l root; fi

  # Enable services listed by the profile (default keeps desktop behavior).
  local svc default_target
  local services=${SERVICES-"bayu-dm.service NetworkManager.service"}
  for svc in $services; do
    if chr systemctl list-unit-files "$svc" >/dev/null 2>&1; then
      chr systemctl unmask "$svc" 2>/dev/null || true
      chr systemctl enable "$svc"
    fi
  done
  default_target=${DEFAULT_TARGET:-graphical.target}
  chr systemctl set-default "$default_target"

  # lapis enables its control socket on install; keep it off unless asked.
  # The autostart entry only starts Android once the socket is enabled.
  if chr rpm -q lapis >/dev/null 2>&1; then
    install -Dm644 /packaging/lapis/lapis-session.desktop "$dir/etc/xdg/autostart/lapis-session.desktop"
    if [[ ${LAPIS_ENABLED:-no} == yes ]]; then
      chr systemctl enable lapis-control.socket
    else
      chr systemctl disable lapis-control.socket
    fi
    local config
    for config in "$dir"/lib/modules/*/config; do
      grep -q '^CONFIG_ANDROID_BINDER_IPC=y' "$config" ||
        echo "WARNING: kernel $(basename "$(dirname "$config")") has no binder; lapis will not run." \
             "Rebuild it with packaging/kernel/build-kernel.sh." >&2
    done
  fi

  # Copy solid-*.jpg wallpapers from repo wallpaper/ when building.
  if compgen -G "/wallpaper/solid-*.jpg" >/dev/null; then
    mkdir -p "$dir/usr/share/backgrounds/ign"
    cp -a /wallpaper/solid-*.jpg "$dir/usr/share/backgrounds/ign/"
  fi
  install -d -m 0755 "$dir/usr/share/icons/hicolor"
  cp -a /bahan/hicolor/. "$dir/usr/share/icons/hicolor/"
  # Refresh hicolor after copying the IGN icon theme assets.
  [[ -x $dir/usr/bin/gtk-update-icon-cache ]] &&
    chroot "$dir" gtk-update-icon-cache -qf /usr/share/icons/hicolor

  # Compile GSettings schemas bundled by local GNOME Shell extensions (if any).
  if [[ -x $dir/usr/bin/glib-compile-schemas && -d $dir/usr/share/gnome-shell/extensions ]]; then
    for sdir in "$dir"/usr/share/gnome-shell/extensions/*/schemas; do
      [[ -d $sdir ]] || continue
      chr glib-compile-schemas "${sdir#"$dir"}"
    done
  fi

  # Update dconf database when profile ships defaults under /etc/dconf/db/local.d.
  if [[ -x $dir/usr/bin/dconf && -d $dir/etc/dconf/db/local.d ]]; then
    if [[ ${GNOME_MODE:-dark} == light && -f $dir/etc/dconf/db/local.d/00-ign26-gnome ]]; then
      sed -i \
        -e "s/^color-scheme='prefer-dark'/color-scheme='default'/" \
        -e "s/^# gtk-theme='Adwaita'/gtk-theme='Adwaita'/" \
        -e "s/^# accent-color='blue'/accent-color='blue'/" \
        -e "s/^background-opacity=0.75/background-opacity=0.60/" \
        "$dir/etc/dconf/db/local.d/00-ign26-gnome"
    fi
    mkdir -p "$dir/etc/dconf/profile" "$dir/etc/dconf/db/local.d"
    cat > "$dir/etc/dconf/profile/user" <<'EOF'
user-db:user
system-db:local
EOF
    chr dconf update
  fi

  # Register Flathub remote by default when flatpak is installed (non-fatal offline).
  if [[ -x $dir/usr/bin/flatpak ]]; then
    chr flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
  fi

  # Anaconda goes on when rsync fails with any code but 11, and stops later at
  # systemd-machine-id-setup without saying why (rhbz#1963778): installs say
  # what stopped the copy (a full disk, a USB drive that cannot be read).
  local site
  for site in "$dir"/usr/lib64/python3*/site-packages; do
    [[ -d $site/pyanaconda ]] || continue
    patch -d "$site" -p1 --forward --quiet < /builder/patches/anaconda-rsync-failures.patch || {
      echo "ERROR: builder/patches/anaconda-rsync-failures.patch does not apply to this anaconda." >&2
      return 1
    }
  done

  # Each boot of a copy of this system gets its own machine-id.
  : > "$dir/etc/machine-id"
}

# release_root DIR: stops what package scriptlets left running in DIR (such
# as gpg-agent) and unmounts what install_root mounted.
release_root() {
  local pid m root
  root=$(realpath "$1")
  for pid in /proc/[0-9]*; do
    if [[ $(readlink "$pid/root" 2>/dev/null) == "$root" ]]; then kill -9 "${pid#/proc/}" 2>/dev/null || true; fi
  done
  for m in sys proc dev; do
    if mountpoint -q "$root/$m"; then umount -R "$root/$m"; fi
  done
}
