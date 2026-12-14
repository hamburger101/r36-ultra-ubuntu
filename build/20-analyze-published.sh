#!/usr/bin/env bash
# Stage 1 — read-only analysis of published files (DTBs, U-Boot images).
# Output: ~/r36-build/analysis/  (decompiled DTS, U-Boot strings, summaries)
set -euo pipefail
WORK="${WORK:-$HOME/r36-build}"
SRC="$WORK/sources"
OUT="$WORK/analysis"
mkdir -p "$OUT"
A="$SRC/arkos4clone"

echo "== Decompile ArkOS4Clone R36 Ultra DTBs"
dtc -q -I dtb -O dts -o "$OUT/r36ultra-arkos4clone-4.4.dts"  "$A/boot/dArkOS/consoles/r36ultra/rk3326-r36ultra-linux.dtb"
dtc -q -I dtb -O dts -o "$OUT/r36ultra-arkos4clone-5.10.dts" "$A/boot/dArkOS/consoles/r36ultra/5.10/rk3326-r36ultra-linux.dtb"
cp "$A/boot/dArkOS/consoles/r36ultra/boot.ini" "$OUT/boot.ini.arkos4clone"
wc -l "$OUT"/*.dts

echo "== U-Boot images: type, size, version strings, env/boot-order hints"
for f in idbloader.img uboot.img trust.img; do
  p="$A/uboot/$f"
  echo "--- $f ($(stat -c %s "$p") bytes): $(file -b "$p")"
done > "$OUT/uboot-summary.txt"
{
  echo "--- uboot.img version strings"
  strings -n 8 "$A/uboot/uboot.img" | grep -E "U-Boot 20[0-9]{2}|odroid|rk3326|CONFIG_ENV|env_|saveenv|bootcmd=|boot_targets|distro_bootcmd|boot\.ini|mmc dev|mmcblk" | sort -u | head -80
  echo "--- uboot.img default environment (lines with =)"
  strings -n 6 "$A/uboot/uboot.img" | grep -E "^(bootcmd|boot_targets|bootdelay|preboot|scriptaddr|fdtfile|env|ini|boot_ini|loadaddr|bootargs)[a-z_]*=" | head -40
  echo "--- environment storage hints"
  strings -n 6 "$A/uboot/uboot.img" | grep -iE "Saving Environment|Loading Environment|\*\*\* Warning - bad CRC|env_mmc|ENV_IS|Using default environment" | sort -u
  echo "--- idbloader strings"
  strings -n 8 "$A/uboot/idbloader.img" | grep -iE "ddr|version|boot|sdmmc|emmc|mmc|SPL|TPL|Loader" | sort -u | head -40
  echo "--- trust strings"
  strings -n 8 "$A/uboot/trust.img" | grep -iE "BL31|version|NOTICE|v[0-9]\.[0-9]" | sort -u | head -20
} >> "$OUT/uboot-summary.txt"
cat "$OUT/uboot-summary.txt"
