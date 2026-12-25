# igos-builder

**igos-builder** adalah repositori *build pipeline* dan *ISO compose* untuk meracik berbagai varian **IGOS Nusantara 26 (IGN26)** berbasis **AlmaLinux 10.3** dengan **Linux kernel 7.4 (`.ign26`)** — meliputi varian **Base/Core**, **Server Installer**, dan **IGN26 Desktop (BAYU)**.

Repositori ini difokuskan khusus untuk:
- menyusun *live ISO* dan *disk image* (`.qcow2`) multi-varian IGN26;
- membangun kernel kustom 7.4 (`.ign26`), `kernel-headers`, `akmod-wl`, dan `usb_modeswitch`;
- mengelola profil, *kickstart*, pengujian installer, dan publikasi ISO harian (*nightly*) ke Cloudflare R2.

Untuk varian desktop, paket **BAYU Desktop** tidak dibangun dari source di repositori ini, melainkan ditarik langsung dari repositori eksternal:
- **Repo BAYU Desktop**: `https://repo.igos-nusantara.or.id/26/bayu/`

---

## Atribusi & Pemisahan Repositori

Fondasi awal **igos-builder** berasal dari repositori **[igos-nusantara/bayu](https://github.com/igos-nusantara/bayu/)** yang dikembangkan oleh **`anak10thn`**.

Tujuan igos-builder adalah:
1. Pengembangan fitur, UI, dan komponen **BAYU Desktop** oleh `anak10thn` tetap fokus dan tidak terganggu di repositori aslinya (`https://github.com/igos-nusantara/bayu/`).
2. Pekerjaan meracik, menguji, dan menerbitkan berbagai varian ISO **IGOS Nusantara 26** (seperti Base/Core, Server Installer, dan varian lainnya) dapat berjalan mandiri di **`https://github.com/igosnusantara/igos-builder/`** Sedangkan untuk proses build iso IGN26 Bayu akan mengambil paket BAYU Desktop yang sudah terbit di `https://repo.igos-nusantara.or.id/26/bayu/`.

---

## Status Profil & Daftar Paket

| Profil | Atribut | Nilai |
|---|---|---|
| **minimal** | Folder & Config | `builder/profiles/minimal/profile.conf` |
| | IMAGE_NAME | `ign26-minimal` |
| | Output build-iso.sh | `out/ign26-minimal.iso` |
| | Output publish-nightly.sh | `ign26-minimal-harian-YYYYMMDD-HHMM.iso` |
| | Paket Utama / Keterangan | Headless minimal (`@core`, `kernel`, `ign-release`, `ign-config`, `openssh-server`, dll.; `ISO_PACKAGES=""`) |
| ────────── | ────────────────────────── | ────────────────────────────────────────────────── |
| **boot** | Folder & Config | `builder/profiles/boot/profile.conf` |
| | IMAGE_NAME | `ign26-boot` |
| | Output build-iso.sh | `out/ign26-boot.iso` |
| | Output publish-nightly.sh | `ign26-boot-harian-YYYYMMDD-HHMM.iso` |
| | Paket Utama / Keterangan | Boot / netinstall TUI (`@core`, `kernel`, `NetworkManager`, `openssh-server`, `ISO_PACKAGES="anaconda-tui"`) |
| ────────── | ────────────────────────── | ────────────────────────────────────────────────── |
| **dvd** | Folder & Config | `builder/profiles/dvd/profile.conf` |
| | IMAGE_NAME | `ign26-dvd` |
| | Output build-iso.sh | `out/ign26-dvd.iso` |
| | Output publish-nightly.sh | `ign26-dvd-harian-YYYYMMDD-HHMM.iso` |
| | Paket Utama / Keterangan | Installer penuh TUI (`@core`, `kernel`, `firewalld`, `dnf-plugins-core`, tools jaringan/CLI, `ISO_PACKAGES="anaconda-tui"`) |
| ────────── | ────────────────────────── | ────────────────────────────────────────────────── |
| **server** | Folder & Config | `builder/profiles/server/profile.conf` |
| | IMAGE_NAME | `ign26-server` |
| | Output build-iso.sh | `out/ign26-server.iso` |
| | Output publish-nightly.sh | `ign26-server-harian-YYYYMMDD-HHMM.iso` |
| | Paket Utama / Keterangan | Server installer TUI (`@core`, `kernel`, `firewalld`, `dnf-plugins-core`, tools server, `ISO_PACKAGES="anaconda-tui"`) |
| ────────── | ────────────────────────── | ────────────────────────────────────────────────── |
| **bayu-mini** *(default)* | Folder & Config | `builder/profiles/bayu-mini/profile.conf` |
| | IMAGE_NAME | `ign26-bayu-mini` |
| | Output build-iso.sh | `out/ign26-bayu-mini-live.iso` |
| | Output publish-nightly.sh | `ign26-bayu-mini-live-harian-YYYYMMDD-HHMM.iso` |
| | Paket Utama / Keterangan | Desktop BAYU mini + `lapis` + driver Wi-Fi + `ISO_PACKAGES="nabau ntfsprogs"` |
| ────────── | ────────────────────────── | ────────────────────────────────────────────────── |
| **bayu-besar** | Folder & Config | `builder/profiles/bayu-besar/profile.conf` |
| | IMAGE_NAME | `ign26-bayu-besar` |
| | Output build-iso.sh | `out/ign26-bayu-besar-live.iso` |
| | Output publish-nightly.sh | `ign26-bayu-besar-live-harian-YYYYMMDD-HHMM.iso` |
| | Paket Utama / Keterangan | Desktop BAYU + `lapis` + `firefox` & `libreoffice` + `ISO_PACKAGES="nabau"` |

---

## Struktur Repositori

| Path | Fungsi |
|---|---|
| `builder/` | Skrip pembuatan ISO (`build-iso.sh`), disk image (`build-image.sh`), VM QEMU (`run-vm.sh`), publikasi R2 (`publish-nightly.sh`, `publish-repo.sh`), dan profil varian (`builder/profiles/`) |
| `packaging/` | Container builder (`Containerfile`, `build-container.sh`), kernel 7.4 `.ign26` (`packaging/kernel/`), `akmod-wl` (`packaging/wl/`), `usb_modeswitch` (`packaging/usb-modeswitch/`), dan `lapis` (`fetch-lapis.sh`) |
| `tests/installer/` | Pengujian *end-to-end* installer pada ISO menggunakan QEMU/KVM (`e2e.py`) |
| `.github/workflows/` | Otomatisasi CI: build ISO multi-varian (`release.yml`), pantau kernel Koji (`kernel.yml`), prune nightly (`prune-nightly.yml`), dan mirror image Android (`android-mirror.yml`) |

---

## Kebutuhan

- Host Linux dengan **Podman** (semua build berjalan di dalam container `igos-builder` berbasis AlmaLinux 10, sehingga distro host bebas).
- **`sudo`** untuk pembuatan ISO dan disk image (*loop device* dan container *privileged*).
- **KVM & QEMU** untuk menjalankan/menguji hasil ISO dan image (`make iso-vm`, `make vm`, `make e2e`, `make kernel-test`).
- Prosesor target **x86-64-v3** (AVX2: Intel Haswell / AMD Excavator ke atas), sesuai basis AlmaLinux 10.

---

## Cara Build Cepat

`Makefile` menjalankan skrip yang sama dan dalam urutan yang sama dengan `.github/workflows/release.yml` (lihat [docs/building.md](docs/building.md) untuk detail lengkap):

```shell
# 1. Siapkan container builder, kernel 7.4 (.ign26), wl, usb_modeswitch, uji kernel, dan lapis
make packages

# 2. Bangun ISO sesuai varian yang diinginkan:
make iso PROFILE=bayu-mini   # -> out/ign26-bayu-mini-live.iso (default)
make iso PROFILE=bayu-besar  # -> out/ign26-bayu-besar-live.iso

make iso PROFILE=boot        # -> out/ign26-boot.iso
make iso PROFILE=dvd         # -> out/ign26-dvd.iso
make iso PROFILE=minimal     # -> out/ign26-minimal.iso
make iso PROFILE=server      # -> out/ign26-server.iso

# 3. Build sekaligus (packages + iso) dalam satu perintah:
make all PROFILE=bayu-mini

# 4. Opsi target & variabel lainnya:
make image PROFILE=bayu-mini                   # bangun disk image .qcow2
make iso-vm PROFILE=bayu-mini                  # uji boot ISO dengan UEFI di QEMU
make vm PROFILE=bayu-mini                      # jalankan disk image .qcow2 di QEMU
make iso PROFILE=boot ISO=out/custom-boot.iso  # tentukan path output ISO kustom
make e2e PROFILE=bayu-mini SCENARIOS="..."     # jalankan pengujian installer end-to-end
make sign                                      # tanda tangani out/repo (BAYU_REPO_GPG_KEY)
make serve                                     # sajikan out/repo lewat HTTP lokal
make builder BUILDER_IMAGE=igos-builder        # bangun image container Podman kustom
make clean                                     # hapus direktori out/

# 5. Pakai parameter kompresi dan mode minimal
cd /home/github/igosnusantara/igos-builder

# Default (zstd — build lebih cepat)
make iso PROFILE=bayu-besar

# Atau ukuran ISO lebih kecil (xz -Xbcj x86)
SQUASHFS_COMP=xz make iso PROFILE=bayu-besar

# Atau paling ringkas (nodocs + en:id + weak_deps=False + xz -Xbcj x86)
MINIMAL_MODE=yes SQUASHFS_COMP=xz make iso PROFILE=bayu-besar

```

---

## Kernel & Pemantauan Koji

Build harian IGN26 menggunakan **Linux kernel 7.4** dari Fedora Koji (saat ini `kernel-7.4.0-59.fc46` dan `kernel-headers-7.4.0-59.fc46`) yang dikompilasi ulang untuk **AlmaLinux 10.3** dengan suffix **`.ign26`** (`kernel-7.4.0-59.ign26.<arch>.rpm`), `kernel-local` (*binder*, PSI, driver Wi-Fi USB, `applespi`), dan patch audio MacBook (`cs8409-macbookpro.patch`).

Workflow [.github/workflows/kernel.yml](.github/workflows/kernel.yml) memeriksa secara periodik ke [Fedora Koji (`packageID=8`)](https://koji.fedoraproject.org/koji/packageinfo?packageID=8) untuk mendeteksi versi kernel stabil berikutnya.
