#!/usr/bin/env bash
# Stage 1 — locate the exact U-Boot fork (commit 4820a71) used by ArkOS4Clone's
# uboot.img and audit its storage-writing code paths. Read-only analysis.
set -uo pipefail
WORK="${WORK:-$HOME/r36-build}"
cd "$WORK/sources"
echo "== recovery trigger condition (hardkernel upstream)"
sed -n 20,45p hk-uboot/board/rockchip/odroidgoa/odroidgoa_recovery.c
echo "== upstream mmc aliases"
grep -rln odroidgo hk-uboot/arch/arm/dts 2>/dev/null | head
for f in $(grep -rln odroidgo hk-uboot/arch/arm/dts 2>/dev/null | head -3); do grep -n -A8 'aliases' "$f" | grep -i mmc; done

for repo in christianhaitian/RG351MP-u-boot christianhaitian/u-boot lcdyk0517/u-boot AeolusUX/u-boot; do
  d="fork-$(echo $repo | tr / _)"
  echo "== try $repo"
  if [[ ! -d $d/.git ]]; then
    git clone -q --filter=blob:none --no-checkout "https://github.com/$repo.git" "$d" 2>/dev/null || { echo "  (not available)"; continue; }
  fi
  if git -C "$d" cat-file -e 4820a71^{commit} 2>/dev/null; then
    echo "  FOUND commit 4820a71 in $repo"
    git -C "$d" log -1 --format='  %H %ad %s' 4820a71
    git -C "$d" branch -r --contains 4820a71 | head -3
    echo "$d https://github.com/$repo.git $(git -C "$d" rev-parse 4820a71) (commit of ArkOS4Clone uboot.img)" >> PINNED.txt
    git -C "$d" checkout -q 4820a71 -- board include/configs configs cmd arch/arm/mach-rockchip arch/arm/dts 2>/dev/null
    echo "  -- uboot-fsp.txt writer:"
    grep -rn -F 'uboot-fsp' "$d/board" "$d/cmd" "$d/arch/arm/mach-rockchip" 2>/dev/null | head
    f=$(grep -rln -F 'uboot-fsp' "$d/board" "$d/cmd" "$d/arch/arm/mach-rockchip" 2>/dev/null | head -1)
    [[ -n $f ]] && grep -n -B25 -A5 -F 'uboot-fsp' "$f" | head -60
    echo "  -- env config:"
    grep -hE 'ENV_IS|ENV_OFFSET|MMC_ENV_DEV|SD_BOOT' "$d"/configs/odroidgoa*_defconfig "$d"/include/configs/odroidgoa.h 2>/dev/null | sort -u
    echo "  -- other mmc write/erase/saveenv in board code:"
    grep -rnE 'mmc (write|erase)|saveenv|env_save\(|ums mmc' "$d/board" 2>/dev/null | head
    break
  else
    echo "  commit 4820a71 not in $repo"
  fi
done
