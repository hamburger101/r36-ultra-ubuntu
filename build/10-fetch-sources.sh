#!/usr/bin/env bash
# Stage 1 — download all external sources into ~/r36-build/sources and pin them.
# Writes a record of exact versions/commits to sources/PINNED.txt (also copied
# to docs/PINNED-sources.txt). Touches no disks; only creates ordinary files.
set -euo pipefail

PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
SRC="$WORK/sources"
mkdir -p "$SRC"
source "$PROJ/build/lib-space.sh"
check_space 5
cd "$SRC"
PIN="$SRC/PINNED.txt"
: > "$PIN"
echo "# Pinned sources — fetched $(date -u +%Y-%m-%dT%H:%MZ)" >> "$PIN"

# sparse_clone <name> <url> <branch-or-empty> [paths...]
sparse_clone() {
  local name=$1 url=$2 branch=$3; shift 3
  if [[ ! -d $name/.git ]]; then
    git clone --filter=blob:none --no-checkout --depth=1 ${branch:+-b "$branch"} "$url" "$name"
  fi
  if (( $# )); then
    git -C "$name" sparse-checkout set --no-cone "$@"
  fi
  git -C "$name" checkout -q
  echo "$name $url $(git -C "$name" rev-parse HEAD) branch=${branch:-default}" >> "$PIN"
}

echo "== ROCKNIX (RK3326 device files, kernel patches, drivers)"
sparse_clone rocknix https://github.com/ROCKNIX/distribution.git next \
  '/projects/ROCKNIX/devices/RK3326/' \
  '/projects/ROCKNIX/packages/linux/' \
  '/projects/ROCKNIX/packages/linux-drivers/' \
  '/projects/ROCKNIX/packages/sysutils/generic-dsi/' \
  '/projects/ROCKNIX/packages/hardware/'

echo "== Linux kernel (exact version ROCKNIX's kernel package targets)"
KVER="${KVER:-$(bash "$PROJ/build/rocknix-kernel-version.sh" "$SRC/rocknix")}"
if [[ ! $KVER =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
  echo "ERROR: could not determine kernel version (got '$KVER')" >&2; exit 1
fi
KMAJ=${KVER%%.*}
KTAR="linux-$KVER.tar.xz"
[[ -f $KTAR ]] || curl -fL -o "$KTAR" "https://cdn.kernel.org/pub/linux/kernel/v${KMAJ}.x/$KTAR"
curl -fsSL -o sha256sums.asc "https://cdn.kernel.org/pub/linux/kernel/v${KMAJ}.x/sha256sums.asc"
want=$(grep " $KTAR\$" sha256sums.asc | awk '{print $1}')
have=$(sha256sum "$KTAR" | awk '{print $1}')
if [[ -z $want || $want != "$have" ]]; then
  echo "ERROR: kernel checksum mismatch or missing (want='$want' have='$have')" >&2; exit 1
fi
echo "linux $KVER sha256=$have (matches kernel.org sha256sums.asc)" >> "$PIN"

echo "== ArkOS4Clone (R36 Ultra DTB, boot.ini, U-Boot images)"
sparse_clone arkos4clone https://github.com/lcdyk0517/arkos4clone.git '' \
  '/uboot/' '/boot/dArkOS/consoles/r36ultra/' '/scripts/' '/Changelog.md' '/README.md'

echo "== RK915 Wi-Fi driver candidates"
sparse_clone rk915-sunshineinabox https://github.com/sunshineinabox/rk915.git ''
sparse_clone rk915-rei512 https://github.com/rei512/rk915.git ''
sparse_clone sv6160-rk915 https://codeberg.org/aenertia/sv6160-rk915.git ''

echo "== Checksums of bootloader / DTB binaries"
( cd arkos4clone && find uboot boot -type f \( -name '*.img' -o -name '*.dtb' \) -exec sha256sum {} + ) \
  | sed 's/^/arkos4clone-file /' >> "$PIN"

mkdir -p "$PROJ/docs"
cp "$PIN" "$PROJ/docs/PINNED-sources.txt"
echo "Done. Pins:"
cat "$PIN"
