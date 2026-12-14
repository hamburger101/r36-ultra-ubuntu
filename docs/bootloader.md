# Bootloader audit (Stage 1, published files only — eMMC not read)

Files: ArkOS4Clone `uboot/idbloader.img`, `uboot.img`, `trust.img` (SHA-256 in
`PINNED-sources.txt`). Analysis scripts: `build/20-analyze-published.sh`,
`21-uboot-env-check.sh`, `23-uboot-board-audit.sh`, `25-resolve-and-uboot-dtb.sh`.

## What the three files are

| File | Content | Card offset (`uboot/flash_uboot.sh`) |
|---|---|---|
| `idbloader.img` (176,452 B) | Rockchip miniloader: DDR init v2.12, probes SD ("SdmmcInit"), loads U-Boot | sector 64 (32 KiB) |
| `uboot.img` (2 MiB) | **U-Boot 2017.09-g4820a71-dirty**, built 29 Nov 2026, board `odroidgoa` (Hardkernel ODROID-GO Advance fork, RG351-series variant) | sector 16384 (8 MiB) |
| `trust.img` (4 MiB) | ARM Trusted Firmware BL31 v1.37 + OP-TEE v2.21 | sector 24576 (12 MiB) |

The exact source commit `4820a71` (marked "-dirty" = locally modified) is not
published in `hardkernel/u-boot` or `christianhaitian/RG351MP-u-boot`; the
audit below uses Hardkernel's `odroidgoA-v2017.09` source plus the binary's own
strings and embedded device tree.

## How it boots

* Default `bootcmd`: `mmc dev 1; cfgload; run setbootargs; load mmc 1:1 … Image; … booti`.
* `cfgload` (`cmd/cfgload.c`) reads `boot.ini` (or `boot.scr`) from the first
  FAT partition of **mmc 1** and runs it. `cfgload` itself writes nothing.
* U-Boot's embedded device tree: `mmc0 = dwmmc@ff390000` (**internal eMMC**),
  `mmc1 = dwmmc@ff370000` (**microSD**). So `mmc 1:1` = the SD card's BOOT partition.

## Where it could write, and what triggers it

| Code path | Writes to | Trigger | Our OS / image |
|---|---|---|---|
| `saveenv` (env in MMC, `CONFIG_SYS_MMC_ENV_DEV 1`, offset 1 MiB, 32 KiB) | **SD** at 1 MiB | only if a command calls `saveenv` | our `boot.ini` never calls it; image keeps 1 MiB–1.03 MiB free |
| `fatwrite mmc 1:1 … uboot-fsp.txt` | **SD** BOOT partition | fork-specific (source not published) | harmless to SD; noted |
| SPI recovery: `rksfc write`, then `mmc dev 1; mmc erase 0x1 0x7FFF` | SPI flash, then **SD** sectors 1–32767 | `spi_recovery.img` present on SD (`board_check_recovery`) | we never ship `spi_recovery.img` |
| `ums mmc 0` | exposes **eMMC** over USB to a PC | reboot-mode register = UMS (`BOOT_MODE_UMS`) | our OS never issues `reboot ums`/`loader`/`bootloader`; `r36-selftest` and power menu use plain `reboot`/`poweroff` |
| `rockusb 0 mmc 1` | **SD**, written by a PC tool | download key held + USB cable to PC + PC flashing tool | only if you run a Rockchip tool on the PC |

**Conclusion:** with our `boot.ini` (only `setenv`, `load`, `booti`), no code
path in this U-Boot writes to the internal eMMC during a normal boot. The eMMC
is only exposed in UMS mode, which nothing in our system requests. This is
based on published source + binary inspection; the binary's exact source is
not public, so it is strong evidence, not proof.

## Boot order (SD vs eMMC) — still open

Published files cannot show what the **stock eMMC loader** does at power-on.
Two possibilities, both consistent with community OSes working from SD:

1. The RK3326 boot ROM tries SD before the eMMC, or
2. The stock eMMC miniloader looks for a loader/U-Boot on SD first ("SdmmcInit").

In both cases the SD's own `uboot.img` + `boot.ini` end up in control, which is
all our image needs. The read-only stock inspection (`/proc/cmdline`, kernel
log) and the Stage 2 first boot will confirm this. **Reading the eMMC boot
area is not needed** at this point.
