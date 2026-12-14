#!/usr/bin/env bash
# Stage 2 — build the bring-up root filesystem (official Ubuntu 26.04 arm64
# packages from ports.ubuntu.com) into a plain directory. No disks, loop
# devices or partitions are touched: the output is just files.
set -euo pipefail
PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
KOUT="$WORK/kernel/out"
RF="$WORK/rootfs-bringup"
KEYS="$WORK/keys"
MIRROR=http://ports.ubuntu.com/ubuntu-ports
SUITE=resolute
source "$PROJ/build/lib-space.sh"
check_space 6

KREL=$(cat "$KOUT/kernelrelease")
echo "== kernel $KREL"

# GNU install (see 30-build-kernel.sh)
SHIM="$WORK/gnubin"; mkdir -p "$SHIM"; ln -sf /usr/bin/gnuinstall "$SHIM/install"; export PATH="$SHIM:$PATH"

mkdir -p "$KEYS"; chmod 700 "$KEYS"
[[ -f $KEYS/r36_bringup_ed25519 ]] || ssh-keygen -q -t ed25519 -N '' -C r36-bringup -f "$KEYS/r36_bringup_ed25519"
[[ -f $KEYS/rk915-mac ]] || printf '02:36:%02x:%02x:%02x:%02x\n' $((RANDOM%256)) $((RANDOM%256)) $((RANDOM%256)) $((RANDOM%256)) > "$KEYS/rk915-mac"

PKGS=$(grep -vE '^\s*(#|$)' "$PROJ/rootfs/packages-bringup.list" | paste -sd, -)
rm -rf "$RF"
echo "== mmdebstrap $SUITE arm64 (downloads ~150-250 MB of official Ubuntu packages)"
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
rsync -r --exclude __pycache__ --chmod=D755,F644 "$PROJ/tools/r36-selftest/r36selftest" "$PROJ/tools/r36-menu/r36menu" "$RF/opt/r36/"
chroot "$RF" env PYTHONPATH=/opt/r36 python3 -c "import r36menu.main, r36menu.hotkeyd, r36menu.update, r36selftest.main" \
  || { echo "ERROR: menu programs do not import"; exit 1; }

if [[ ${SKIP_FIRST_SELFTEST:-0} == 1 ]]; then
  mkdir -p "$RF/var/lib/r36" && : > "$RF/var/lib/r36/selftest-done"
  echo "   first-boot self-test skipped for this build (menu opens directly)"
fi

echo "== SSH key (key-only root login for development over USB/Ethernet)"
install -d -m 700 "$RF/root/.ssh"
install -m 600 "$KEYS/r36_bringup_ed25519.pub" "$RF/root/.ssh/authorized_keys"
rm -f "$RF"/etc/ssh/ssh_host_*          # regenerated on the device at first boot

echo "== services"
systemctl --root="$RF" enable r36-menu.service r36-hotkeyd.service r36-update-check.timer r36-growroot.service \
  r36-bootlog.timer r36-usb-gadget.service systemd-networkd.service systemd-resolved.service ssh.service \
  NetworkManager.service systemd-timesyncd.service >/dev/null 2>&1 || true
# nothing waits for the network at start-up (faster boot; the menu copes)
systemctl --root="$RF" disable NetworkManager-wait-online.service systemd-networkd-wait-online.service >/dev/null 2>&1 || true
systemctl --root="$RF" disable apt-daily.timer apt-daily-upgrade.timer e2scrub_all.timer \
  fstrim.timer motd-news.timer dpkg-db-backup.timer >/dev/null 2>&1 || true
systemctl --root="$RF" mask getty@tty1.service >/dev/null 2>&1 || true
for u in r36-menu.service r36-hotkeyd.service r36-update-check.timer r36-growroot.service r36-bootlog.timer \
         r36-usb-gadget.service ssh.service NetworkManager.service systemd-timesyncd.service; do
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
