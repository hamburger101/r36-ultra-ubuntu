#!/usr/bin/env bash
# The path a handheld really takes, in the emulator (never proves hardware works):
#   old image -> the release published on GitHub -> the new release files in
#   out/updates/<VERSION> -> back to the previous kernel, as in docs/recovery.md
# Run it before publishing. Works on a throwaway copy of the old image.
set -euo pipefail
PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
OLD="${OLD:-$PROJ/out/r36ultra-desktop-20261224.img}"
V=$(tr -d ' \r\n' < "$PROJ/VERSION")
[[ -f $PROJ/out/updates/$V/r36-update.json.sig ]] || { echo "ERROR: run KERNEL=1 build/70-make-update.sh first"; exit 1; }
source "$PROJ/build/lib-vm.sh"
vm_disk "$OLD" "$WORK/qemu-upgrade" 2238
FAT="$Q/disk.img@@16M"
quiet() { grep -v 'Get:\|^Selecting\|^Preparing\|^Unpacking\|^Setting up\|Reading database' | tail -"$1" | sed 's/^/   | /'; }

echo "== $(basename "$OLD") -> published release (from GitHub)"
boot_vm "$Q/serial1.log"
"${SSH[@]}" "r36-update install 2>&1" | quiet 4
stop_vm
boot_vm "$Q/serial2.log"
FROM=$("${SSH[@]}" "sed -n 's/^VERSION=//p' /etc/r36-release") KOLD=$("${SSH[@]}" "uname -r")
KBACK=$("${SSH[@]}" "grep -ao 'Linux version [0-9][^ ]*' /boot/firmware/Image.prev | head -1 | cut -d' ' -f3")
echo "== $FROM (kernel $KOLD) -> $V"
# a pretend third kernel: the update must remove it, but keep the running one
"${SSH[@]}" "d=\$(mktemp -d); mkdir -p \$d/DEBIAN \$d/usr/lib/modules/7.0.1-r36ultra; echo x > \$d/usr/lib/modules/7.0.1-r36ultra/x
  printf 'Package: linux-image-7.0.1-r36ultra\nVersion: 1\nArchitecture: arm64\nMaintainer: test\nDescription: test\n' > \$d/DEBIAN/control
  dpkg-deb -b \$d /tmp/t.deb && dpkg -i /tmp/t.deb && mkdir -p /usr/lib/modules/7.0.1-r36ultra/updates && touch /usr/lib/modules/7.0.1-r36ultra/updates/y && apt-mark hold linux-image-7.0.1-r36ultra" > /dev/null
(cd "$PROJ/out/updates" && exec python3 -m http.server 8098 --bind 127.0.0.1 > /dev/null 2>&1) & HPID=$!
sleep 1
"${SSH[@]}" "R36_UPDATE_BASE_URL=http://10.0.2.2:8098/$V r36-update install 2>&1" | quiet 14
KNEW=$(cat "$WORK/kernel/out/kernelrelease")
[[ $KNEW == "$KOLD" ]] && KOLD=$KBACK      # same kernel, newer drivers: the backup stays what it was
check "new kernel on BOOT, $KOLD kept as .prev" "cd /boot/firmware && grep -aqF 'Linux version $KNEW ' Image && grep -aqF 'Linux version $KOLD ' Image.prev && ls"
check "both kernels have their drivers, the third is gone" "test -d /usr/lib/modules/$KNEW/updates && test -d /usr/lib/modules/$KOLD/updates && ! test -e /usr/lib/modules/7.0.1-r36ultra && ! dpkg -s linux-image-7.0.1-r36ultra 2>/dev/null && ls /usr/lib/modules"
stop_vm

state() {   # $1 = label, $2 = kernel that must be running
  wait_for 180 "$DESKTOP_UP"; wait_for 180 "$BOOTLOG_DONE"
  check "$1: kernel $2 with fitting drivers" "test \$(uname -r) = $2 && { $DRIVERS; }"
  check "$1: desktop and controls running" "$DESKTOP_UP"
  check "$1: no failed services" "$NOFAIL"
  check "$1: main filesystem checked, then writable" "$FSCK"
  check "$1: remote login off by default" "$SSH_OFF"
  check "$1: log of the previous session kept" "journalctl -b -1 -n 1 --no-pager -o cat"
}
boot_vm "$Q/serial3.log"
state "after the update" "$KNEW"
check "after the update: nothing newer offered" "R36_UPDATE_BASE_URL=http://10.0.2.2:8098/$V r36-update check | grep 'up to date' && grep -x VERSION=$V /etc/r36-release"
"${SSH[@]}" "free -m | head -2" | sed 's/^/   | /'
stop_vm

echo "== back to the previous kernel (renaming the files on BOOT, as docs/recovery.md says)"
for f in Image rk3326-r36ultra.dtb; do mren -i "$FAT" "::$f" "$f.bad"; mren -i "$FAT" "::$f.prev" "$f"; done
boot_vm "$Q/serial4.log"
state "previous kernel" "$KOLD"
stop_vm
(( fail == 0 )) && echo "UPGRADE TEST: ALL PASSED" || echo "UPGRADE TEST: FAILURES (see above)"
exit $fail
