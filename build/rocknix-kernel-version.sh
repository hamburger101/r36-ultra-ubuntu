#!/usr/bin/env bash
# Print the Linux version ROCKNIX's kernel package uses for RK3326.
# Usage: rocknix-kernel-version.sh <rocknix checkout>
set -euo pipefail
mk="$1/projects/ROCKNIX/packages/linux/package.mk"
[[ -f $mk ]] || { echo "missing $mk" >&2; exit 1; }
# package.mk has per-device cases; prefer an RK3326 case, else the default.
awk '
  /case .*DEVICE/ {incase=1}
  incase && /RK3326/ {want=1}
  want && /PKG_VERSION=/ {gsub(/.*PKG_VERSION="?|".*/,""); print; exit}
  incase && /esac/ {incase=0; want=0}
' "$mk" | grep . || \
awk '/^[[:space:]]*PKG_VERSION=/ {gsub(/.*PKG_VERSION="?|".*/,""); print; exit}' "$mk"
