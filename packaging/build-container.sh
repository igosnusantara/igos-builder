#!/usr/bin/env bash
# Builds the lightweight igos-builder container image (AlmaLinux 10 with RPM,
# repo, and image tools; no BAYU Desktop build dependencies).
set -Eeuo pipefail
ROOT=$(realpath "$(dirname "$0")/..")
IMAGE=${BUILDER_IMAGE:-igos-builder}
podman build -t "$IMAGE" \
  ${ALMA_MIRROR:+--build-arg ALMA_MIRROR=$ALMA_MIRROR} \
  ${EPEL_MIRROR:+--build-arg EPEL_MIRROR=$EPEL_MIRROR} \
  -f "$ROOT/packaging/Containerfile" "$ROOT/packaging"
