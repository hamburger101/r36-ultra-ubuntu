#!/usr/bin/env bash
# Stage 1 — fetch only the board/config parts of Hardkernel's odroidgoa U-Boot
# source and find what triggers the storage-writing commands seen in uboot.img.
set -euo pipefail
WORK="${WORK:-$HOME/r36-build}"
cd "$WORK/sources"
if [[ ! -d hk-uboot/.git ]]; then
  git clone -q --filter=blob:none --no-checkout --depth=1 -b odroidgoA-v2017.09 \
    https://github.com/hardkernel/u-boot.git hk-uboot
fi
git -C hk-uboot sparse-checkout set --no-cone '/board/hardkernel/' '/board/rockchip/' \
  '/include/configs/' '/configs/odroidgoa_defconfig' '/cmd/' '/arch/arm/mach-rockchip/' \
  '/arch/arm/dts/' '/drivers/mmc/' '/common/'
git -C hk-uboot checkout -q
echo "hk-uboot https://github.com/hardkernel/u-boot.git $(git -C hk-uboot rev-parse HEAD) branch=odroidgoA-v2017.09" >> PINNED.txt
cd hk-uboot
for s in 'ums mmc 0' 'mmc erase 0x1 0x7FFF' 'uboot-fsp.txt' 'spi_upgrade_from_sd' 'rkimgtest mmc 1' 'RKIMG_BOOTCOMMAND' 'saveenv' 'env_save()' 'run_command("mmc write'; do
  echo "===== $s"
  grep -rn --include='*.[ch]' -F "$s" board include/configs cmd arch/arm/mach-rockchip common 2>/dev/null | grep -v '^common/env_' | head -12
done
echo "===== mmc aliases in odroidgoa U-Boot DT"
grep -n -A8 'aliases' arch/arm/dts/rk3326-odroidgo*.dts* 2>/dev/null | grep -i mmc
