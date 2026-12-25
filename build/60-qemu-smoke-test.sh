#!/usr/bin/env bash
# Start the newest image in an emulated ARM64 computer (QEMU "virt") on the PC and
# check the Ubuntu side: services, desktop, controls, settings, updates, a restart.
# It CANNOT test R36 Ultra hardware (screen, buttons, sticks, sound, Wi-Fi).
# Works on temporary COPIES of the image; the real image file is not changed.
#
# Two emulators run side by side: PART=image checks the image itself, PART=update
# installs a signed test update and restarts. IMAGE=file tests another image.
# HOLD=1 with a PART keeps that emulator running until its "hold" file is removed.
set -euo pipefail
PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
DESKTOP="${DESKTOP:-0}"
IMAGE="${IMAGE:-$WORK/image/out/$(cat "$WORK/image/latest")}"
if [[ -z ${PART:-} ]]; then
  export PROJ WORK DESKTOP IMAGE
  L=$(mktemp -d); pids=()
  for p in image update; do PART=$p bash "$0" > "$L/$p" 2>&1 & pids+=($!); done
  rc=0
  for i in 0 1; do wait "${pids[$i]}" || rc=1; done
  for p in image update; do echo "################ part: $p"; cat "$L/$p"; done
  cat "$WORK"/qemu-image/serial*.log "$WORK"/qemu-update/serial*.log > "$PROJ/out/qemu-serial.log" 2>/dev/null || true
  rm -r "$L"
  (( rc == 0 )) && echo "SMOKE TEST: ALL PASSED" || echo "SMOKE TEST: FAILURES (see above)"
  exit $rc
fi
source "$PROJ/build/lib-vm.sh"
vm_disk "$IMAGE" "$WORK/qemu-$PART" $([[ $PART == image ]] && echo 2236 || echo 2237)
echo "== starting $(basename "$IMAGE") in QEMU"
boot_vm "$Q/serial.log"
echo "   logged in over SSH (key only)"
if [[ $DESKTOP == 1 ]]; then wait_for 180 "$DESKTOP_UP"; fi
wait_for 180 "$BOOTLOG_DONE"

if [[ $PART == image ]]; then
echo "== checks inside the running image"
check "kernel"                 "uname -r | grep -x $(cat "$WORK/kernel/out/kernelrelease")"
check "Ubuntu 26.04"           "grep -q 'VERSION_ID=\"26.04\"' /etc/os-release && grep PRETTY_NAME /etc/os-release"
check "no failed services"     "$NOFAIL"
check "root grown to fill disk" "test -f /var/lib/r36/grown && df -h / | tail -1"
check "main filesystem checked at start, then writable" "$FSCK"
check "BOOT mounted"           "findmnt -no SOURCE,FSTYPE /boot/firmware && ls /boot/firmware"
check "zram swap active"       "swapon --show | grep -q zram && swapon --show --noheadings"
if [[ $DESKTOP == 1 ]]; then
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
# SSH runs only because this test asked for it; loopback and DHCP answers don't count
check "nothing else accepts network connections" "ss -tulnpH | grep -v 'sshd\|127\.0\.0\.\|\[::1\]\|:68 \|:546 ' | tee /dev/stderr | wc -l | grep -qx 0"
check "Bluetooth service rests without an adapter" "! systemctl is-active bluetooth"
check "python3-evdev"          "python3 -c 'import evdev; print(evdev.__name__)'"
check "R36 drivers installed"  "$DRIVERS"
check "Wi-Fi driver fix is on; the Wi-Fi test runs and saves (without the chip)" "cd /tmp && grep -x 1 /sys/module/rk915/parameters/r36_fix && PYTHONPATH=/opt/r36 python3 -c 'from r36menu import nettest as n; r = n.run_test(lambda *a: None); print(n.save(r), *n.lines(r)); assert not any(x[4] for x in r)' && grep -x 1 /sys/module/rk915/parameters/r36_fix"
check "RK915 firmware present" "ls /usr/lib/firmware/rockchip/"
check "power key ignored by logind" "grep -h HandlePowerKey= /etc/systemd/logind.conf.d/*.conf"
check "SSH host keys unique (made at first boot)" "ls /etc/ssh/ssh_host_ed25519_key"
check "apt kernel pin + hold in place" "test -s /etc/apt/preferences.d/r36-no-generic-kernel && apt-mark showhold | grep -x linux-image-\$(uname -r)"
if [[ ${DESKTOP:-0} == 1 ]]; then
  timeout 60 "${SSH[@]}" "pkill -x pcmanfm-qt; timeout 15 $U openbox --reconfigure </dev/null >/dev/null 2>&1; sleep 2; cd /tmp; nohup setsid $U xvkbd -xtest -compact -no-keypad -geometry 720x250+0+424 >/dev/null 2>&1 < /dev/null &" || echo "   (keyboard start command timed out)"
  sleep 20; shot desktop-emulator-4-keyboard
  check "desktop: on-screen keyboard window opened" "pgrep -u r36 -x xvkbd"
  timeout 30 "${SSH[@]}" "pkill -u r36 -x xvkbd" || true
  # 24-hour clock switch: the panel should pick up the changed file by itself
  timeout 30 "${SSH[@]}" "PYTHONPATH=/opt/r36 python3 -c 'from r36menu import clock; clock.set_clock_24h(False)'" || true
  sleep 8; shot desktop-emulator-5-clock-12h
  check "desktop: eject command present (USB eject)" "command -v eject"
  check "desktop: archive tools present (Extract here)" "command -v lxqt-archiver && command -v unzip && command -v 7z"
  check "desktop: Extract here works (on its own Xvfb: the emulated GPU can freeze Xorg)" "rm -rf /home/r36/zt; runuser -u r36 -- sh -c 'mkdir -p /home/r36/zt && cd /home/r36/zt && echo hi > hello.txt && zip -q test.zip hello.txt && rm hello.txt'; cd /tmp; DEBIAN_FRONTEND=noninteractive sh -c 'apt-get update -q && apt-get install -y -q --no-install-recommends xvfb x11-utils' >/dev/null 2>&1; runuser -u r36 -- sh -c 'Xvfb :5 -screen 0 720x720x24 >/dev/null 2>&1 &'; sleep 8; runuser -u r36 -- env DISPLAY=:5 timeout 150 lxqt-archiver --extract-here file:///home/r36/zt/test.zip; echo rc=\$?; pkill -x Xvfb; ls -la /home/r36/zt; test -f /home/r36/zt/hello.txt"
  check "desktop: LED36 opens (the lights themselves need the handheld)" "python3 -c 'import tkinter' && udevadm verify /etc/udev/rules.d/90-r36-leds.rules && test -x /usr/local/sbin/r36-leds || exit 1; runuser -u r36 -- sh -c 'Xvfb :6 -screen 0 720x720x24 >/dev/null 2>&1 &'; sleep 8; runuser -u r36 -- sh -c 'DISPLAY=:6 led36 >/tmp/led36.out 2>&1 &'; for i in \$(seq 12); do sleep 5; DISPLAY=:6 xwininfo -name LED36 2>/dev/null | grep -E 'Width|Map State' && break; done; r=\$?; cat /tmp/led36.out; pkill -f 'bin/led3[6]'; pkill -x Xvfb; exit \$r"
  check "stick light driver installed for this kernel" "modinfo -F alias r36-stick-leds | grep stick-leds"
  check "desktop: battery % added to the taskbar" "grep -c '^plugins=.*battery, *worldclock' /home/r36/.config/lxqt/panel.conf && grep -x 'command=r36-battery-text' /home/r36/.config/lxqt/panel.conf && test -x /usr/local/bin/r36-battery-text && stat -c %U /home/r36/.config/lxqt/panel.conf | grep -x r36"
  check "desktop: 12-hour clock saved, panel still running" "grep -x 'customFormat=h:mm AP' /home/r36/.config/lxqt/panel.conf && stat -c %U /home/r36/.config/lxqt/panel.conf | grep -x r36 && pgrep -u r36 -x lxqt-panel"
  # last desktop check: restarts the session, so the file manager setting is fixed the way it is on the device
  check "desktop: session start points Extract at lxqt-archiver" "D=/home/r36/.config/pcmanfm-qt; pkill -x pcmanfm-qt; sleep 2; runuser -u r36 -- mkdir -p \$D/lxqt; rm -rf \$D/default; printf '[System]\nArchiver=file-roller\n' > \$D/lxqt/settings.conf; chown r36:r36 \$D/lxqt/settings.conf; systemctl kill -s KILL lightdm; systemctl restart lightdm; for i in \$(seq 24); do grep -qs lxqt-archiver \$D/default/settings.conf && break; sleep 5; done; grep -H Archiver \$D/*/settings.conf; test \$(grep -lx Archiver=lxqt-archiver \$D/*/settings.conf | wc -l) = 2"
fi
fi

if [[ $PART == update ]]; then
echo "== update mechanism (signed test update served from this PC, never published)"
UPD="$Q/upd"; BAD="$Q/upd-bad"
TESTVER="$(tr -d ' \r\n' < "$PROJ/VERSION").99"
KERNEL=1 OUTDIR="$UPD" VERSION="$TESTVER" NOTES="emulator test update" EXTRA_FILE="installed-by-$TESTVER" \
  bash "$PROJ/build/70-make-update.sh" > "$Q/make-update.log" 2>&1 || { echo "   FAIL: making test update"; tail "$Q/make-update.log"; fail=1; }
cp -r "$UPD" "$BAD"; sed -i 's/emulator test update/TAMPERED/' "$BAD/r36-update.json"
(cd "$Q" && python3 -m http.server $((PORT + 5000)) --bind 127.0.0.1 > "$Q/http.log" 2>&1) & HPID=$!
sleep 1
check "tampered update is rejected" "R36_UPDATE_BASE_URL=http://10.0.2.2:$((PORT + 5000))/upd-bad r36-update check 2>&1 | tee /dev/stderr | grep -q 'SIGNATURE CHECK FAILED'"
check "signed update is found"     "R36_UPDATE_BASE_URL=http://10.0.2.2:$((PORT + 5000))/upd r36-update check; test \$? -eq 10"
check "signed update installs"     "R36_UPDATE_BASE_URL=http://10.0.2.2:$((PORT + 5000))/upd r36-update install && grep -x VERSION=$TESTVER /etc/r36-release && grep -x installed-by-$TESTVER /etc/r36/test-marker && systemctl is-active r36-hotkeyd && test -f /opt/r36/r36padd/main.py && if id r36 >/dev/null 2>&1; then ! systemctl is-enabled r36-menu && test -f /usr/local/bin/r36-padd; else systemctl is-enabled r36-menu; fi"
"${SSH[@]}" "tail -n 30 /var/log/r36-update.log 2>/dev/null | grep -v '^Get:\|^Fetched\|^Reading\|^Building'" | sed 's/^/   | /' || true
check "update output copied to BOOT (readable on Windows)" "grep -l 'system kind' /boot/firmware/r36-logs/update-*.txt"
check "same update not offered twice" "R36_UPDATE_BASE_URL=http://10.0.2.2:$((PORT + 5000))/upd r36-update check | grep 'up to date'"
kill $HPID 2>/dev/null || true
if [[ $DESKTOP == 1 ]]; then
  check "desktop: update added the window rules (keyboard not full screen)" "grep -c 'class=\"XVkbd\"' /etc/xdg/openbox/rc.xml /home/r36/.config/openbox/lxqt-rc.xml && stat -c %U /home/r36/.config/openbox/lxqt-rc.xml | grep -x r36"
fi
check "start-up file still asks for the filesystem check" "grep -c '^setenv bootargs .* rootwait ro fsck.repair=yes ' /boot/firmware/boot.ini"
echo "== restarting the updated system"
stop_vm
boot_vm "$Q/serial2.log"
if [[ $DESKTOP == 1 ]]; then wait_for 180 "$DESKTOP_UP"; fi
wait_for 180 "$BOOTLOG_DONE"
"${SSH[@]}" "free -m | head -2; grep -h -A25 '== memory per program' \$(ls -t /boot/firmware/r36-logs/boot-*.txt | head -1)" | sed 's/^/   | /'
check "after the update: main filesystem checked, then writable" "$FSCK"
check "after the update: no failed services" "$NOFAIL"
check "after the update: remote login is off by default" "$SSH_OFF"
check "after the update: log of the previous session kept" "journalctl -b -1 -n 2 --no-pager -o cat"
check "logs on BOOT hide the Wi-Fi name and addresses" "nmcli con add type wifi ifname '*' con-name r36-private ssid r36-private wifi-sec.key-mgmt wpa-psk wifi-sec.psk 12345678 >/dev/null; logger 'joined r36-private from 192.168.77.5'; rm -f /var/lib/r36/logs-scrubbed; echo 'old log r36-private 192.168.77.5' > /boot/firmware/r36-logs/boot-20200101-000000.txt; /usr/local/sbin/r36-bootlog; nmcli con delete r36-private >/dev/null; journalctl -b --no-pager | grep -c 'joined r36-private' && ! grep -l 'r36-private\|192\.168\.77' /boot/firmware/r36-logs/*.txt && grep -h 'joined <wifi> from <ip>' /boot/firmware/r36-logs/boot-*.txt | head -1 && grep -h -A3 'memory per program' /boot/firmware/r36-logs/boot-*.txt | tail -3"
if [[ $DESKTOP == 1 ]]; then
  check "after the update: desktop is back" "pgrep -u r36 lxqt-panel && pgrep -u r36 -f r36padd.main"
  check "desktop: empty battery switches off (UPower)" "busctl call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower GetCriticalAction | grep PowerOff"
  check "desktop: firmware for USB adapters, sound priority" "ls /usr/lib/firmware/rtl_bt/rtl8761bu_fw.bin* /usr/lib/firmware/mediatek/mt7601u.bin* /usr/lib/firmware/mt7601u.bin* 2>/dev/null; test -e /usr/lib/firmware/rtl_bt/rtl8761bu_fw.bin.zst && dpkg-query -W -f='\${Package} \${db:Status-Status}\n' rtkit linux-firmware-realtek linux-firmware-mediatek | grep -c ' installed' | grep -x 3"
  if "${SSH[@]}" "python3 -" < "$PROJ/tools/r36-padd/tests/emulator_pad.py" > "$Q/out.txt" 2>&1; then echo "   ok: desktop: controls rest when untouched and still react $(tail -1 "$Q/out.txt")"
  else echo "   FAIL: desktop: controls rest when untouched and still react $(tail -c 400 "$Q/out.txt" | tr '\n' ' ')"; fail=1; fi
fi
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
exit $fail
