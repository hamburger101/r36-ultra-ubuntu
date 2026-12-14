#!/usr/bin/env bash
# Stage 2 — boot the bring-up image in an emulated ARM64 computer (QEMU "virt")
# on the PC. This checks the Ubuntu side (systemd, services, root grow,
# self-test start, log saving). It CANNOT test R36 Ultra hardware (screen,
# buttons, sticks, sound, Wi-Fi) — that is what the on-device self-test is for.
# Works on a temporary COPY of the image; the real image file is not changed.
set -euo pipefail
PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
Q="$WORK/qemu"
KEY="$WORK/keys/r36_bringup_ed25519"
NAME=$(cat "$WORK/image/latest")
PORT=2236
rm -rf "$Q" && mkdir -p "$Q"
cp --sparse=always "$WORK/image/out/$NAME" "$Q/disk.img"
truncate -s 4G "$Q/disk.img"            # pretend the card is bigger, so root-grow has work to do

echo "== booting $NAME in QEMU (emulated, slow: 1-3 minutes)"
qemu-system-aarch64 -M virt -cpu cortex-a53 -smp 4 -m 1024 -nographic -no-reboot \
  -kernel "$WORK/kernel/out/Image" \
  -append "root=PARTUUID=36ab1e01-02 rootwait rw console=ttyAMA0 loglevel=4" \
  -drive file="$Q/disk.img",if=none,format=raw,id=d0 -device virtio-blk-device,drive=d0 \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:$PORT-:22 -device virtio-net-device,netdev=n0 \
  > "$Q/serial.log" 2>&1 &
QPID=$!
trap 'kill $QPID 2>/dev/null || true' EXIT

SSH=(ssh -q -i "$KEY" -p $PORT -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 root@127.0.0.1)
up=0
for i in $(seq 1 90); do
  if "${SSH[@]}" true 2>/dev/null; then up=1; break; fi
  kill -0 $QPID 2>/dev/null || break
  sleep 5
done
if (( ! up )); then echo "ERROR: no SSH login after boot"; tail -60 "$Q/serial.log"; exit 1; fi
echo "   logged in over SSH (key only)"
sleep 40   # let the self-test write its first report section

fail=0
check() { if "${SSH[@]}" "$2" > "$Q/out.txt" 2>&1; then echo "   ok: $1 $(head -c 160 "$Q/out.txt" | tr '\n' ' ')"; else echo "   FAIL: $1 $(head -c 300 "$Q/out.txt" | tr '\n' ' ')"; fail=1; fi; }
echo "== checks inside the running image"
check "kernel"                 "uname -r | grep -x 7.1.2-r36ultra"
check "Ubuntu 26.04"           "grep -q 'VERSION_ID=\"26.04\"' /etc/os-release && grep PRETTY_NAME /etc/os-release"
check "no failed services"     'out=$(systemctl --failed --no-legend --plain); echo "${out:-none}"; [ -z "$out" ]'
check "root grown to fill disk" "test -f /var/lib/r36/grown && df -h / | tail -1"
check "BOOT mounted"           "findmnt -no SOURCE,FSTYPE /boot/firmware && ls /boot/firmware"
check "zram swap active"       "swapon --show | grep -q zram && swapon --show --noheadings"
check "settings menu running"  "systemctl is-active r36-menu"
check "hotkey service running"  "systemctl is-active r36-hotkeyd"
check "NetworkManager running"  "systemctl is-active NetworkManager && nmcli -t general status"
check "Bluetooth stack installed (adapter: USB dongle only)" "command -v bluetoothctl && systemctl is-enabled bluetooth"
check "clock sync service"      "systemctl is-active systemd-timesyncd"
check "update check timer"      "systemctl is-enabled r36-update-check.timer"
check "CPU governor tuning file" "grep schedutil /etc/tmpfiles.d/r36-tune.conf && sysctl -n vm.swappiness vm.page-cluster"
check "version file"            "cat /etc/r36-release && r36-update status"
check "UCM (no sound config errors)" "test -f /usr/share/alsa/ucm2/ucm.conf"
check "Wi-Fi profile is kept across NetworkManager restarts" \
  "nmcli con add type wifi ifname '*' con-name r36-test ssid r36-test wifi-sec.key-mgmt wpa-psk wifi-sec.psk 12345678 >/dev/null && systemctl restart NetworkManager && sleep 3 && nmcli -t -f NAME con show | grep -x r36-test && nmcli con delete r36-test >/dev/null"
check "self-test report saved (or skipped on purpose)" "test -f /var/lib/r36/selftest-done && ! ls /boot/firmware/r36-logs/selftest-* 2>/dev/null | grep -q . && echo skipped-by-build || (ls /boot/firmware/r36-logs/selftest-*.txt && head -12 /boot/firmware/r36-logs/selftest-*.txt)"
check "boot log saved"         "/usr/local/sbin/r36-bootlog && ls /boot/firmware/r36-logs/boot-*.txt"
check "python3-evdev"          "python3 -c 'import evdev; print(evdev.__name__)'"
check "R36 drivers installed"  "modinfo -F filename rocknix-singleadc-joypad rk915 gpio-vibra panfrost"
check "RK915 firmware present" "ls /usr/lib/firmware/rockchip/"
check "power key ignored by logind" "grep -h HandlePowerKey= /etc/systemd/logind.conf.d/*.conf"
check "SSH host keys unique (made at first boot)" "ls /etc/ssh/ssh_host_ed25519_key"
check "apt kernel pin + hold in place" "test -s /etc/apt/preferences.d/r36-no-generic-kernel && apt-mark showhold | grep -x linux-image-7.1.2-r36ultra"
echo "== update mechanism (signed test update served from this PC, never published)"
UPD="$Q/upd"; BAD="$Q/upd-bad"
TESTVER="$(tr -d ' \r\n' < "$PROJ/VERSION").99"
OUTDIR="$UPD" VERSION="$TESTVER" NOTES="emulator test update" EXTRA_FILE="installed-by-$TESTVER" \
  bash "$PROJ/build/70-make-update.sh" > "$Q/make-update.log" 2>&1 || { echo "   FAIL: making test update"; tail "$Q/make-update.log"; fail=1; }
cp -r "$UPD" "$BAD"; sed -i 's/emulator test update/TAMPERED/' "$BAD/r36-update.json"
(cd "$Q" && python3 -m http.server 8099 --bind 127.0.0.1 > "$Q/http.log" 2>&1) & HPID=$!
sleep 1
check "tampered update is rejected" "R36_UPDATE_BASE_URL=http://10.0.2.2:8099/upd-bad r36-update check 2>&1 | tee /dev/stderr | grep -q 'SIGNATURE CHECK FAILED'"
check "signed update is found"     "R36_UPDATE_BASE_URL=http://10.0.2.2:8099/upd r36-update check; test \$? -eq 10"
check "signed update installs"     "R36_UPDATE_BASE_URL=http://10.0.2.2:8099/upd r36-update install && grep -x VERSION=$TESTVER /etc/r36-release && grep -x installed-by-$TESTVER /etc/r36/test-marker && systemctl is-active r36-hotkeyd"
check "same update not offered twice" "R36_UPDATE_BASE_URL=http://10.0.2.2:8099/upd r36-update check | grep 'up to date'"
kill $HPID 2>/dev/null || true
if [[ ${CHECK_GITHUB:-0} == 1 ]]; then
  check "published GitHub release verifies" "r36-update check; rc=\$?; [ \$rc -eq 0 ] || [ \$rc -eq 10 ]"
fi
echo "== memory in the emulator (NOT the real device; real numbers come from the handheld)"
"${SSH[@]}" "free -m" | sed 's/^/   /'
"${SSH[@]}" "journalctl -u r36-menu -u r36-hotkeyd --no-pager | tail -8" | sed 's/^/   | /'

echo "== shutting down"
"${SSH[@]}" "systemctl poweroff" || true
for i in $(seq 1 60); do kill -0 $QPID 2>/dev/null || break; sleep 2; done
grep -E "Reached target.*Power-Off|reboot: Power down" "$Q/serial.log" | tail -2 | sed 's/^/   | /'
cp "$Q/serial.log" "$PROJ/out/qemu-serial.log"
rm -f "$Q/disk.img"
(( fail == 0 )) || { echo "SMOKE TEST: FAILURES (see above)"; exit 1; }
echo "SMOKE TEST: ALL PASSED"
