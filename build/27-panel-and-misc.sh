#!/usr/bin/env bash
# Stage 1 — normalise and diff the panel init sequences (ArkOS4Clone R36 Ultra
# vs ROCKNIX eeclone), and show the context of unexplained GPIOs. Read-only.
set -uo pipefail
WORK="${WORK:-$HOME/r36-build}"
AN="$WORK/analysis"
RX="$WORK/sources/rocknix/projects/ROCKNIX/devices/RK3326/linux/dts/rockchip/rk3326-gameconsole-eeclone.dts"
python3 - "$AN/r36ultra-arkos4clone-5.10.dts" "$RX" "$AN" <<'EOF'
import re, sys
ark, rx, an = sys.argv[1:4]
t = open(ark).read()
m = re.search(r'panel-init-sequence = \[([0-9a-f ]+)\]', t)
b = bytes.fromhex(m.group(1).replace(' ', ''))
cmds = []; i = 0
while i < len(b):
    typ, delay, ln = b[i], b[i+1], b[i+2]
    cmds.append((b[i+3:i+3+ln].hex(), delay)); i += 3 + ln
r = open(rx).read()
seq = re.findall(r'"I seq=([0-9a-f]+)(?: wait=(\d+))?', r)
rcmds = [(s, int(w) if w else 0) for s, w in seq]
open(f"{an}/panel-init-arkos.txt", "w").write("\n".join(f"{c} delay={d}" for c, d in cmds))
open(f"{an}/panel-init-rocknix.txt", "w").write("\n".join(f"{c} delay={d}" for c, d in rcmds))
print(f"ArkOS4Clone R36 Ultra: {len(cmds)} commands; ROCKNIX eeclone: {len(rcmds)} commands")
same = [a[0] for a in cmds] == [x[0] for x in rcmds]
print("command bytes identical:", same)
if not same:
    for k in range(max(len(cmds), len(rcmds))):
        a = cmds[k][0] if k < len(cmds) else '-'
        x = rcmds[k][0] if k < len(rcmds) else '-'
        if a != x:
            print(f"  #{k}: arkos={a}\n       rocknix={x}")
print("delays arkos:", [d for _, d in cmds if d], "rocknix:", [d for _, d in rcmds if d])
EOF
echo "== context of GPIO3_A4 (0x6d 0x04), GPIO0_B3/B4 (0x63 0x0b/0x0c), dc_det"
f="$AN/r36ultra-arkos4clone-5.10.dts"
for pat in '<0x6d 0x04 0x00>' '<0x63 0x0b 0x00>' '<0x63 0x0c 0x00>' 'dc_det_gpio'; do
  n=$(grep -n -F "$pat" "$f" | head -1 | cut -d: -f1)
  [[ -n $n ]] && { echo "--- $pat (line $n)"; sed -n "$((n-12)),$((n+2))p" "$f" | grep -vE 'phandle|^\s*$'; }
done
echo "== ROCKNIX eeclone dsi/panel flags and sound status"
grep -nE 'flags=|status = "(okay|disabled)";.*$' "$RX" | grep -nE 'flags|sound' | head
awk '/rk817-sound-simple/,/^\t};/' "$RX" | head -30
