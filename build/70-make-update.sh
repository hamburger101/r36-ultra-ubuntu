#!/usr/bin/env bash
# Make a signed update for "Settings > Updates" on the handheld.
#   bash 70-make-update.sh                 # version from ../VERSION
#   KERNEL=1 bash 70-make-update.sh        # also ship the R36 kernel + drivers
#   OUTDIR=... VERSION=... NOTES=...       # overrides (used by the emulator test)
# Output (in out/updates/<version>/): r36-update.json, r36-update.json.sig and
# r36-update-<version>.tar.xz. Publishing them as a GitHub release is a
# separate, explicit step (see docs/updates.md).
set -euo pipefail
PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
KEY="$WORK/keys/update-signing.key"
PUB="$PROJ/rootfs/bringup-overlay/etc/r36/update-signing.pem"
VERSION="${VERSION:-$(tr -d ' \r\n' < "$PROJ/VERSION")}"
NOTES="${NOTES:-$(cat "$PROJ/release-notes/$VERSION.txt" 2>/dev/null || echo "R36 Ultra Ubuntu $VERSION")}"
OUTDIR="${OUTDIR:-$PROJ/out/updates/$VERSION}"
KERNEL="${KERNEL:-0}"
[[ -f $KEY ]] || { echo "ERROR: signing key $KEY missing"; exit 1; }
[[ $VERSION =~ ^[0-9]{1,4}(\.[0-9]{1,4}){1,5}$ ]] || { echo "ERROR: bad version '$VERSION'"; exit 1; }

ST="$WORK/update-stage/$VERSION"
rm -rf "$ST" && mkdir -p "$ST/files/opt/r36" "$OUTDIR"
echo "== update $VERSION (kernel: $KERNEL)"
rsync -rlt --chmod=D755,F644 "$PROJ/rootfs/bringup-overlay/" "$ST/files/"
chmod 755 "$ST"/files/usr/local/sbin/* "$ST"/files/usr/local/bin/* "$ST/files/etc/kernel/postinst.d/zz-r36-bootfiles"
rsync -r --exclude __pycache__ --chmod=D755,F644 "$PROJ/tools/r36-selftest/r36selftest" \
  "$PROJ/tools/r36-menu/r36menu" "$PROJ/tools/r36-padd/r36padd" "$ST/files/opt/r36/"
grep -vE '^\s*(#|$)' "$PROJ/rootfs/packages-bringup.list" > "$ST/packages.txt"
# desktop systems (Stage 3 image) also get the desktop files and packages;
# apply.sh decides on the handheld which kind of system it is updating
mkdir -p "$ST/desktop/files"
rsync -rlt --exclude __pycache__ --chmod=D755,F644 "$PROJ/rootfs/desktop-overlay/" "$ST/desktop/files/"
chmod 755 "$ST/desktop/files/usr/local/bin/"*
chmod 755 "$ST/desktop/files/usr/local/sbin/"*
chmod 440 "$ST/desktop/files/etc/sudoers.d/r36"
# RetroArch's gamepad layout lives in the user's home, which updates otherwise leave alone
mkdir -p "$ST/desktop/retroarch-autoconfig"
cp "$PROJ/rootfs/desktop-home/.config/retroarch/autoconfig/udev/"*.cfg "$ST/desktop/retroarch-autoconfig/"
grep -vE '^\s*(#|$)' "$PROJ/rootfs/packages-desktop.list" > "$ST/desktop/packages.txt"
echo r36-menu.service > "$ST/console-services.txt"
cat > "$ST/services.txt" <<'EOF'
r36-hotkeyd.service
r36-update-check.timer
r36-growroot.service
r36-bootlog.timer
NetworkManager.service
systemd-timesyncd.service
EOF
[[ -f $PROJ/release-notes/$VERSION.remove ]] && cp "$PROJ/release-notes/$VERSION.remove" "$ST/remove.txt"
install -m 755 "$PROJ/build/update-apply.sh" "$ST/apply.sh"
if [[ $KERNEL == 1 ]]; then
  mkdir -p "$ST/debs" "$ST/modules"
  cp "$WORK"/kernel/out/linux-image-*.deb "$ST/debs/"
  cp -a "$WORK/kernel/out/extra-modules/lib/." "$ST/modules/"
fi
[[ -n ${EXTRA_FILE:-} ]] && { mkdir -p "$ST/files/etc/r36"; echo "$EXTRA_FILE" > "$ST/files/etc/r36/test-marker"; }

PAY="r36-update-$VERSION.tar.xz"
tar --owner=0 --group=0 --numeric-owner --sort=name -C "$ST" -cJf "$OUTDIR/$PAY" .
python3 - "$OUTDIR" "$PAY" "$VERSION" "$NOTES" <<'EOF'
import hashlib, json, os, sys, time
out, pay, ver, notes = sys.argv[1:5]
p = os.path.join(out, pay)
h = hashlib.sha256(open(p, "rb").read()).hexdigest()
m = {"device": "r36ultra", "version": ver, "notes": notes,
     "created": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
     "payload": {"name": pay, "size": os.path.getsize(p), "sha256": h}}
json.dump(m, open(os.path.join(out, "r36-update.json"), "w"), indent=1)
print(json.dumps(m, indent=1))
EOF
openssl pkeyutl -sign -inkey "$KEY" -rawin -in "$OUTDIR/r36-update.json" -out "$OUTDIR/r36-update.json.sig"
openssl pkeyutl -verify -pubin -inkey "$PUB" -rawin -in "$OUTDIR/r36-update.json" -sigfile "$OUTDIR/r36-update.json.sig"
rm -rf "$ST"
ls -l "$OUTDIR"
echo DONE
