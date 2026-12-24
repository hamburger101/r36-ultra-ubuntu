# Updates on the R36 Ultra

There are two kinds of update, both started from **Settings → Updates** on the handheld,
using only the built-in buttons:

| Menu item | What it updates | Where it comes from |
|---|---|---|
| **Check for R36 Ultra updates** | this project's files: settings menu, drivers, services, tuning, and (when needed) the R36 kernel | signed releases at `github.com/hamburger101/r36-ultra-ubuntu` |
| **Ubuntu security updates** | ordinary Ubuntu packages (`apt upgrade`) | Ubuntu's official servers (`ports.ubuntu.com`) |

The handheld also checks GitHub quietly 3 minutes after start-up and then once a day.
If something new exists, the main menu shows **Updates ** NEW VERSION ****. Nothing is
downloaded until you choose to install it.

## Using it (on the handheld)
1. Connect to Wi-Fi: **Settings → Wi-Fi → Find networks and connect**.
2. **Settings → Updates → Check for R36 Ultra updates**.
3. If a new version is shown, press **A** to download and install it. Keep the handheld
   charged: it refuses to start below 30 % battery unless the charger is plugged in.
4. When it says *Update installed*, press **A** to restart.

## Why it is safe to install
* **Signed.** Every release contains `r36-update.json` (version, notes, file name, size,
  SHA-256 checksum) and `r36-update.json.sig`, an Ed25519 signature. The handheld checks
  the signature with the public key built into the image (`/etc/r36/update-signing.pem`).
  Only the private key, which stays on the build PC, can produce a valid signature. A
  release that someone else uploaded or altered is rejected ("SIGNATURE CHECK FAILED").
* **Checksummed.** The downloaded package must match the signed SHA-256 exactly.
* **Newer only.** The version must be newer than the installed one, and the update must be
  marked for `r36ultra`.
* **Contained.** The package is unpacked with Python's `data` filter: no absolute paths, no
  `..`, no device files. It only writes to this SD card's own Linux system. The eMMC stays
  hidden from Linux (see the safety notes in `docs/preflash-verification.md`).
* **Tested on the PC first.** The emulator test (`build/60-qemu-smoke-test.sh`) installs a
  signed test update and checks that a tampered one is rejected.

## Kernel updates and recovery
Most updates only change programs and settings. When an update includes a new kernel,
the old one is kept on the card's BOOT partition as `Image.prev` and
`rk3326-r36ultra.dtb.prev`. Since 2026.12.15.20 every kernel has its own name and its own
drivers, so the old one still works completely. Older kernels are removed.

**If the handheld no longer starts after an update, follow [recovery.md](recovery.md).**

## For the maintainer: publishing a new version
Run all of this in WSL (`wsl -d Ubuntu-26.04 -u root`):
1. Make the change, raise the number in `VERSION`, and write short notes in
   `release-notes/<version>.txt`. They are shown on the handheld.
2. If the kernel changed: also raise the number in `CONFIG_LOCALVERSION` (`kernel/r36ultra.config`),
   then run `REUSE=1 bash build/30-build-kernel.sh`.
3. `DESKTOP=1 bash build/rebuild-image-only.sh` builds a new image and tests it in the emulator.
4. `KERNEL=1 bash build/70-make-update.sh` writes `out/updates/<version>/`.
5. `bash build/61-upgrade-test.sh` tests exactly these files: published release, update, restart,
   and back to the previous kernel.
6. Publish only after the owner approved the changelog:
   `gh release create v<version> out/updates/<version>/* --title "R36 Ultra Ubuntu <version>" --notes-file release-notes/<version>.txt`
7. `python3 build/80-check-release.py` checks the published release the way the handheld does.

The private signing key is in WSL at `/root/r36-build/keys/update-signing.key`, with a copy
in `Documents\R36-Ubuntu-PRIVATE-signing-key\`, which is outside the project folder.
**Never upload it.** If it is lost, no new updates can be signed. Every handheld would
then need a fresh image that trusts a new key.
