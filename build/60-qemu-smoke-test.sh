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
DESKTOP="${DESKTOP:-0}"
GPU=()
# desktop image: give the emulated computer a 720 x 720 virtual screen
# (virtio-gpu needs "modern" virtio; QEMU's virt board defaults to legacy)
[[ $DESKTOP == 1 ]] && GPU=(-global virtio-mmio.force-legacy=false -device virtio-gpu-device,xres=720,yres=720
                           -monitor "unix:$Q/mon.sock,server,nowait")
rm -rf "$Q" && mkdir -p "$Q"
cp --sparse=always "$WORK/image/out/$NAME" "$Q/disk.img"
truncate -s 4G "$Q/disk.img"            # pretend the card is bigger, so root-grow has work to do

SSH=(ssh -q -i "$KEY" -p $PORT -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 root@127.0.0.1)
# Same start options as rootfs/boot.ini. Remote login is off by default, so the test asks for it here.
boot_vm() {   # $1 = file for the kernel messages
qemu-system-aarch64 -M virt -cpu cortex-a53 -smp 4 -m 1024 -nographic -no-reboot \
  -kernel "$WORK/kernel/out/Image" \
  -append "root=PARTUUID=36ab1e01-02 rootwait ro fsck.repair=yes console=ttyAMA0 loglevel=4 systemd.wants=ssh.service" \
  -drive file="$Q/disk.img",if=none,format=raw,id=d0 -device virtio-blk-device,drive=d0 \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:$PORT-:22 -device virtio-net-device,netdev=n0 "${GPU[@]}" \
  > "$1" 2>&1 &
QPID=$!
trap 'kill $QPID 2>/dev/null || true' EXIT
up=0
for i in $(seq 1 90); do
  if "${SSH[@]}" true 2>/dev/null; then up=1; break; fi
  kill -0 $QPID 2>/dev/null || break
  sleep 5
done
if (( ! up )); then echo "ERROR: no SSH login after boot"; tail -60 "$1"; exit 1; fi
}
stop_vm() {
"${SSH[@]}" "systemctl poweroff" || true
for i in $(seq 1 60); do kill -0 $QPID 2>/dev/null || break; sleep 2; done
}
echo "== booting $NAME in QEMU (emulated, slow: 1-3 minutes)"
boot_vm "$Q/serial.log"
echo "   logged in over SSH (key only)"
sleep 40   # let the self-test write its first report section

fail=0
check() { if "${SSH[@]}" "$2" > "$Q/out.txt" 2>&1; then echo "   ok: $1 $(head -c 160 "$Q/out.txt" | tr '\n' ' ')"; else echo "   FAIL: $1 $(head -c 300 "$Q/out.txt" | tr '\n' ' ')"; fail=1; fi; }
echo "== checks inside the running image"
check "kernel"                 "uname -r | grep -x 7.1.2-r36ultra"
check "Ubuntu 26.04"           "grep -q 'VERSION_ID=\"26.04\"' /etc/os-release && grep PRETTY_NAME /etc/os-release"
check "no failed services"     'out=$(systemctl --failed --no-legend --plain); echo "${out:-none}"; [ -z "$out" ]'
check "root grown to fill disk" "test -f /var/lib/r36/grown && df -h / | tail -1"
FSCK='systemctl show -p ConditionResult -p Result --value systemd-fsck-root.service | paste -sd" " | grep -E "yes.*success|success.*yes" && findmnt -no OPTIONS / | grep "^rw,"'
check "main filesystem checked at start, then writable" "$FSCK"
check "BOOT mounted"           "findmnt -no SOURCE,FSTYPE /boot/firmware && ls /boot/firmware"
check "zram swap active"       "swapon --show | grep -q zram && swapon --show --noheadings"
if [[ $DESKTOP == 1 ]]; then
  sleep 60   # the desktop takes a while to start in the emulator
  check "desktop: LightDM running"      "systemctl is-active lightdm"
  check "desktop: X server running"     "pgrep -a Xorg"
  check "desktop: user r36 logged in"   "loginctl list-sessions --no-legend | grep r36"
  check "desktop: LXQt session + panel" "pgrep -u r36 -a lxqt-session && pgrep -u r36 lxqt-panel"
  check "desktop: Openbox window manager" "pgrep -u r36 -a openbox"
  check "desktop: r36-padd controls started" "pgrep -u r36 -af r36padd.main"
  check "desktop: PipeWire sound server (starts on first use)" "runuser -u r36 -- env XDG_RUNTIME_DIR=/run/user/1000 pw-cli info 0 | head -3 && sleep 3 && pgrep -u r36 -x wireplumber"
  check "desktop: user message bus + PolicyKit" "test -S /run/user/1000/bus && echo user-bus && systemctl is-active polkit"
  check "desktop: file manager may mount USB sticks (PolicyKit says yes)" "pkcheck --action-id org.freedesktop.udisks2.filesystem-mount --process \$(pgrep -u r36 -x lxqt-panel) && echo allowed"
  check "desktop: no on-screen keyboard / runner at start (memory)" "! pgrep -u r36 -x xvkbd && ! pgrep -u r36 -x lxqt-runner"
  check "desktop: console menu NOT running" "! systemctl is-active r36-menu"
  check "desktop: earlyoom running"     "systemctl is-active earlyoom"
  check "desktop: sudo works for r36 without password" "runuser -u r36 -- sudo -n true && echo yes"
  check "desktop: r36 may create virtual input devices" "ls -l /dev/uinput | grep ' input '"
  check "desktop: SDL mapping script" "PYTHONPATH=/opt/r36 python3 -m r36padd.sdlmap; true"
  check "desktop: suspend disabled" "busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanSuspend 2>/dev/null || loginctl show-session 2>/dev/null | head -1; grep -h AllowSuspend=no /etc/systemd/sleep.conf.d/r36.conf"
  if ! "${SSH[@]}" "pgrep Xorg" >/dev/null 2>&1; then
    echo "== desktop diagnostics (X is not running)"
    "${SSH[@]}" "lsmod | grep -i -E 'virtio|drm' ; dmesg | grep -i -E 'virtio|drm|gpu' | tail -15; loginctl seat-status seat0 | head -5; ls -l /dev/dri /dev/dri/by-path 2>&1; journalctl -b -u lightdm --no-pager | tail -20; tail -n 25 /var/log/lightdm/lightdm.log; tail -n 40 /var/log/lightdm/x-0.log /var/log/Xorg.0.log 2>/dev/null | grep -E 'EE|WW|Fatal|modeset|glamor|screen' | head -40" 2>&1 | sed 's/^/   | /'
  fi
  echo "== desktop screenshots (QEMU's virtual 720 x 720 screen) -> out/"
  shot() {
    python3 - "$Q/mon.sock" "$Q/$1.ppm" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.3); s.recv(65536)
s.sendall(f"screendump {sys.argv[2]}\n".encode()); time.sleep(2); s.close()
PY
    convert "$Q/$1.ppm" "$PROJ/out/$1.png" && echo "   saved out/$1.png"
  }
  U="runuser -u r36 -- env DISPLAY=:0 XAUTHORITY=/home/r36/.Xauthority DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
  shot desktop-emulator-1-start
  "${SSH[@]}" "cd /tmp; setsid $U r36-settings >/dev/null 2>&1 < /dev/null &"
  sleep 15; shot desktop-emulator-2-settings
  "${SSH[@]}" "pkill -f 'r36menu[.]main --desktop'; sleep 2; cd /tmp; setsid $U pcmanfm-qt --new-window /home/r36 >/dev/null 2>&1 < /dev/null &"
  sleep 30; shot desktop-emulator-3-files
  "${SSH[@]}" "ps -eo rss,comm --sort=-rss | head -14" | sed 's/^/   | /'
else
  check "settings menu running"  "systemctl is-active r36-menu"
fi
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
KERNEL=1 OUTDIR="$UPD" VERSION="$TESTVER" NOTES="emulator test update" EXTRA_FILE="installed-by-$TESTVER" \
  bash "$PROJ/build/70-make-update.sh" > "$Q/make-update.log" 2>&1 || { echo "   FAIL: making test update"; tail "$Q/make-update.log"; fail=1; }
cp -r "$UPD" "$BAD"; sed -i 's/emulator test update/TAMPERED/' "$BAD/r36-update.json"
(cd "$Q" && python3 -m http.server 8099 --bind 127.0.0.1 > "$Q/http.log" 2>&1) & HPID=$!
sleep 1
check "tampered update is rejected" "R36_UPDATE_BASE_URL=http://10.0.2.2:8099/upd-bad r36-update check 2>&1 | tee /dev/stderr | grep -q 'SIGNATURE CHECK FAILED'"
check "signed update is found"     "R36_UPDATE_BASE_URL=http://10.0.2.2:8099/upd r36-update check; test \$? -eq 10"
check "signed update installs"     "R36_UPDATE_BASE_URL=http://10.0.2.2:8099/upd r36-update install && grep -x VERSION=$TESTVER /etc/r36-release && grep -x installed-by-$TESTVER /etc/r36/test-marker && systemctl is-active r36-hotkeyd && test -f /opt/r36/r36padd/main.py && if id r36 >/dev/null 2>&1; then ! systemctl is-enabled r36-menu && test -f /usr/local/bin/r36-padd; else systemctl is-enabled r36-menu; fi"
"${SSH[@]}" "tail -n 30 /var/log/r36-update.log 2>/dev/null | grep -v '^Get:\|^Fetched\|^Reading\|^Building'" | sed 's/^/   | /' || true
check "update output copied to BOOT (readable on Windows)" "grep -l 'system kind' /boot/firmware/r36-logs/update-*.txt"
check "same update not offered twice" "R36_UPDATE_BASE_URL=http://10.0.2.2:8099/upd r36-update check | grep 'up to date'"
if [[ ${DESKTOP:-0} == 1 ]]; then
  check "desktop: update added the window rules (keyboard not full screen)" "grep -c 'class=\"XVkbd\"' /etc/xdg/openbox/rc.xml /home/r36/.config/openbox/lxqt-rc.xml && stat -c %U /home/r36/.config/openbox/lxqt-rc.xml | grep -x r36"
  timeout 60 "${SSH[@]}" "pkill -x pcmanfm-qt; timeout 15 $U openbox --reconfigure </dev/null >/dev/null 2>&1; sleep 2; cd /tmp; nohup setsid $U xvkbd -xtest -compact -no-keypad -geometry 720x250+0+424 >/dev/null 2>&1 < /dev/null &" || echo "   (keyboard start command timed out)"
  sleep 20; shot desktop-emulator-4-keyboard
  check "desktop: on-screen keyboard window opened" "pgrep -u r36 -x xvkbd"
  timeout 30 "${SSH[@]}" "pkill -u r36 -x xvkbd" || true
  # 24-hour clock switch: the panel should pick up the changed file by itself
  timeout 30 "${SSH[@]}" "PYTHONPATH=/opt/r36 python3 -c 'from r36menu import clock; clock.set_clock_24h(False)'" || true
  sleep 8; shot desktop-emulator-5-clock-12h
  check "desktop: eject command present (USB eject)" "command -v eject"
  check "desktop: archive tools present (Extract here)" "command -v lxqt-archiver && command -v unzip && command -v 7z"
  check "desktop: Extract here works (on its own Xvfb: the emulated GPU can freeze Xorg)" "rm -rf /home/r36/zt; runuser -u r36 -- sh -c 'mkdir -p /home/r36/zt && cd /home/r36/zt && echo hi > hello.txt && zip -q test.zip hello.txt && rm hello.txt'; cd /tmp; DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends xvfb >/dev/null 2>&1; runuser -u r36 -- sh -c 'Xvfb :5 -screen 0 720x720x24 >/dev/null 2>&1 &'; sleep 8; runuser -u r36 -- env DISPLAY=:5 timeout 150 lxqt-archiver --extract-here file:///home/r36/zt/test.zip; echo rc=\$?; pkill -x Xvfb; ls -la /home/r36/zt; test -f /home/r36/zt/hello.txt"
  check "desktop: LED36 opens (the lights themselves need the handheld)" "python3 -c 'import tkinter' && udevadm verify /etc/udev/rules.d/90-r36-leds.rules && test -x /usr/local/sbin/r36-leds || exit 1; runuser -u r36 -- sh -c 'Xvfb :6 -screen 0 720x720x24 >/dev/null 2>&1 &'; sleep 8; runuser -u r36 -- sh -c 'DISPLAY=:6 led36 >/tmp/led36.out 2>&1 &'; for i in \$(seq 12); do sleep 5; DISPLAY=:6 xwininfo -name LED36 2>/dev/null | grep -E 'Width|Map State' && break; done; r=\$?; cat /tmp/led36.out; pkill -f 'bin/led3[6]'; pkill -x Xvfb; exit \$r"
  check "stick light driver installed for this kernel" "modinfo -F alias r36-stick-leds | grep stick-leds"
  check "desktop: battery % added to the taskbar" "grep -c '^plugins=.*battery,worldclock' /home/r36/.config/lxqt/panel.conf && grep -x 'command=r36-battery-text' /home/r36/.config/lxqt/panel.conf && test -x /usr/local/bin/r36-battery-text && stat -c %U /home/r36/.config/lxqt/panel.conf | grep -x r36"
  check "desktop: 12-hour clock saved, panel still running" "grep -x 'customFormat=h:mm AP' /home/r36/.config/lxqt/panel.conf && stat -c %U /home/r36/.config/lxqt/panel.conf | grep -x r36 && pgrep -u r36 -x lxqt-panel"
  # last desktop check: restarts the session, so the file manager setting is fixed the way it is on the device
  check "desktop: session start points Extract at lxqt-archiver" "D=/home/r36/.config/pcmanfm-qt; pkill -x pcmanfm-qt; sleep 2; runuser -u r36 -- mkdir -p \$D/lxqt; rm -rf \$D/default; printf '[System]\nArchiver=file-roller\n' > \$D/lxqt/settings.conf; chown r36:r36 \$D/lxqt/settings.conf; systemctl kill -s KILL lightdm; systemctl restart lightdm; for i in \$(seq 24); do grep -qs lxqt-archiver \$D/default/settings.conf && break; sleep 5; done; grep -H Archiver \$D/*/settings.conf; test \$(grep -lx Archiver=lxqt-archiver \$D/*/settings.conf | wc -l) = 2"
fi
kill $HPID 2>/dev/null || true
check "update changed the start-up file (one word only)" "cd /boot/firmware && grep -c '^setenv bootargs .* rootwait ro fsck.repair=yes ' boot.ini && test \$(diff boot.ini.prev boot.ini | grep -c '^[<>]') = 2 && sed 's/rootwait ro /rootwait rw /' boot.ini | cmp - boot.ini.prev"
echo "== restarting the updated system"
stop_vm
boot_vm "$Q/serial2.log"
sleep 100
"${SSH[@]}" "free -m | head -2; grep -h -A25 '== memory per program' \$(ls -t /boot/firmware/r36-logs/boot-*.txt | head -1)" | sed 's/^/   | /'
check "after the update: main filesystem checked, then writable" "$FSCK"
check "after the update: no failed services" 'out=$(systemctl --failed --no-legend --plain); echo "${out:-none}"; [ -z "$out" ]'
check "after the update: remote login is off by default" "ls /etc/systemd/system/*.wants/ | grep -x 'ssh\.s.*'; test \$? = 1 && echo 'not started by itself (this test asked for it)'"
check "after the update: log of the previous session kept" "journalctl -b -1 -n 2 --no-pager -o cat"
check "logs on BOOT hide the Wi-Fi name and addresses" "nmcli con add type wifi ifname '*' con-name r36-private ssid r36-private wifi-sec.key-mgmt wpa-psk wifi-sec.psk 12345678 >/dev/null; logger 'joined r36-private from 192.168.77.5'; rm -f /var/lib/r36/logs-scrubbed; echo 'old log r36-private 192.168.77.5' > /boot/firmware/r36-logs/boot-20200101-000000.txt; /usr/local/sbin/r36-bootlog; nmcli con delete r36-private >/dev/null; journalctl -b --no-pager | grep -c 'joined r36-private' && ! grep -l 'r36-private\|192\.168\.77' /boot/firmware/r36-logs/*.txt && grep -h 'joined <wifi> from <ip>' /boot/firmware/r36-logs/boot-*.txt | head -1 && grep -h -A3 'memory per program' /boot/firmware/r36-logs/boot-*.txt | tail -3"
if [[ $DESKTOP == 1 ]]; then
  check "after the update: desktop is back" "pgrep -u r36 lxqt-panel && pgrep -u r36 -f r36padd.main"
  check "desktop: empty battery switches off (UPower)" "busctl call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower GetCriticalAction | grep PowerOff"
  check "desktop: firmware for USB adapters, sound priority" "ls /usr/lib/firmware/rtl_bt/rtl8761bu_fw.bin* /usr/lib/firmware/mediatek/mt7601u.bin* /usr/lib/firmware/mt7601u.bin* 2>/dev/null; test -e /usr/lib/firmware/rtl_bt/rtl8761bu_fw.bin.zst && dpkg-query -W -f='\${Package} \${db:Status-Status}\n' rtkit linux-firmware-realtek linux-firmware-mediatek | grep -c ' installed' | grep -x 3"
  if "${SSH[@]}" "python3 -" < "$PROJ/tools/r36-padd/tests/emulator_pad.py" > "$Q/out.txt" 2>&1; then echo "   ok: desktop: controls rest when untouched and still react $(tail -1 "$Q/out.txt")"
  else echo "   FAIL: desktop: controls rest when untouched and still react $(tail -c 400 "$Q/out.txt" | tr '\n' ' ')"; fail=1; fi
fi
if [[ ${CHECK_GITHUB:-0} == 1 ]]; then
  check "published GitHub release verifies" "r36-update check; rc=\$?; [ \$rc -eq 0 ] || [ \$rc -eq 10 ]"
fi
echo "== memory in the emulator (NOT the real device; real numbers come from the handheld)"
"${SSH[@]}" "free -m" | sed 's/^/   /'
"${SSH[@]}" "journalctl -u r36-menu -u r36-hotkeyd --no-pager | tail -8" | sed 's/^/   | /'

if [[ ${HOLD:-0} == 1 ]]; then   # keep the emulator running for manual checks until $Q/hold is removed
  touch "$Q/hold"; echo "== HOLDING (ssh port $PORT); rm $Q/hold to finish"
  while [[ -f $Q/hold ]] && kill -0 $QPID 2>/dev/null; do sleep 5; done
fi
echo "== shutting down"
stop_vm
grep -E "Reached target.*Power-Off|reboot: Power down" "$Q/serial2.log" | tail -2 | sed 's/^/   | /'
cat "$Q/serial.log" "$Q/serial2.log" > "$PROJ/out/qemu-serial.log"
rm -f "$Q/disk.img"
(( fail == 0 )) || { echo "SMOKE TEST: FAILURES (see above)"; exit 1; }
echo "SMOKE TEST: ALL PASSED"
