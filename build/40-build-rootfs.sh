#!/usr/bin/env bash
# Stage 2 — build the bring-up root filesystem (official Ubuntu 26.04 arm64
# packages from ports.ubuntu.com) into a plain directory. No disks, loop
# devices or partitions are touched: the output is just files.
set -euo pipefail
PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
KOUT="$WORK/kernel/out"
# DESKTOP=1 builds the Stage 3 image: the same system plus the LXQt desktop
DESKTOP="${DESKTOP:-0}"
if [[ $DESKTOP == 1 ]]; then RF="$WORK/rootfs-desktop"; else RF="$WORK/rootfs-bringup"; fi
KEYS="$WORK/keys"
MIRROR=http://ports.ubuntu.com/ubuntu-ports
SUITE=resolute
source "$PROJ/build/lib-space.sh"
check_space $([[ $DESKTOP == 1 ]] && echo 10 || echo 6)

KREL=$(cat "$KOUT/kernelrelease")
echo "== kernel $KREL"

# GNU install (see 30-build-kernel.sh)
SHIM="$WORK/gnubin"; mkdir -p "$SHIM"; ln -sf /usr/bin/gnuinstall "$SHIM/install"; export PATH="$SHIM:$PATH"

mkdir -p "$KEYS"; chmod 700 "$KEYS"
[[ -f $KEYS/r36_bringup_ed25519 ]] || ssh-keygen -q -t ed25519 -N '' -C r36-bringup -f "$KEYS/r36_bringup_ed25519"
[[ -f $KEYS/rk915-mac ]] || printf '02:36:%02x:%02x:%02x:%02x\n' $((RANDOM%256)) $((RANDOM%256)) $((RANDOM%256)) $((RANDOM%256)) > "$KEYS/rk915-mac"

LISTS=("$PROJ/rootfs/packages-bringup.list")
[[ $DESKTOP == 1 ]] && LISTS+=("$PROJ/rootfs/packages-desktop.list")
PKGS=$(cat "${LISTS[@]}" | grep -vE '^\s*(#|$)' | sort -u | paste -sd, -)
rm -rf "$RF"
echo "== mmdebstrap $SUITE arm64 (downloads $([[ $DESKTOP == 1 ]] && echo '~700-900' || echo '~150-250') MB of official Ubuntu packages)"
mmdebstrap --mode=root --architectures=arm64 --variant=minbase \
  --components=main,universe \
  --aptopt='APT::Install-Recommends "false"' \
  --dpkgopt='path-exclude=/usr/share/man/*' \
  --dpkgopt='path-exclude=/usr/share/locale/*' \
  --dpkgopt='path-include=/usr/share/locale/locale.alias' \
  --dpkgopt='path-exclude=/usr/share/doc/*' \
  --dpkgopt='path-include=/usr/share/doc/*/copyright' \
  --include="$PKGS" \
  "$SUITE" "$RF" \
  "deb $MIRROR $SUITE main universe" \
  "deb $MIRROR $SUITE-updates main universe" \
  "deb $MIRROR $SUITE-security main universe"

echo "== overlay (configuration files, services, helper scripts)"
rsync -rlt --chown=root:root --chmod=D755,F644 "$PROJ/rootfs/bringup-overlay/" "$RF/"
chmod 755 "$RF"/usr/local/sbin/* "$RF"/usr/local/bin/* "$RF/etc/kernel/postinst.d/zz-r36-bootfiles"
test -s "$RF/etc/r36/update-signing.pem" || { echo "ERROR: update signing public key missing"; exit 1; }
VERSION=$(tr -d ' \r\n' < "$PROJ/VERSION")
printf 'VERSION=%s\nNAME="R36 Ultra Ubuntu"\n' "$VERSION" > "$RF/etc/r36-release"
echo "   version $VERSION"
mkdir -p "$RF/boot/firmware"

echo "== kernel package $KREL"
cp "$KOUT"/linux-image-*.deb "$RF/tmp/"
chroot "$RF" env R36_IMAGE_BUILD=1 dpkg -i /tmp/$(basename "$KOUT"/linux-image-*.deb)
rm -f "$RF"/tmp/*.deb
chroot "$RF" apt-mark hold "linux-image-$KREL" >/dev/null

echo "== out-of-tree drivers (joypad, RK915 Wi-Fi) + firmware"
cp -a "$KOUT/extra-modules/lib/." "$RF/usr/lib/"
chroot "$RF" depmod -a "$KREL"
echo "options rk915 macaddr=$(cat "$KEYS/rk915-mac")" > "$RF/etc/modprobe.d/rk915.conf"
for m in rocknix-singleadc-joypad rk915; do
  echo "   $m: $(chroot "$RF" modinfo -k "$KREL" -F alias "$m" | head -3 | paste -sd' ' -)"
done

echo "== settings menu, updater, hotkeys and self-test programs (/opt/r36)"
mkdir -p "$RF/opt/r36"
rsync -r --exclude __pycache__ --chmod=D755,F644 "$PROJ/tools/r36-selftest/r36selftest" "$PROJ/tools/r36-menu/r36menu" \
  "$PROJ/tools/r36-padd/r36padd" "$RF/opt/r36/"
chroot "$RF" env PYTHONPATH=/opt/r36 python3 -c "import r36menu.main, r36menu.hotkeyd, r36menu.update, r36selftest.main, r36padd.main, r36padd.sdlmap" \
  || { echo "ERROR: menu programs do not import"; exit 1; }

if [[ ${SKIP_FIRST_SELFTEST:-0} == 1 ]]; then
  mkdir -p "$RF/var/lib/r36" && : > "$RF/var/lib/r36/selftest-done"
  echo "   first-boot self-test skipped for this build (menu opens directly)"
fi

echo "== SSH key (key-only root login for development over USB/Ethernet)"
install -d -m 700 "$RF/root/.ssh"
install -m 600 "$KEYS/r36_bringup_ed25519.pub" "$RF/root/.ssh/authorized_keys"
rm -f "$RF"/etc/ssh/ssh_host_*          # regenerated on the device at first boot

if [[ $DESKTOP == 1 ]]; then
  echo "== desktop: LXQt + Openbox, user 'r36' logged in automatically"
  rsync -rlt --exclude __pycache__ --chown=root:root --chmod=D755,F644 "$PROJ/rootfs/desktop-overlay/" "$RF/"
  chmod 755 "$RF/usr/local/bin/r36-padd" "$RF/usr/local/bin/r36-settings" "$RF/usr/local/bin/r36-battery-text" \
    "$RF/usr/local/bin/led36" "$RF/usr/local/sbin/r36-leds"
  chmod 440 "$RF/etc/sudoers.d/r36"
  chroot "$RF" visudo -cqf /etc/sudoers.d/r36 || { echo "ERROR: sudoers file invalid"; exit 1; }
  groups=""
  for g in sudo audio video input render plugdev netdev bluetooth; do
    chroot "$RF" getent group "$g" >/dev/null && groups="$groups,$g"
  done
  chroot "$RF" useradd -m -s /bin/bash -c "R36 Ultra" -G "${groups#,}" r36
  chroot "$RF" passwd -l r36 >/dev/null          # no password login; sudo needs none
  echo "   user r36, groups: $(chroot "$RF" id -nG r36)"
  rsync -rlt --chmod=D755,F644 "$PROJ/rootfs/desktop-home/" "$RF/home/r36/"
  # Openbox: normal windows open maximised (720 x 720 screen), the on-screen
  # keyboard stays small at the bottom; larger title font
  sed -i 's#<size>[89]</size>#<size>11</size>#g' "$RF/etc/xdg/openbox/rc.xml"
  chmod 755 "$RF/usr/local/sbin/r36-openbox-rules"
  python3 "$RF/usr/local/sbin/r36-openbox-rules" "$RF/etc/xdg/openbox/rc.xml"
  grep -q 'class="Onboard"' "$RF/etc/xdg/openbox/rc.xml" || { echo "ERROR: openbox rules not added"; exit 1; }
  install -d "$RF/home/r36/.config/openbox"
  cp "$RF/etc/xdg/openbox/rc.xml" "$RF/home/r36/.config/openbox/rc.xml"
  cp "$RF/etc/xdg/openbox/rc.xml" "$RF/home/r36/.config/openbox/lxqt-rc.xml"
  ls "$RF/usr/share/icons/breeze/places/32/start-here-kde.svg" >/dev/null || { echo "ERROR: menu icon missing"; exit 1; }
  # sound server for every desktop user (PipeWire with PulseAudio compatibility)
  systemctl --root="$RF" --global enable pipewire.socket pipewire-pulse.socket wireplumber.service >/dev/null 2>&1
  for u in pipewire.socket pipewire-pulse.socket wireplumber.service; do
    systemctl --root="$RF" --global is-enabled "$u" >/dev/null 2>&1 || { echo "ERROR: user unit $u not enabled"; exit 1; }
  done
  chroot "$RF" chown -R r36:r36 /home/r36
  # hardware was tested on the bring-up image; the self-test needs the console
  mkdir -p "$RF/var/lib/r36" && : > "$RF/var/lib/r36/selftest-done"
fi

echo "== services"
systemctl --root="$RF" enable r36-menu.service r36-hotkeyd.service r36-update-check.timer r36-growroot.service \
  r36-bootlog.timer systemd-networkd.service systemd-resolved.service \
  NetworkManager.service systemd-timesyncd.service >/dev/null 2>&1 || true
# remote login: off until switched on in R36 Settings > Wi-Fi
systemctl --root="$RF" disable ssh.service ssh.socket >/dev/null 2>&1 || true
mkdir -p "$RF/var/lib/r36" && : > "$RF/var/lib/r36/ssh-default-off"
# nothing waits for the network at start-up (faster boot; the menu copes)
systemctl --root="$RF" disable NetworkManager-wait-online.service systemd-networkd-wait-online.service >/dev/null 2>&1 || true
systemctl --root="$RF" disable apt-daily.timer apt-daily-upgrade.timer e2scrub_all.timer \
  fstrim.timer motd-news.timer dpkg-db-backup.timer >/dev/null 2>&1 || true
systemctl --root="$RF" mask getty@tty1.service >/dev/null 2>&1 || true
if [[ $DESKTOP == 1 ]]; then
  # the desktop replaces the console menu (R36 Settings opens it in a window)
  systemctl --root="$RF" disable r36-menu.service >/dev/null 2>&1
  systemctl --root="$RF" enable lightdm.service earlyoom.service >/dev/null 2>&1 || true
  systemctl --root="$RF" set-default graphical.target >/dev/null
  MENU_UNITS="lightdm.service earlyoom.service"
  systemctl --root="$RF" is-enabled r36-menu.service >/dev/null 2>&1 && { echo "ERROR: console menu still enabled"; exit 1; }
else
  MENU_UNITS="r36-menu.service"
fi
for u in $MENU_UNITS r36-hotkeyd.service r36-update-check.timer r36-growroot.service r36-bootlog.timer \
         NetworkManager.service systemd-timesyncd.service; do
  if systemctl --root="$RF" is-enabled "$u" >/dev/null 2>&1; then echo "   enabled: $u"; else echo "ERROR: $u not enabled"; exit 1; fi
done
echo "== apt must never install Ubuntu's generic kernels (they cannot boot the R36 Ultra)"
# mmdebstrap removed the package lists; fetch them (host DNS only for this step)
rm -f "$RF/etc/resolv.conf"; cp -L /etc/resolv.conf "$RF/etc/resolv.conf"
chroot "$RF" apt-get update -qq
for p in linux-generic linux-image-generic flash-kernel; do
  cand=$(chroot "$RF" apt-cache policy "$p" | sed -n 's/^ *Candidate: //p')
  if [[ $cand == "(none)" ]]; then echo "   ok: $p blocked"; else echo "ERROR: $p installable (candidate '$cand')"; exit 1; fi
done
# the handheld itself uses systemd-resolved
ln -sfn ../run/systemd/resolve/stub-resolv.conf "$RF/etc/resolv.conf"

echo "== tidy"
: > "$RF/etc/machine-id"                # new ID generated at first boot
rm -rf "$RF"/var/lib/apt/lists/* "$RF"/var/cache/apt/*.bin "$RF"/var/cache/apt/archives/*.deb
test -s "$RF/boot/firmware/Image" && test -s "$RF/boot/firmware/rk3326-r36ultra.dtb" || { echo "ERROR: boot files missing"; exit 1; }
du -sh "$RF" "$RF/usr/lib/modules"
echo DONE
