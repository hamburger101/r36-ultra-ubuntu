#!/usr/bin/env bash
# Stage 1 — (a) map GPIO phandles in the ArkOS4Clone DTS to bank names,
# (b) extract and decompile the device tree embedded in uboot.img, show its
# mmc aliases (which "mmc N" is SD / SDIO / eMMC inside U-Boot). Read-only.
set -uo pipefail
WORK="${WORK:-$HOME/r36-build}"
AN="$WORK/analysis"
for v in 5.10 4.4; do
  f="$AN/r36ultra-arkos4clone-$v.dts"
  echo "== $v: gpio bank phandles"
  awk '/gpio[0-3]@ff[0-9a-f]+ \{/ {name=$1} name && /phandle =/ {print name, $3; name=""}' "$f"
done

echo "== U-Boot embedded DTB(s)"
U="$WORK/sources/arkos4clone/uboot/uboot.img"
mkdir -p "$AN/uboot-dtb"
python3 - "$U" "$AN/uboot-dtb" <<'EOF'
import struct, sys
data = open(sys.argv[1], 'rb').read()
out = sys.argv[2]
i = 0; n = 0
while True:
    i = data.find(b'\xd0\x0d\xfe\xed', i)
    if i < 0: break
    size = struct.unpack('>I', data[i+4:i+8])[0]
    if 0x100 < size < 0x40000 and i + size <= len(data):
        open(f"{out}/uboot-{n}.dtb", 'wb').write(data[i:i+size])
        print(f"dtb {n} at 0x{i:x} size {size}")
        n += 1
    i += 4
EOF
for d in "$AN"/uboot-dtb/*.dtb; do
  dtc -q -I dtb -O dts -o "${d%.dtb}.dts" "$d" 2>/dev/null || continue
  echo "--- $d"
  grep -m2 -E '^\s*(model|compatible) =' "${d%.dtb}.dts"
  awk '/aliases \{/ {on=1} on && /mmc/ {print} on && /\};/ {on=0}' "${d%.dtb}.dts"
  grep -nE 'dwmmc@ff3[789]0000 \{' "${d%.dtb}.dts"
  for m in ff370000 ff380000 ff390000; do
    st=$(awk -v m="dwmmc@$m {" 'index($0,m){on=1} on && /status =/ {print $3; exit}' "${d%.dtb}.dts")
    echo "    $m status=$st"
  done
done
