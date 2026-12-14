#!/usr/bin/env bash
# Stage 1 — print the hardware-relevant nodes of a decompiled DTS (read-only).
# Usage: 22-extract-nodes.sh <file.dts> [extra-pattern]
set -euo pipefail
f=$1
# print a node block starting at a line matching the pattern, up to its matching close brace
block() {
  awk -v pat="$1" '
    !on && $0 ~ pat {on=1; depth=0}
    on { print; n=gsub(/[{]/,"{"); m=gsub(/\}/,"}"); depth+=n-m; if (depth<=0 && (n||m)) {on=0; print "----"} }
  ' "$f"
}
echo "### model/compatible";       grep -m3 -E '^[[:space:]]*(model|compatible) =' "$f"
echo "### joypad";                 block '^[[:space:]]*(odroidgo[23]?-joypad|joypad|singleadc-joypad|r36s-joypad|gpio-keys|adc-keys|rk-adc-key)[^;]*[{]'
echo "### panel / dsi";            block '^[[:space:]]*panel@0 [{]'
echo "### sound";                  block '^[[:space:]]*(rk817-sound|sound|spk-amp|rk817-codec|codec) [{]'
echo "### sdio / wifi";            block '^[[:space:]]*(sdio-pwrseq|wireless-wlan|wifi|rk915)[^;]*[{]'
echo "### battery";                block '^[[:space:]]*battery [{]'
echo "### backlight";              block '^[[:space:]]*backlight [{]'
echo "### leds";                   block '^[[:space:]]*(leds|gpio-leds) [{]'
echo "### aliases";                block '^[[:space:]]*aliases [{]'
echo "### emmc/sdmmc nodes";       grep -nE 'dwmmc@ff3[789]0000 [{]|mmc@ff3[789]0000 [{]' "$f" || true
