#!/usr/bin/env bash
# Stage 1 — list SDIO IDs, firmware files and target kernels claimed by each
# RK915 driver candidate. Read-only.
set -uo pipefail
cd "${WORK:-$HOME/r36-build}/sources"
for d in rk915-sunshineinabox rk915-rei512 sv6160-rk915; do
  echo "== $d  last commit $(git -C "$d" log -1 --format=%cs)  ($(find "$d" -name '*.c' | wc -l) .c files)"
  ls "$d" | head -20 | sed 's/^/   /'
  echo "  -- SDIO id tables / vendor/device defines:"
  grep -rnE 'SDIO_DEVICE\(|SDIO_VENDOR_ID|SDIO_DEVICE_ID|0x[0-9a-fA-F]{4}, *0x[0-9a-fA-F]{4}' "$d" --include='*.[ch]' | head -8
  echo "  -- firmware file names:"
  grep -rhoE '"[A-Za-z0-9_./-]*\.(bin|fw|img)"' "$d" --include='*.[ch]' | sort -u | head -8
  echo "  -- firmware files shipped:"
  find "$d" -type f \( -name '*.bin' -o -name '*.fw' \) | head -5
  echo "  -- README kernel/status lines:"
  grep -ihE 'kernel|status|working|tested|7\.1|6\.1[0-9]' "$d"/README* 2>/dev/null | head -10
done
