#!/bin/bash
# apply.sh — runs ON THE HANDHELD as root, from inside an update payload
# whose signature and checksum r36-update has already verified.
# Payload layout (all optional):
#   files/         copied over / (system files, services, /opt/r36 programs)
#   packages.txt   Ubuntu packages that must be installed (from Ubuntu's servers)
#   services.txt   systemd units to enable
#   console-services.txt  units enabled only on the console (test) image
#   desktop/files/, desktop/packages.txt  only on the desktop image
#   remove.txt     files to delete (absolute paths, one per line)
#   debs/*.deb     new R36 kernel package (old Image/DTB kept as *.prev)
#   modules/       extra kernel modules + firmware (joypad, RK915)
set -euo pipefail
S="${R36_STAGE:?}"
# A copy of this run's output on BOOT, readable on a Windows PC (the full log
# in /var/log is on the Linux partition, which Windows cannot open).
if mkdir -p /boot/firmware/r36-logs 2>/dev/null; then
  exec > >(tee -a "/boot/firmware/r36-logs/update-$(date +%Y%m%d-%H%M%S).txt") 2>&1
fi
say() { echo "== $*"; }
DESKTOP=0
[[ -f /etc/lightdm/lightdm.conf.d/50-r36.conf ]] && id r36 >/dev/null 2>&1 && DESKTOP=1
say "system kind: $([[ $DESKTOP == 1 ]] && echo desktop || echo console)"
if [[ $DESKTOP == 1 && -s $S/desktop/packages.txt ]]; then
  cat "$S/desktop/packages.txt" >> "$S/packages.txt"
fi

if [[ -s $S/packages.txt ]]; then
  missing=""
  for p in $(grep -vE '^\s*(#|$)' "$S/packages.txt"); do
    dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "ok installed" || missing="$missing $p"
  done
  if [[ -n $missing ]]; then
    say "installing Ubuntu packages:$missing"
    # Not fatal: an apt problem (Wi-Fi, an interrupted earlier install) used to stop
    # the whole update with code 100. The rest of the update still installs.
    dpkg --configure -a || true
    # Ubuntu rejects downloads while the clock is behind ("not valid yet"); the RK817
    # clock can lose its time, so wait (max 90 s) for internet time if it is switched on.
    if [[ $(timedatectl show -p NTP --value 2>/dev/null) == yes ]]; then
      for _ in $(seq 90); do
        [[ $(timedatectl show -p NTPSynchronized --value 2>/dev/null) == yes ]] && break
        sleep 1
      done
    fi
    if ! { apt-get -o DPkg::Lock::Timeout=120 update && \
           apt-get -o DPkg::Lock::Timeout=120 install -y --no-install-recommends $missing; }; then
      say "WARNING: could not install:$missing (the next update tries again)"
    fi
  fi
fi

if compgen -G "$S/debs/*.deb" > /dev/null; then
  D=$(echo "$S"/debs/*.deb)                        # one kernel per update
  PKG=$(dpkg-deb -f "$D" Package) NEW=${PKG#linux-image-} RUN=$(uname -r) B=/boot/firmware
  if [[ $(dpkg-query -W -f='${db:Status-Status} ${Version}' "$PKG" 2>/dev/null) == "installed $(dpkg-deb -f "$D" Version)" ]] &&
     grep -aqF "Linux version $NEW " "$B/Image"; then
    say "kernel $NEW is already installed"
  else
    say "kernel $NEW (previous kernel kept as Image.prev / *.dtb.prev on BOOT)"
    # .prev must be the kernel that is running, because that one is known to start. If an
    # earlier update already put a newer, never started kernel on BOOT, .prev is right as it is.
    if grep -aqF "Linux version $RUN " "$B/Image" || [[ ! -f $B/Image.prev ]]; then
      for f in Image rk3326-r36ultra.dtb; do
        [[ -f $B/$f ]] && cp -f "$B/$f" "$B/$f.prev"
      done
    fi
    dpkg -i "$D"
    apt-mark hold "$PKG" > /dev/null
  fi
  # Each kernel has its own drivers in /usr/lib/modules. Keep the new and the running one, and
  # the backup on BOOT: it is a third one when an update brings the kernel that is running.
  PREV=$(grep -ao 'Linux version [0-9][^ ]*' "$B/Image.prev" 2>/dev/null | head -1 | cut -d' ' -f3) || PREV=
  for p in $(dpkg-query -W -f='${Package}\n' 'linux-image-*-r36ultra' 2>/dev/null); do
    k=${p#linux-image-}
    [[ $k == "$NEW" || $k == "$RUN" || $k == "$PREV" || ! $k =~ ^[0-9][0-9a-z.-]*-r36ultra$ ]] && continue
    say "removing old kernel $k"
    apt-mark unhold "$p" > /dev/null || true
    dpkg --purge "$p" && rm -rf "/usr/lib/modules/$k" || say "WARNING: could not remove $p"
  done
fi

if [[ -d $S/modules ]]; then
  say "R36 drivers and firmware"
  cp -a "$S/modules/." /usr/lib/
  for k in /usr/lib/modules/*/; do depmod -a "$(basename "$k")"; done
fi

if [[ -d $S/files ]]; then
  say "system files"
  if [[ -d $S/files/opt/r36 ]]; then
    # replace the programs as a whole so removed files do not linger
    rm -rf /opt/r36.new
    cp -a "$S/files/opt/r36" /opt/r36.new
    rm -rf /opt/r36.old
    [[ -d /opt/r36 ]] && mv /opt/r36 /opt/r36.old
    mv /opt/r36.new /opt/r36
    rm -rf /opt/r36.old "$S/files/opt/r36"
  fi
  cp -a "$S/files/." /
  if [[ $DESKTOP == 1 && -d $S/desktop/files ]]; then
    cp -a "$S/desktop/files/." /
    chmod 440 /etc/sudoers.d/r36
    if [[ -f /usr/local/sbin/r36-openbox-rules ]]; then
      chmod 755 /usr/local/sbin/r36-openbox-rules
      /usr/local/sbin/r36-openbox-rules /etc/xdg/openbox/rc.xml \
        /home/r36/.config/openbox/rc.xml /home/r36/.config/openbox/lxqt-rc.xml
      chown r36:r36 /home/r36/.config/openbox/*.xml 2>/dev/null || true
    fi
    if [[ -d $S/desktop/retroarch-autoconfig ]]; then
      install -d -o r36 -g r36 /home/r36/.config/retroarch /home/r36/.config/retroarch/autoconfig \
        /home/r36/.config/retroarch/autoconfig/udev
      install -m 644 -o r36 -g r36 "$S"/desktop/retroarch-autoconfig/*.cfg /home/r36/.config/retroarch/autoconfig/udev/
    fi
    P=/home/r36/.config/lxqt/panel.conf      # battery % next to the clock (2026.12.15.13)
    if [[ -f $P ]] && ! grep -q '^\[battery\]' "$P"; then
      sed -i 's/^\(plugins=.*\)worldclock/\1battery,worldclock/' "$P"
      printf '\n[battery]\ntype=customcommand\ncommand=r36-battery-text\nrepeat=true\nrepeatTimer=30\n' >> "$P"
      chown r36:r36 "$P"
    fi
  fi
fi

if [[ -s $S/remove.txt ]]; then
  while read -r f; do
    [[ $f == /* && $f != *..* ]] && rm -f -- "$f"
  done < <(grep -vE '^\s*(#|$)' "$S/remove.txt")
fi

say "services"
systemctl daemon-reload
if [[ -s $S/services.txt ]]; then
  systemctl enable $(grep -vE '^\s*(#|$)' "$S/services.txt") 2>&1 | grep -v '^Created symlink' || true
fi
if [[ $DESKTOP == 0 && -s $S/console-services.txt ]]; then
  systemctl enable $(grep -vE '^\s*(#|$)' "$S/console-services.txt") 2>&1 | grep -v '^Created symlink' || true
fi
# Remote login is off by default since 2026.12.15.19 (after the restart; R36 Settings >
# Wi-Fi turns it on). Only once, so later updates keep the user's choice.
if [[ ! -e /var/lib/r36/ssh-default-off ]]; then
  systemctl disable ssh.service ssh.socket 2>/dev/null || true
  mkdir -p /var/lib/r36 && touch /var/lib/r36/ssh-default-off
fi
# USB-C is host-only since 2026.12.15.9; the network gadget would hang the port
systemctl disable r36-usb-gadget.service 2>/dev/null || true
systemctl try-restart r36-hotkeyd.service || true
# log settings count from now on; without the flush this session would not reach the card
{ systemctl restart systemd-journald.service && journalctl --flush; } || true
# Start with the main filesystem read-only: Ubuntu then checks it and makes it writable
# itself (2026.12.15.19). Same length, checked before it replaces the old file.
B=/boot/firmware/boot.ini
if grep -q '^setenv bootargs .* rootwait rw ' "$B" 2>/dev/null; then
  say "start-up file: check the main filesystem at every start (old one kept as boot.ini.prev)"
  sed '/^setenv bootargs /s/ rootwait rw / rootwait ro /' "$B" > "$B.new"
  cp -f "$B" "$B.prev"
  sync
  if [[ $(wc -c < "$B.new") == $(wc -c < "$B") ]] && grep -q '^setenv bootargs .* rootwait ro ' "$B.new"; then
    mv -f "$B.new" "$B"
  else
    say "WARNING: start-up file left as it was"
    rm -f "$B.new"
  fi
fi
sync
say "done"
