#!/usr/bin/env bash
# Stage 2 — build the R36 Ultra kernel (Linux 7.1.13 + ROCKNIX RK3326 patches),
# our device tree, and the out-of-tree joypad + RK915 Wi-Fi drivers.
# Output: ~/r36-build/kernel/out/  (linux-image .deb, Image, DTB, extra modules)
# Touches no disks; only creates ordinary files.
# DRIVERS=1 keeps the kernel in out/ and rebuilds only the joypad, Wi-Fi and stick light drivers.
set -euo pipefail
PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
SRC="$WORK/sources"
KB="$WORK/kernel"
OUT="$KB/out"
KVER=7.1.13   # ROCKNIX targets 7.1.2; 7.1.13 is the last 7.1 release. 10-fetch-sources.sh reads this line
RX="$SRC/rocknix/projects/ROCKNIX"
LOG="$KB/build.log"
JOBS=$(nproc)
source "$PROJ/build/lib-space.sh"
check_space 12

# Ubuntu 26.04's default `install` (uutils) races under parallel `install -D`
# (dtbs_install fails with "cannot create directory"). Use GNU install for the build.
SHIM="$WORK/gnubin"; mkdir -p "$SHIM"
ln -sf /usr/bin/gnuinstall "$SHIM/install"
export PATH="$SHIM:$PATH"
install --version | head -1

mkdir -p "$KB" "$OUT"
cd "$KB"
if [[ ${DRIVERS:-0} == 1 ]]; then
  cd "linux-$KVER"
  export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
  KREL=$(make -s kernelrelease)
  [[ $KREL == "$(cat "$OUT/kernelrelease")" && -f $OUT/Image ]] || { echo "ERROR: out/ is not from this kernel"; exit 1; }
  : > "$LOG"
  rm -rf "$OUT/extra-modules"
else
# REUSE=1 keeps an already patched+configured tree (fast rebuild after a packaging error)
if [[ "${REUSE:-0}" == 1 && -f "linux-$KVER/.config" ]]; then
  echo "== reusing existing linux-$KVER tree"
  cd "linux-$KVER"
  export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
  cp "$PROJ/kernel/dts/rk3326-r36ultra.dts" arch/arm64/boot/dts/rockchip/
else
rm -rf "linux-$KVER"
echo "== unpack linux-$KVER"
tar -xf "$SRC/linux-$KVER.tar.xz"
cd "linux-$KVER"

apply() { # apply one patch, fail loudly
  echo "   patch: ${1#$SRC/}"
  patch -p1 -N -s --no-backup-if-mismatch < "$1" || { echo "ERROR: patch failed: $1" >&2; exit 1; }
}
echo "== ROCKNIX package patches (order: mainline, mainline-rockchip, 7.0)"
for d in mainline mainline-rockchip 7.0; do
  for p in $(ls "$RX/packages/linux/patches/$d/"*.patch | sort); do apply "$p"; done
done
echo "== ROCKNIX RK3326 device patches"
for p in $(ls "$RX/devices/RK3326/patches/linux/"*.patch | sort); do apply "$p"; done
echo "== RK915 SDIO quirks for Linux 7.1 (rei512/rk915 docs)"
apply "$SRC/rk915-rei512/docs/mainline-linux-7.1-rk915-quirks.patch"

echo "== generic DSI panel driver (built in, as ROCKNIX does)"
cp "$RX/packages/linux-drivers/generic-dsi/sources/panel-generic-dsi.c" drivers/gpu/drm/panel/
echo "obj-y += panel-generic-dsi.o" >> drivers/gpu/drm/panel/Makefile

echo "== device trees (ROCKNIX RK3326 set + R36 Ultra)"
rsync -a "$RX/devices/RK3326/linux/dts/" arch/arm64/boot/dts/
cp "$PROJ/kernel/dts/rk3326-r36ultra.dts" arch/arm64/boot/dts/rockchip/
grep -q 'rk3326-r36ultra.dtb' arch/arm64/boot/dts/rockchip/Makefile || \
  echo 'dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3326-r36ultra.dtb' >> arch/arm64/boot/dts/rockchip/Makefile
fi

echo "== config: ROCKNIX RK3326 base + r36ultra fragment"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
sed 's/@INITRAMFS_SOURCE@//' "$RX/devices/RK3326/linux/linux.aarch64.conf" > .config
scripts/kconfig/merge_config.sh -m .config "$PROJ/kernel/r36ultra.config" > "$KB/merge.log"
make olddefconfig > /dev/null
echo "   checking that every requested option took effect:"
miss=0
while IFS= read -r line; do
  [[ $line =~ ^(CONFIG_[A-Z0-9_]+)=(.*)$ ]] || continue
  k=${BASH_REMATCH[1]} v=${BASH_REMATCH[2]}
  got=$(grep -E "^$k=" .config | cut -d= -f2- || true)
  if [[ $got != "$v" ]]; then echo "   NOT SET: $k=$v (got '${got:-unset}')"; miss=1; fi
done < "$PROJ/kernel/r36ultra.config"
if (( miss )); then echo "ERROR: kernel config options missing (see above)"; exit 1; fi
echo "   all requested options set"

echo "== build kernel package, DTB (this takes a while; log: $LOG)"
make -j"$JOBS" LOCALVERSION= Image modules dtbs > "$LOG" 2>&1 || { tail -40 "$LOG"; exit 1; }
make -j"$JOBS" KDEB_PKGVERSION="$KVER-r36u1" LOCALVERSION= DPKG_FLAGS="-d -Ppkg.linux-upstream.nokernelheaders,pkg.linux-upstream.nokerneldbg" bindeb-pkg >> "$LOG" 2>&1 || { tail -40 "$LOG"; exit 1; }
make -j"$JOBS" dtbs >> "$LOG" 2>&1
KREL=$(make -s kernelrelease)
echo "   kernel release: $KREL"
# one kernel per out/ folder: 40- and 70- pick these files up by pattern
rm -rf "$OUT"/linux-image-*.deb "$OUT"/config-* "$OUT/extra-modules"
cp .config "$OUT/config-$KREL"
cp arch/arm64/boot/Image "$OUT/Image"
cp arch/arm64/boot/dts/rockchip/rk3326-r36ultra.dtb "$OUT/"
mv "$KB"/linux-image-*.deb "$KB"/linux-headers-*.deb "$KB"/linux-libc-dev*.deb "$OUT/" 2>/dev/null || true
rm -f "$KB"/linux-image-*-dbg*.deb
fi

echo "== out-of-tree modules"
EXT="$OUT/extra-modules/lib/modules/$KREL/updates"
mkdir -p "$EXT"
rm -rf "$KB/rocknix-joypad" "$KB/rk915"
cp -r "$SRC/rocknix-joypad" "$KB/rocknix-joypad"
make -C . M="$KB/rocknix-joypad" DEVICE=RK3326 -j"$JOBS" modules >> "$LOG" 2>&1 || { tail -30 "$LOG"; exit 1; }
cp "$KB/rocknix-joypad/"*.ko "$EXT/"
cp -r "$SRC/rk915-rei512" "$KB/rk915"
for p in "$PROJ"/kernel/patches/rk915-*.patch; do
  echo "   rk915 patch: $(basename "$p")"
  patch -d "$KB/rk915" -p1 -N -s --no-backup-if-mismatch < "$p"
done
make -C . M="$KB/rk915" -j"$JOBS" modules >> "$LOG" 2>&1 || { tail -30 "$LOG"; exit 1; }
find "$KB/rk915" -name '*.ko' -exec cp {} "$EXT/" \;
rm -rf "$KB/r36-stick-leds"; cp -r "$PROJ/kernel/r36-stick-leds" "$KB/r36-stick-leds"
make -C . M="$KB/r36-stick-leds" modules >> "$LOG" 2>&1 || { tail -30 "$LOG"; exit 1; }
cp "$KB/r36-stick-leds/"*.ko "$EXT/"
mkdir -p "$OUT/extra-modules/lib/firmware/rockchip"
cp "$SRC/rk915-rei512/firmware/rockchip/"*.bin "$OUT/extra-modules/lib/firmware/rockchip/"
echo "$KREL" > "$OUT/kernelrelease"
echo "== every device-tree 'compatible' that needs an out-of-tree driver has one"
for pair in rocknix-singleadc-joypad.ko:rocknix-singleadc-joypad rk915.ko:rockchip,rk915 r36-stick-leds.ko:r36,stick-leds; do
  ko=${pair%%:*} compat=${pair#*:}
  [[ -f $EXT/$ko ]] || { echo "ERROR: $ko was not built"; exit 1; }
  echo "   ok: $ko built (device tree node: $compat)"
done
modinfo -F alias "$EXT/rocknix-singleadc-joypad.ko" | grep -q 'Crocknix-singleadc-joypad' \
  || { echo "ERROR: joypad module does not match rocknix-singleadc-joypad"; exit 1; }
ls -la "$OUT" "$EXT"

echo "== DTB sanity: decompile and check key nodes"
dtc -q -I dtb -O dts "$OUT/rk3326-r36ultra.dtb" > "$OUT/rk3326-r36ultra.decompiled.dts"
for want in 'model = "R36 Ultra"' 'rocknix,generic-dsi' 'rocknix-singleadc-joypad' 'rockchip,rk915' 'gpio-vibrator' 'r36,stick-leds'; do
  grep -q "$want" "$OUT/rk3326-r36ultra.decompiled.dts" && echo "   ok: $want" || { echo "   MISSING: $want"; exit 1; }
done
# no pin may be claimed twice: the LCD enable pin GPIO3_A3 must not belong to UART5
awk '/serial@ff178000 \{/{f=1} f&&/pinctrl-0 =/{print; exit}' "$OUT/rk3326-r36ultra.decompiled.dts" | grep -Eq 'pinctrl-0 = <0x[0-9a-f]+>;' \
  && echo "   ok: UART5 uses only its data pins (LCD enable GPIO3_A3 stays free)" \
  || { echo "   ERROR: UART5 still claims extra pins (CTS/RTS = LCD enable / charger detect)"; exit 1; }
# eMMC controller must be disabled
awk '/mmc@ff390000 \{/{f=1} f&&/status =/{print "   eMMC (ff390000) status: "$3; exit}' "$OUT/rk3326-r36ultra.decompiled.dts"
echo "DONE"
