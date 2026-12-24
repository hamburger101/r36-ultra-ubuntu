# Emulated handheld for the tests (QEMU "virt" computer, 1 GB, 720 x 720 screen).
# Source it after setting WORK, then: vm_disk <image> <work folder> <port>, boot_vm, stop_vm.
# It starts the kernel and the start-up options that are on the image's own BOOT
# partition, like the handheld's U-Boot does, so a wrong file there shows up here.
KEY="$WORK/keys/r36_bringup_ed25519"

vm_disk() {   # works on a throwaway copy; the image itself is not changed
  Q=$2 PORT=$3 QPID= HPID=
  rm -rf "$Q" && mkdir -p "$Q"
  cp --sparse=always "$1" "$Q/disk.img"
  truncate -s 4G "$Q/disk.img"          # pretend the card is bigger, so root-grow has work to do
  SSH=(ssh -q -i "$KEY" -p "$PORT" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
       -o ConnectTimeout=5 -o ServerAliveInterval=15 root@127.0.0.1)
  trap 'kill $QPID $HPID 2>/dev/null || true; rm -f "$Q/disk.img"' EXIT
}

boot_vm() {   # $1 = file for the kernel messages; needs a login over SSH within 5 minutes
  mcopy -n -o -i "$Q/disk.img@@16M" ::Image "$Q/Image"
  local args
  args=$(mtype -i "$Q/disk.img@@16M" ::boot.ini | tr -d '\r' | sed -n 's/^setenv bootargs "\(.*\)"$/\1/p')
  [[ -n $args ]] || { echo "ERROR: no bootargs in boot.ini"; exit 1; }
  # Remote login is off by default, so the test asks for it here.
  qemu-system-aarch64 -M virt -cpu cortex-a53 -smp 4 -m 1024 -nographic -no-reboot -kernel "$Q/Image" \
    -append "$args console=ttyAMA0 loglevel=4 systemd.wants=ssh.service" \
    -drive file="$Q/disk.img",if=none,format=raw,id=d0 -device virtio-blk-device,drive=d0 \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:"$PORT"-:22 -device virtio-net-device,netdev=n0 \
    -global virtio-mmio.force-legacy=false -device virtio-gpu-device,xres=720,yres=720 \
    -monitor "unix:$Q/mon.sock,server,nowait" > "$1" 2>&1 &
  QPID=$!
  for _ in $(seq 100); do
    "${SSH[@]}" true 2>/dev/null && return
    kill -0 $QPID 2>/dev/null || break
    sleep 3
  done
  echo "ERROR: no SSH login after boot"; tail -60 "$1"; exit 1
}

stop_vm() {
  "${SSH[@]}" "systemctl poweroff" || true
  for _ in $(seq 60); do kill -0 $QPID 2>/dev/null || return 0; sleep 1; done
  echo "   note: emulator did not switch off by itself"; kill $QPID 2>/dev/null || true
}

fail=0
check() {   # name, command inside the emulator
  if "${SSH[@]}" "$2" > "$Q/out.txt" 2>&1; then echo "   ok: $1 $(head -c 160 "$Q/out.txt" | tr '\n' ' ')"
  else echo "   FAIL: $1 $(head -c 300 "$Q/out.txt" | tr '\n' ' ')"; fail=1; fi
}
wait_for() {   # seconds, command: returns as soon as it succeeds (the check after it decides)
  "${SSH[@]}" "for i in \$(seq $(( $1 / 2 ))); do if $2; then exit 0; fi; sleep 2; done; exit 1" >/dev/null 2>&1 \
    || echo "   note: waited $1 s in vain for: $2"
}
DESKTOP_UP="pgrep -u r36 -x lxqt-panel && pgrep -u r36 -f r36padd.main && pgrep -u r36 -x openbox"
BOOTLOG_DONE="systemctl show -p ExecMainExitTimestampMonotonic --value r36-bootlog.service | grep -qx '[1-9][0-9]*'"

# checks used by more than one test
FSCK='systemctl show -p ConditionResult -p Result --value systemd-fsck-root.service | paste -sd" " | grep -E "yes.*success|success.*yes" && findmnt -no OPTIONS / | grep "^rw,"'
NOFAIL='out=$(systemctl --failed --no-legend --plain); echo "${out:-none}"; [ -z "$out" ]'
SSH_OFF="ls /etc/systemd/system/*.wants/ | grep -x 'ssh\.s.*'; test \$? = 1 && echo 'not started by itself (this test asked for it)'"
DRIVERS='for m in rocknix-singleadc-joypad rk915 r36-stick-leds gpio-vibra panfrost; do modinfo -F vermagic $m | grep -q "^$(uname -r) " || { echo "$m does not fit $(uname -r)"; exit 1; }; done; modprobe rk915 && lsmod | grep -o "^rk915" && uname -r'
