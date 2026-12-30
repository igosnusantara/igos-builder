# Building with igos-builder

Everything `igos-builder` produces is built from this repository with `make`.
Each target runs one of the scripts in `packaging/` and `builder/`; the
workflow (`.github/workflows/release.yml`) runs the same scripts in the same
order, so a local build matches CI.

BAYU Desktop itself is **not** built here; graphical profiles (`igos`,
`almalinux`) install `bayu-desktop`, `nabau`, etc. directly from the external
repository `https://repo.igos-nusantara.or.id/26/bayu/` maintained in
[igos-nusantara/bayu](https://github.com/igos-nusantara/bayu/).

```shell
make                  # lists the targets
make all PROFILE=base # builder + kernel packages, then the Base/Core live ISO
```

## Requirements

- A Linux host with **Podman**. Packages and images are built inside the
  AlmaLinux 10 container (`packaging/Containerfile`, image `igos-builder`),
  so the host distribution does not matter.
- **sudo** for the ISO and disk image (loop devices, a privileged container).
- **KVM** and **QEMU** to boot and test them (`make vm`, `make iso-vm`,
  `make e2e`, `make kernel-test`).

## Outputs

| Path | What |
|---|---|
| `out/repo/` | Local dnf repository of kernel & companion RPMs built here: `kernel`, `kernel-headers`, `akmod-wl`, `usb_modeswitch`, `lapis` |
| `out/ign26-base-live.iso` | Live ISO for `PROFILE=base` (Base/Core) |
| `out/ign26-server-live.iso` | Live ISO for `PROFILE=server` (Server Installer) |
| `out/igos-bayu-live.iso` | Live ISO for `PROFILE=igos` (Desktop via external BAYU repo) |
| `out/alma-bayu-live.iso` | Live ISO for `PROFILE=almalinux` |
| `out/<IMAGE_NAME>.qcow2` | Disk image built by `make image` |
| `~/.cache/bayu-kernel/`, `~/.cache/bayu-wl/`, ... | Cached kernel, `wl`, and `usb_modeswitch` builds, reused until version/cache key changes |

## Targets

### Builder & Kernel Packages

| Target | Runs | Does |
|---|---|---|
| `make builder` | `packaging/build-container.sh` | Builds the lightweight `igos-builder` Podman container image. |
| `make kernel` | `packaging/kernel/build-kernel.sh`, `packaging/wl/build-wl.sh`, `packaging/usb-modeswitch/build-usb-modeswitch.sh` | Fedora Koji kernel (7.4 series, `kernel-7.4.0-59.fc46`) rebuilt for AlmaLinux 10.3 as `kernel-7.4.0-59.ign26.<arch>.rpm` (dist `.ign26`, no `buildid`) with `packaging/kernel/kernel-local` and `cs8409-macbookpro.patch`, plus `kernel-headers-7.4.0-59.ign26.<arch>.rpm`; RPM Fusion's `wl` (dist `.ign26`); Fedora's `usb_modeswitch` (dist `.ign26`). |
| `make kernel-test` | `packaging/kernel/test-kernel.sh` | Checks the kernel build before anything uses it: config (binder, PSI), `wireless-modules.txt`, MacBook Pro keyboard/sound, `wl` & NVIDIA akmod build, and QEMU boot. |
| `make lapis` | `packaging/fetch-lapis.sh` | Adds the latest `lapis` release (for graphical profiles), verified against `SHA256SUMS`. |
| `make packages` | | `builder`, `kernel`, `kernel-test`, and `lapis`. |
| `make sign` | `builder/sign-rpms.sh` | Signs `out/repo` with the IGOS repository key (`BAYU_REPO_GPG_KEY`). |

### System Images

| Target | Runs | Does |
|---|---|---|
| `make iso` | `builder/build-iso.sh` | Builds the live ISO of `PROFILE` (`base`, `server`, `igos`, `almalinux`), using the local DNF repositories `repo-builder-lokal` (`igos-builder/out/repo`) and `repo-bayu-lokal` (`igos-bayu/out/repo`) when their `repodata` exists, plus the profile's configured repositories. These local repositories are mounted for ISO builds only. |
| `make image` | `builder/build-image.sh` | Builds a bootable qcow2 disk image of `PROFILE`. |
| `make all` | | `packages`, then `iso`. |

### Running and Testing

| Target | Runs | Does |
|---|---|---|
| `make vm` | `builder/run-vm.sh` | Boots the disk image over VNC (`VNC_ADDR`, `VNC_DISPLAY`). |
| `make iso-vm` | `UEFI=yes builder/run-vm.sh` | Boots the live ISO with UEFI firmware. |
| `make serve` | `packaging/serve-repo.sh` | Serves `out/repo` over HTTP (port 8090). |
| `make e2e` | `tests/installer/e2e.py` | Runs end-to-end installer tests in QEMU VMs. |

## Variables

| Variable | Default | For |
|---|---|---|
| `PROFILE` | `igos` | `iso`, `image`, `vm`, `iso-vm`, `e2e`: `base`, `server`, `igos`, or `almalinux` |
| `BUILDER_IMAGE` | `igos-builder` | Podman image name |
| `ISO`, `IMAGE` | from profile's `IMAGE_NAME` | Target file for `vm`, `iso-vm`, `e2e` |
| `CONFIG`, `REPOS` | from `PROFILE` | Override `profile.conf` or `repos.d` |
| `BAYU_REPO_URL` | `https://repo.igos-nusantara.or.id/26/bayu/` | Override external BAYU Desktop repo URL for the installed system |
| `DNF_OFFLINE` | `0` | `iso`: `0` online, `1` cache-first with online fallback, `2` require local `../igos-bayu/out/repo` for Bayu packages while other repos keep cache-first/fallback behavior |
| `REPO_BAYU` | `../igos-bayu/out/repo` | `iso`: override the local Bayu repository directory |
| `KERNEL`, `BUILD`, `DIST` | in `build-kernel.sh` | `kernel`: Fedora Koji kernel version, cache key, and `.ign26` dist tag |
| `WL_BUILD` | in `build-wl.sh` | `kernel`: cache key for `akmod-wl` |
| `ALMA_MIRROR`, `EPEL_MIRROR` | | `builder`: mirrors for the build container |
| `BAYU_REPO_GPG_KEY` | | `sign` |

## Changing the Kernel

- Config options go in `packaging/kernel/kernel-local`.
- Source patches go in `packaging/kernel/cs8409-macbookpro.patch`.
- Raise `BUILD` in `build-kernel.sh` to invalidate the local build cache.
- Daily/nightly builds use **Linux kernel 7.4** on an **AlmaLinux 10.3** base,
  built from Fedora Koji (`kernel-7.4.0-59.fc46` and `kernel-headers-7.4.0-59.fc46`)
  with dist `.ign26` (`kernel-7.4.0-59.ign26.x86_64.rpm`).
- `.github/workflows/kernel.yml` periodically checks
  [Fedora Koji (`packageID=8`)](https://koji.fedoraproject.org/koji/packageinfo?packageID=8)
  and opens a pull request when a newer completed stable kernel is available.
