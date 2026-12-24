#!/usr/bin/env bash
# Uploads an ISO built by igos-builder to R2 under repo/iso/nightly/ as
# <PREFIX>-<timestamp>.iso (WIB) and copies it to <PREFIX>-latest.iso, then
# rebuilds the index.html pages under repo/iso. R2 has no symlinks: latest is
# a server-side copy, not a second upload. Each ISO has a <name>.sha256 next to
# it. Timestamped ISOs older than KEEP_DAYS are deleted.
# Needs an rclone remote "r2" (RCLONE_CONFIG_R2_* variables, see release.yml).
#   publish-nightly.sh [ISO]
#   publish-nightly.sh --prune NAME   deletes timestamped ISOs up to NAME
#                                     (<PREFIX>-<timestamp>.iso) and their .sha256
#   PROFILE=base|server|igos|almalinux   selects default ISO and PREFIX
#   PREFIX=ign26-bayu-harian             override uploaded filename prefix
#   KEEP_DAYS=14
set -Eeuo pipefail
ROOT=$(realpath "$(dirname "$0")/..")
PROFILE=${PROFILE:-igos}
PROF_FILE="$ROOT/builder/profiles/$PROFILE/profile.conf"
IMAGE_NAME=igos-bayu
[[ -f $PROF_FILE ]] && IMAGE_NAME=$(sed -n 's/^IMAGE_NAME=//p' "$PROF_FILE")
case $PROFILE in
  igos)      DEFAULT_PREFIX=ign26-bayu-harian ;;
  base)      DEFAULT_PREFIX=ign26-base-harian ;;
  server)    DEFAULT_PREFIX=ign26-server-harian ;;
  almalinux) DEFAULT_PREFIX=alma10-bayu-harian ;;
  *)         DEFAULT_PREFIX=ign26-${PROFILE}-harian ;;
esac
PREFIX=${PREFIX:-$DEFAULT_PREFIX}
PRUNE=
[[ ${1:-} == --prune ]] && PRUNE=${2:?--prune takes the last ISO to delete} && shift 2
ISO=${1:-$ROOT/out/$IMAGE_NAME-live.iso}
DIR=r2:repo/iso/nightly
NAME=$PREFIX-$(TZ=Asia/Jakarta date +%Y%m%d-%H%M).iso
LATEST=$PREFIX-latest.iso
idx=$(mktemp -d) && trap 'rm -rf "$idx"' EXIT

if [[ -n $PRUNE ]]; then
  [[ $PRUNE =~ ^${PREFIX}-[0-9]{8}-[0-9]{4}\.iso$ ]] || { echo "not a nightly ISO for $PREFIX: $PRUNE" >&2; exit 1; }
  "$ROOT/builder/rclone.sh" lsf "$DIR" --files-only --include "${PREFIX}-2*.iso" |
    while read -r iso; do [[ $iso > $PRUNE ]] || printf '%s\n%s.sha256\n' "$iso" "$iso"; done > "$idx/prune"
  cat "$idx/prune"
  "$ROOT/builder/rclone.sh" delete "$DIR" --files-from "$idx/prune" -v
else
LOCAL_ISO="$(dirname "$ISO")/$NAME"
if [[ $(realpath "$ISO") != "$(realpath -m "$LOCAL_ISO")" ]]; then
  cp -f --reflink=auto "$ISO" "$LOCAL_ISO"
fi
sum=$(sha256sum "$LOCAL_ISO" | cut -d' ' -f1)
echo "$sum  $NAME" > "$idx/$NAME.sha256"
echo "$sum  $LATEST" > "$idx/$LATEST.sha256"
"$ROOT/builder/rclone.sh" copyto "$LOCAL_ISO" "$DIR/$NAME" --s3-upload-concurrency 8 --progress --stats-one-line --stats 1s
"$ROOT/builder/rclone.sh" copyto "$DIR/$NAME" "$DIR/$LATEST" -v
"$ROOT/builder/rclone.sh" copy "$idx" "$DIR" --include '*.sha256' -v
# ign-26-harian-latest.iso: legacy name before ign26-bayu-harian-*.
if [[ $PREFIX == ign26-bayu-harian ]]; then
  "$ROOT/builder/rclone.sh" delete "$DIR" --include ign-26-harian-latest.iso -v
fi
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
[[ -n $PRUNE ]] && echo "Deleted the nightly ISOs up to $PRUNE" || echo "Published $DIR/$NAME and $DIR/$LATEST"
