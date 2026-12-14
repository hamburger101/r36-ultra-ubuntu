#!/usr/bin/env bash
# Stage 1 — compare R36 Ultra hardware facts across the two ArkOS4Clone DTBs and
# ROCKNIX's eeclone.dts. Prints "bank_pin" names for every GPIO. Read-only.
set -uo pipefail
WORK="${WORK:-$HOME/r36-build}"
AN="$WORK/analysis"
RX="$WORK/sources/rocknix/projects/ROCKNIX/devices/RK3326/linux/dts/rockchip/rk3326-gameconsole-eeclone.dts"

pin() { # bank-phandle-name pinnum -> GPIOb_Xn
  local b=$1 p=$2; printf 'GPIO%s_%s%d' "$b" "$(echo ABCD | cut -c$((p/8+1)))" $((p%8)); }

decode() { # dts gpio0 gpio1 gpio2 gpio3 phandles
  local f=$1; shift
  declare -A bank=( [$1]=0 [$2]=1 [$3]=2 [$4]=3 )
  grep -nE '(gpios?|gpio) = <0x[0-9a-f]+ 0x[0-9a-f]+ 0x[0-9a-f]+>|label = ' "$f" \
  | sed -n '1,400p' | while IFS= read -r line; do
      if [[ $line =~ ([a-z0-9,_-]*gpios?)\ =\ \<(0x[0-9a-f]+)\ (0x[0-9a-f]+)\ (0x[0-9a-f]+)\> ]]; then
        b=${bank[${BASH_REMATCH[2]}]:-?}; p=$((BASH_REMATCH[3]))
        [[ $b == "?" ]] && continue
        echo "  ${BASH_REMATCH[1]} $(pin $b $p) flags=${BASH_REMATCH[4]}"
      elif [[ $line =~ label\ =\ \"([^\"]+)\" ]]; then
        echo "  label ${BASH_REMATCH[1]}"
      fi
    done
}
echo "== ArkOS4Clone 5.10 DTB (gpio phandles 0x63 0x12b 0xc2 0x6d)"
decode "$AN/r36ultra-arkos4clone-5.10.dts" 0x63 0x12b 0xc2 0x6d | grep -vE 'label (vcc|vdd|LED|led)' | head -80
echo "== ArkOS4Clone 4.4 DTB (gpio phandles 0x5e 0x116 0xbc 0x68)"
decode "$AN/r36ultra-arkos4clone-4.4.dts" 0x5e 0x116 0xbc 0x68 | grep -vE 'label (vcc|vdd|LED|led)' | head -80
echo "== 4.4 joypad compat/name/amux/invert"
grep -nE 'joypad-name|compatible = "odroidgo|invert-abs|amux-|rumble' "$AN/r36ultra-arkos4clone-4.4.dts"
echo "== 4.4 vs 5.10 panel init sequence identical?"
s1=$(grep -m1 'panel-init-sequence' "$AN/r36ultra-arkos4clone-4.4.dts" | md5sum)
s2=$(grep -m1 'panel-init-sequence' "$AN/r36ultra-arkos4clone-5.10.dts" | md5sum)
echo "  4.4 $s1"; echo "  5.10 $s2"
echo "== ROCKNIX eeclone panel_description"
grep -nE 'panel_description|"[IMGDTSPE] ' "$RX" | head -20
echo "== ROCKNIX eeclone panel reset / enable / rumble / amux-en"
grep -nE 'reset-gpios|enable-gpios|rumble|vibrat|amux-en' "$RX"
