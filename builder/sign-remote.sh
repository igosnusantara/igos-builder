#!/usr/bin/env bash
# Signs RPMs directly on a remote repo server over SSH (no rsync/download).
# The private GPG key is piped over stdin into a temporary GNUPGHOME on the
# remote host and deleted automatically when the script exits.
#
#   sign-remote.sh [REMOTE_DIR]
#   REMOTE_HOST=repo                   SSH host alias (default: repo)
#   REMOTE_DIR=/var/www/html/26/ign    remote repo directory
#   KEY_FILE=/home/key/IGN-REPO-private.asc
#   BAYU_REPO_GPG_KEY=...              optional; overrides KEY_FILE
set -Eeuo pipefail

if [[ $# -eq 0 || ${1:-} == "--info" ]]; then
  cat <<'EOF'
sign-remote.sh - Menandatangani RPM langsung di server repo remote via SSH
                 tanpa download/upload file RPM.

Alur kerja:
  1. Mengirim private key GPG lewat SSH stdin ke GNUPGHOME sementara di server.
  2. Menjalankan rpmsign --addsign untuk setiap *.rpm yang belum ter-sign.
  3. Memperbarui metadata repodata/ (createrepo_c --update) jika ada.
  4. Menghapus GNUPGHOME sementara secara otomatis saat selesai.

Syarat di server remote:
  - Terpasang rpm-sign, gnupg2, dan createrepo_c.
  - User SSH memiliki izin tulis (atau sudo) ke REMOTE_DIR.

Variabel lingkungan:
  REMOTE_HOST        Host SSH tujuan (default: repo)
  REMOTE_DIR         Direktori repo remote (default: /var/www/html/26/ign)
  KEY_FILE           Lokasi private key GPG (default: /home/key/IGN-REPO-private.asc)
  BAYU_REPO_GPG_KEY  Isi private key GPG (opsional; menimpa KEY_FILE)

Contoh pemakaian:
  ./builder/sign-remote.sh --info
  ./builder/sign-remote.sh /var/www/html/26/ign
  REMOTE_HOST=repo ./builder/sign-remote.sh /var/www/html/26/ign/kernel-7.4.0
  KEY_FILE=/path/ke/key.asc ./builder/sign-remote.sh /var/www/html/26/devel
EOF
  exit 0
fi

REMOTE_HOST=${REMOTE_HOST:-repo}
REMOTE_DIR=${1:-${REMOTE_DIR:-/var/www/html/26/ign}}
KEY_FILE=${KEY_FILE:-/home/key/IGN-REPO-private.asc}

if [[ -z ${BAYU_REPO_GPG_KEY:-} ]]; then
  [[ -f $KEY_FILE ]] || { echo "Key file not found: $KEY_FILE" >&2; exit 1; }
  BAYU_REPO_GPG_KEY=$(cat "$KEY_FILE")
fi

echo "Signing RPMs directly on $REMOTE_HOST:$REMOTE_DIR ..."
read -r -d '' REMOTE_SCRIPT <<'EOF' || true
set -Eeuo pipefail
dir=$1
[[ -d $dir ]] || { echo "Remote directory not found: $dir" >&2; exit 1; }

GNUPGHOME=$(mktemp -d)
export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT

gpg --batch --quiet --import
key=$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^fpr/ {print $10; exit}')
[[ -n $key ]] || { echo "No secret GPG key imported" >&2; exit 1; }

shopt -s nullglob
signed=0
for rpm in "$dir"/*.rpm; do
  [[ $(rpm -qp --qf '%{SIGPGP:pgpsig}%{RSAHEADER:pgpsig}' "$rpm" 2>/dev/null) == *"Key ID"* ]] && continue
  rpmsign --addsign --define "_gpg_name $key" "$rpm" >/dev/null 2>&1
  signed=$((signed + 1))
done
if [[ -d $dir/repodata ]]; then
  if [[ -w $dir ]]; then
    createrepo_c -q --update "$dir"
  elif sudo -n true 2>/dev/null; then
    sudo -n createrepo_c -q --update "$dir"
  else
    echo "WARNING: no write permission for $dir/repodata; run manually: ssh -t repo 'sudo createrepo_c --update $dir'" >&2
  fi
fi
echo "Signed $signed RPMs in $dir"
EOF

printf '%s' "$BAYU_REPO_GPG_KEY" | ssh "$REMOTE_HOST" "bash -c $(printf '%q' "$REMOTE_SCRIPT") -- $(printf '%q' "$REMOTE_DIR")"
