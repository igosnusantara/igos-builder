#!/usr/bin/env bash
# Uploads an ISO built by igos-builder to R2 under repo/iso/nightly/ as
# <PREFIX>-<timestamp>.iso (WIB), then rebuilds the index.html pages under
# repo/iso. Each ISO has a <name>.sha256 next to it. Timestamped ISOs older
# than KEEP_DAYS are deleted.
# Needs an rclone remote "r2" (RCLONE_CONFIG_R2_* variables, see release.yml).
#   publish-nightly.sh [ISO]
#   publish-nightly.sh --prune NAME   deletes timestamped ISOs up to NAME
#                                     (<PREFIX>-<timestamp>.iso) and their .sha256
#   PROFILE=minimal|boot|dvd|server|bayu-mini|bayu-besar   selects default ISO and PREFIX
#   PREFIX=ign26-bayu-mini-live          override uploaded filename prefix
#   KEEP_DAYS=14
set -Eeuo pipefail
echo "Mulai proses upload..."
echo "---"
ROOT=$(realpath "$(dirname "$0")/..")
PROFILE=${PROFILE:-bayu-mini}
PROF_FILE="$ROOT/builder/profiles/$PROFILE/profile.conf"
IMAGE_NAME=ign26-bayu-mini
[[ -f $PROF_FILE ]] && IMAGE_NAME=$(sed -n 's/^IMAGE_NAME=//p' "$PROF_FILE")
case $PROFILE in
  bayu-mini|bayu|igos) DEFAULT_PREFIX=ign26-bayu-mini-live ;;
  bayu-besar)          DEFAULT_PREFIX=ign26-bayu-besar-live ;;
  boot)                DEFAULT_PREFIX=ign26-boot ;;
  dvd)                 DEFAULT_PREFIX=ign26-dvd ;;
  minimal|base)        DEFAULT_PREFIX=ign26-minimal ;;
  server)              DEFAULT_PREFIX=ign26-server ;;
  *)                   DEFAULT_PREFIX=ign26-${PROFILE} ;;
esac
PREFIX=${PREFIX:-$DEFAULT_PREFIX}
PRUNE=
[[ ${1:-} == --prune ]] && PRUNE=${2:?--prune takes the last ISO to delete} && shift 2
if [[ $IMAGE_NAME == ign26-bayu-mini || $IMAGE_NAME == ign26-bayu-besar ]]; then
  BASE_NAME=$IMAGE_NAME-live
else
  BASE_NAME=$IMAGE_NAME
fi
LATEST_BUILT=$(ls -1t "$ROOT/out/${BASE_NAME}"-2*.iso 2>/dev/null | head -1 || true)
DEFAULT_ISO=${LATEST_BUILT:-$ROOT/out/$BASE_NAME.iso}
ISO=${1:-$DEFAULT_ISO}
DIR=r2:repo/iso/nightly
if [[ $(basename "$ISO") =~ ([0-9]{8}-[0-9]{4})\.iso$ ]]; then
  TS=${BASH_REMATCH[1]}
else
  TS=$(TZ=Asia/Jakarta date +%Y%m%d-%H%M)
fi
NAME=$PREFIX-$TS.iso
idx=$(mktemp -d) && trap 'rm -rf "$idx"' EXIT

if [[ -n $PRUNE ]]; then
  [[ $PRUNE =~ ^${PREFIX}-[0-9]{8}-[0-9]{4}\.iso$ ]] || { echo "not a nightly ISO for $PREFIX: $PRUNE" >&2; exit 1; }
  "$ROOT/builder/rclone.sh" lsf "$DIR" --files-only --include "${PREFIX}-2*.iso" |
    while read -r iso; do [[ $iso > $PRUNE ]] || printf '%s\n%s.sha256\n' "$iso" "$iso"; done > "$idx/prune"
  cat "$idx/prune"
  "$ROOT/builder/rclone.sh" delete "$DIR" --files-from "$idx/prune" -v
else
if [[ $# -gt 0 ]]; then
  ISOS=("$@")
else
  mapfile -t ISOS < <(ls -1t "$ROOT"/out/ign26*.iso 2>/dev/null || true)
  [[ ${#ISOS[@]} -gt 0 ]] || { echo "Tidak ditemukan file $ROOT/out/ign26*.iso" >&2; exit 1; }
fi
for ISO in "${ISOS[@]}"; do
  BASE=$(basename "$ISO")
  if [[ $BASE =~ ([0-9]{8}-[0-9]{4})\.iso$ ]]; then
    TS=${BASH_REMATCH[1]}
    VAR=${BASE%-"$TS".iso}
  else
    TS=$(TZ=Asia/Jakarta date +%Y%m%d-%H%M)
    VAR=${BASE%.iso}
  fi
  NAME=$VAR-$TS.iso
  LOCAL_ISO="$(dirname "$ISO")/$NAME"
  echo "Menyiapkan ISO: $LOCAL_ISO (sumber: $ISO)"
  if [[ $(realpath "$ISO") != "$(realpath -m "$LOCAL_ISO")" ]]; then
    echo "Menyalin ISO ke $LOCAL_ISO..."
    cp -f --reflink=auto "$ISO" "$LOCAL_ISO"
  fi
  echo "Menghitung SHA256 $NAME..."
  sum=$(sha256sum "$LOCAL_ISO" | cut -d' ' -f1)
  echo "SHA256: $sum"
  echo "$sum  $NAME" > "$idx/$NAME.sha256"
  echo "Mengunggah $NAME ke $DIR/$NAME..."
  "$ROOT/builder/rclone.sh" copyto "$LOCAL_ISO" "$DIR/$NAME" --s3-upload-concurrency 8 -v --stats-one-line --stats 1s 2>&1 |
    while IFS= read -r line; do
      printf '\r\033[K%s' "$line"
    done
  echo
  echo "Mengunggah checksum $NAME.sha256..."
  "$ROOT/builder/rclone.sh" copyto "$idx/$NAME.sha256" "$DIR/$NAME.sha256" -v
done
echo "Membersihkan ISO nightly lama (> ${KEEP_DAYS:-14} hari)..."
"$ROOT/builder/rclone.sh" delete "$DIR" --include "${PREFIX}-2*.iso" --include "${PREFIX}-2*.iso.sha256" --min-age "${KEEP_DAYS:-14}d" -v
fi

# mkindex.py takes paths from the bucket root: put iso/ back in front.
"$ROOT/builder/rclone.sh" lsjson -R --files-only --use-server-modtime --no-mimetype r2:repo/iso |
  python3 -c 'import json, sys
entries = json.load(sys.stdin)
for e in entries:
    e["Path"] = "iso/" + e["Path"]
json.dump(entries, sys.stdout)' |
  python3 "$ROOT/builder/mkindex.py" "$idx"
# beta/ has its own, hand-made page.
"$ROOT/builder/rclone.sh" copy "$idx/iso" r2:repo/iso --filter "- /beta/index.html" --filter "+ index.html" --filter "- *" --checksum -v
[[ -n $PRUNE ]] && echo "Deleted the nightly ISOs up to $PRUNE" || echo "Published $DIR/$NAME"
