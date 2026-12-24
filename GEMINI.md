# IGOS Nusantara 26 (IGN26) — `igos-builder`

## Tujuan Proyek
Membangun dan mempublikasikan Live ISO harian (*nightly*) IGOS Nusantara 26 berbasis AlmaLinux 10 (`x86-64-v3`, `RELEASEVER=10`) dengan lingkungan desktop BAYU (`ISO_LABEL=IGOS-26-BAYU`, `LANG=id_ID.UTF-8`, `Asia/Jakarta`, user live `igos` autologin).

## Infrastruktur & Repo Penting
- Repo Bayu/Builder: `/home/github/igos-nusantara/bayu` (`main`).
- R2 Nightly ISO: `https://r2.igos-nusantara.or.id/iso/nightly/` (`r2:repo/`).
- R2 Repo RPM: `https://r2.igos-nusantara.or.id/26/bayu/`.
- Public GPG Key: `https://r2.igos-nusantara.or.id/26/RPM-GPG-KEY-IGN-REPO`.
- Server Repo Mirror: `igos@103.175.219.85` (`/var/www/html/26/bayu`).

## Stack & Alur Build Singkat
- Build RPM di container AlmaLinux 10 (`podman`), ditandatangani GPG via `BAYU_REPO_GPG_KEY` (CI GitHub Actions non-interaktif).
- Kernel kustom: basis SRPM Fedora 44 (`7.3.1-200.fc44`) di-rebuild untuk EL10.
- Live ISO: `dnf --installroot` → `dracut --no-hostonly --add dmsquash-live --omit plymouth` → `mksquashfs -comp zstd` → `grub2-mkrescue` (BIOS+UEFI) → `implantisomd5`.
- Upload R2: `rclone` (`ign26-bayu-harian-YYYYMMDD-HHMM.iso` + `.sha256`, rotasi 14 hari, symlink/copy ke `ign26-bayu-harian-latest.iso`).

## Aturan Kerja untuk `agy` (Wajib)
- **Hemat Token:** Jangan memindai direktori induk, `components/`, `out/`, `build/`, `.cache/`, atau file biner (`.iso`, `.rpm`, `.tar*`, `.log`).
- **Keamanan:** Jangan pernah membaca, mencetak, atau memodifikasi file kunci/kredensial (`*.asc`, `*.gpg`, `*.key`, `.gnupg*`).
- **Perintah Sistem:** Selalu minta konfirmasi sebelum menjalankan perintah destruktif atau berhak akses tinggi (`sudo`, `rm -rf`, manipulasi loop device/partisi).
- **Kompatibilitas CI:** Jangan ubah alur signing non-interaktif (`BAYU_REPO_GPG_KEY`) yang dipakai GitHub Actions; jadikan opsi YubiKey/`gpg-agent` bersifat opsional.
