# Stage 2 build report (bring-up image)

Built 2026-12-14 in WSL Ubuntu 26.04 on the PC. **Nothing in this report has
been tested on the R36 Ultra yet.** "Verified" below means verified on the PC.

## What was built

| Part | Source | Result |
|---|---|---|
| Kernel | Linux 7.1.2 (kernel.org, sha256 checked) + 41 ROCKNIX patches (mainline, mainline-rockchip, 7.0, RK3326 device) + rk915 SDIO quirk patch | `linux-image-7.1.2-r36ultra` .deb, `Image` (uncompressed, for U-Boot 2017.09) |
| Kernel config | ROCKNIX RK3326 config + `kernel/r36ultra.config` | every requested option checked after `olddefconfig` |
| Device tree | `kernel/dts/rk3326-r36ultra.dts` (ROCKNIX eeclone + R36 Ultra pins, see `docs/gpio-map.md`) | compiled and decompiled; panel, joypad, RK915, vibrator nodes present; **eMMC `disabled`** |
| Panel driver | ROCKNIX `panel-generic-dsi.c` (built in) | |
| Joypad driver | ROCKNIX `rocknix-singleadc-joypad` (out-of-tree, pinned commit) | module claims `rocknix-singleadc-joypad` |
| Wi-Fi driver | `rei512/rk915` (pinned) + `kernel/patches/rk915-0001-…` (Linux 7.1 build fix) | module claims SDIO `0296:5347`, `0296:5348` |
| Root filesystem | official Ubuntu 26.04 arm64 packages (`rootfs/packages-bringup.list`) + `rootfs/bringup-overlay/` | ~330 MB |
| Bootloader | ArkOS4Clone `idbloader.img` / `uboot.img` / `trust.img` (sha256-pinned) | written at sectors 64 / 16384 / 24576 |

## Problems found and fixed during the build

1. **Ubuntu 26.04's Rust `install` command** fails when many copies run in parallel. The build now uses GNU `install` (WSL only).
2. **Joypad driver**: its Makefile chose which driver to build from a `DEVICE` variable. Unset, it skipped `rocknix-singleadc-joypad`, the one the R36 Ultra needs, so the buttons would have had no driver. Now built with `DEVICE=RK3326`, and the build fails if the module is missing.
3. **RK915 driver**: `mac_pton()` moved to `<linux/hex.h>` in Linux 7.1. Fixed with a small patch.
4. **Compressed firmware**: Ubuntu 26.04 ships firmware as `.zst`. The kernel now has `FW_LOADER_COMPRESS_ZSTD` (needed for USB Wi-Fi adapters).
5. `VIRTIO_MMIO` needed `VIRTIO_MENU`, which was only needed for the PC emulator test.

## Image checks (automatic, `build/50-assemble-image.sh`)

- MBR disk signature `0x36ab1e01`; BOOT FAT32 at sector 32768 (16 MiB), bootable; ROOTFS ext4 after it
- idbloader / uboot / trust byte-identical at sectors 64 / 16384 / 24576
- U-Boot environment area (1 MiB, 32 KiB) left empty; idbloader ends before it
- `Image` and DTB on BOOT byte-identical to the kernel build
- `boot.ini` contains no write commands (`saveenv`, `mmc write/erase`, `ums`, `fastboot`, `gpt`, `fatwrite`, `rockusb`, …)
- ROOTFS passes `e2fsck -fn`; `/etc/fstab` uses PARTUUIDs

## Emulator smoke test (`build/60-qemu-smoke-test.sh`)

The image was booted in an emulated ARM64 computer (QEMU `virt`, Cortex-A53, 1 GB), on a
copy enlarged to 4 GB. **All 16 checks passed** (2026-12-15):

| Check | Result |
|---|---|
| kernel `7.1.2-r36ultra`, Ubuntu 26.04.1 LTS | ok |
| no failed systemd services | ok |
| root partition grew to fill the (4 GB) disk on first boot | ok: 3.7 GB |
| BOOT partition mounted at `/boot/firmware` | ok |
| zram compressed swap active | ok: 491 MB |
| self-test service started and saved its first report to `r36-logs` | ok |
| boot log saved to `r36-logs` | ok |
| python3-evdev, joypad + RK915 + vibrator + Panfrost drivers, RK915 firmware installed | ok |
| power key ignored by logind (for the self-test) | ok |
| SSH: key-only login, host keys created on first boot | ok |
| Ubuntu generic kernels blocked from install; R36 kernel held | ok (also checked at build time) |

Memory in the emulator: 152 MB used of 983 MB. That number is **not** what the
handheld will use; real numbers come from the device's self-test report.

Two bugs found by this test and fixed: SSH failed to start (Ubuntu's config check ran
before host keys existed), and the apt kernel pin could not be checked after package
lists were removed (now checked during the build).

Final image: `out/r36ultra-bringup-20261215.img` (1,027,604,480 bytes),
SHA-256 `42dc6f6c0ec8d4fcb963ecd0f51d1b61667132802d6878fa1b5785a4ce725b61`.

## Still unverified (needs the handheld)

Everything hardware-specific: whether the R36 Ultra boots this card (SD vs eMMC
boot order), the panel (flags 0xe03 vs 0xa03, reset pin), all 19 buttons, stick
directions and drift, headphone-detect polarity, speaker, vibration, backlight,
RK915 chip ID and driver, USB OTG host, battery readings, and memory use on 1 GB.
