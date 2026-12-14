#!/usr/bin/env bash
# Stage 1 — where does the ArkOS4Clone U-Boot store its environment, and which
# commands could write to storage? Read-only analysis of the published binary.
set -euo pipefail
U="${WORK:-$HOME/r36-build}/sources/arkos4clone/uboot/uboot.img"
echo "--- env driver names / locations"
strings -n 3 "$U" | grep -E "^(MMC|FAT|EXT4|SPI Flash|NAND|Nowhere|nowhere|eMMC|UBI|Remote)$" | sort | uniq -c
strings -n 6 "$U" | grep -iE "env.*(mmc|fat|offset|partition|nowhere)|(mmc|fat).*env" | sort -u | head -30
echo "--- write-capable commands compiled in"
strings -n 4 "$U" | grep -E "^(saveenv|env save|mmc write|mmc erase|gpt write|ums|fastboot|rockusb|fatwrite|ext4write|rkimgtest|odroidtest)( |$|.*- )" | sort -u | head -30
echo "--- does cfgload / boot.ini code call saveenv?"
strings -n 4 "$U" | grep -n -iE "cfgload|boot\.ini|saveenv" | head -30
echo "--- default env (full)"
strings -n 4 "$U" | grep -E "^[a-z_]+=.*" | head -60
