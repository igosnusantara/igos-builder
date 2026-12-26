#!/usr/bin/env bash
# Rebuilds Fedora's kernel (its source RPM from Koji packageID=8: the
# kernel-ark spec AlmaLinux's kernel comes from too) for AlmaLinux 10.3 (EL10),
# with its Fedora config, packaging/kernel/kernel-local applied (binder for
# Android containers, and what AlmaLinux's 6.12 build had that Fedora's leaves
# out, issue #133) and cs8409-macbookpro.patch (MacBook Pro sound), and adds
# it to the out/repo dnf repository. Its resulting config is written to
# packaging/kernel/config-x86_64 and its driver database to
# packaging/kernel/drivers.db, to commit with the change.
# Daily/nightly builds use the Linux 7.4 series on an AlmaLinux 10.3 base;
# check https://koji.fedoraproject.org/koji/packageinfo?packageID=8 periodically
# for newer builds (automated by .github/workflows/kernel.yml).
# The RPM release uses dist .ign26 with no buildid suffix (e.g.
# kernel-7.4.0-59.ign26.x86_64.rpm, not .BUILD.bayu.el10_*). A build is kept
# in KERNEL_CACHE (keyed by $KERNEL.$BUILD) and reused: releases only rebuild
# it when KERNEL or BUILD changes.
#   KERNEL=7.4.0-59.fc46     Fedora kernel version-release to rebuild (Koji)
#   BUILD=3                  cache bump raised when kernel-local or the patch changes
#   DIST=.ign26              RPM dist tag (leading dot)
#   SRPM_URL=...             where to fetch its source RPM
#   HEADERS=7.4.0-59.fc46    Fedora kernel-headers version-release to rebuild
#   HEADERS_URL=...          where to fetch its source RPM
#   KERNEL_CACHE=~/.cache/bayu-kernel
set -Eeuo pipefail
START_EPOCH=$(date +%s)
START_TIME=$(TZ=Asia/Jakarta date '+%Y-%m-%d %H:%M:%S WIB')
ROOT=$(realpath "$(dirname "$0")/../..")
KERNEL=${KERNEL:-7.4.0-59.fc46}
BUILD=${BUILD:-3}
DIST=${DIST:-.ign26}
FEDORA_VER=46
[[ $KERNEL =~ \.fc([0-9]+)$ ]] && FEDORA_VER=${BASH_REMATCH[1]}
SRPM_URL=${SRPM_URL:-https://kojipkgs.fedoraproject.org/packages/kernel/${KERNEL%-*}/${KERNEL##*-}/src/kernel-$KERNEL.src.rpm}
CACHE=${KERNEL_CACHE:-$HOME/.cache/bayu-kernel}/$KERNEL.$BUILD
mkdir -p "$CACHE" "$ROOT/out/repo"

if ! compgen -G "$CACHE/kernel-core-*.rpm" >/dev/null; then
  work=$(mktemp -d) && trap 'rm -rf "$work"' EXIT
  curl -fL -o "$work/kernel.src.rpm" "$SRPM_URL"
  cp "$ROOT/packaging/kernel/kernel-local" "$ROOT/packaging/kernel/cs8409-macbookpro.patch" "$work/"
  podman run --rm -v "$work":/work:Z -e DIST="$DIST" -e FEDORA_VER="$FEDORA_VER" "${BUILDER_IMAGE:-igos-builder}" bash -euc '
    # The Fedora config: on EL10 the spec would pick the RHEL one, without
    # drivers the 6.12 build had (issue #133).
    printf "%%fedora %s\n%%rhel %%{nil}\n" "$FEDORA_VER" > ~/.rpmmacros
    rpm -i --define "_topdir /tmp/top" /work/kernel.src.rpm
    cp /work/kernel-local /tmp/top/SOURCES/kernel-local
    cp /work/cs8409-macbookpro.patch /tmp/top/SOURCES/linux-kernel-test.patch
    dnf -y -q builddep --define "_with_baseonly 1" /tmp/top/SPECS/kernel.spec
    rpmbuild -bb /tmp/top/SPECS/kernel.spec --define "_topdir /tmp/top" --define "dist $DIST" \
      --with baseonly --without debug --without debuginfo --without doc --without perf \
      --without libperf --without tools --without selftests --without kabichk \
      --without kernel_abi_stablelists --without zfcpdump --without efiuki --without realtime
    cp /tmp/top/RPMS/*/*.rpm /work/'
  cp "$work"/kernel*.x86_64.rpm "$CACHE/"
fi
cp "$CACHE"/kernel*.x86_64.rpm "$ROOT/out/repo/"

# Its userspace headers (/usr/include/linux), from Fedora's kernel-headers
# source RPM: Fedora's kernel spec leaves them out. EL10's 6.12 ones keep
# working, the kernel API only grows; these let programs use what 7.x adds.
# Fedora names them after the 7.4 series, not its point releases.
HEADERS=${HEADERS:-7.4.0-59.fc46}
HEADERS_URL=${HEADERS_URL:-https://kojipkgs.fedoraproject.org/packages/kernel-headers/${HEADERS%-*}/${HEADERS##*-}/src/kernel-headers-$HEADERS.src.rpm}
HEADERS_CACHE=${KERNEL_CACHE:-$HOME/.cache/bayu-kernel}/headers-$HEADERS.$BUILD
mkdir -p "$HEADERS_CACHE"
if ! compgen -G "$HEADERS_CACHE/kernel-headers-*.rpm" >/dev/null; then
  hwork=$(mktemp -d)
  curl -fL -o "$hwork/kernel-headers.src.rpm" "$HEADERS_URL"
  podman run --rm -v "$hwork":/work:Z -e DIST="$DIST" "${BUILDER_IMAGE:-igos-builder}" bash -euc '
    rpm -i --define "_topdir /tmp/top" /work/kernel-headers.src.rpm
    dnf -y -q builddep /tmp/top/SPECS/kernel-headers.spec
    rpmbuild -bb /tmp/top/SPECS/kernel-headers.spec --define "_topdir /tmp/top" --define "dist $DIST"
    cp /tmp/top/RPMS/*/*.rpm /work/'
  cp "$hwork"/kernel-*headers-*.rpm "$HEADERS_CACHE/"
  rm -rf "$hwork"
fi
cp "$HEADERS_CACHE"/kernel-*headers-*.rpm "$ROOT/out/repo/"
# Its whole config, kept in the repository next to kernel-local: what changes
# from one kernel to the next shows in git.
podman run --rm -v "$CACHE":/kernel:ro,Z "${BUILDER_IMAGE:-igos-builder}" bash -c \
  "rpm2archive - < \$(ls /kernel/kernel-core-*.rpm | head -1) | tar xzO --wildcards './lib/modules/*/config'" \
  > "$ROOT/packaging/kernel/config-x86_64"
# And what its devices need from the repositories, for Settings > Drivers &
# Hardware (driver-db.sh), kept beside it too; bayu-desktop installs it.
"$ROOT/packaging/kernel/driver-db.sh" "$CACHE" > "$ROOT/packaging/kernel/drivers.db"
podman run --rm -v "$ROOT/out/repo":/repo:Z "${BUILDER_IMAGE:-igos-builder}" createrepo_c -q --update /repo
ls -l "$CACHE" "$HEADERS_CACHE"
END_EPOCH=$(date +%s)
END_TIME=$(TZ=Asia/Jakarta date '+%Y-%m-%d %H:%M:%S WIB')
ELAPSED=$((END_EPOCH - START_EPOCH))
printf 'Build started : %s\n' "$START_TIME"
printf 'Build finished: %s\n' "$END_TIME"
printf 'Elapsed time  : %02d:%02d:%02d (%d s)\n' $((ELAPSED/3600)) $(((ELAPSED%3600)/60)) $((ELAPSED%60)) "$ELAPSED"
