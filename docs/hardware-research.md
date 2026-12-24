# R36 Ultra — hardware research (Stage 1)

Status legend: **[published]** = read in a public source, not yet checked on
your unit · **[verified]** = confirmed on your unit · **[conflict]** = sources
disagree.

## Confirmed on the device (December 2026)

This table replaces the matching rows of the older research below.

| Item | Result |
|---|---|
| Processor, graphics | RK3326 with 4x Cortex-A35, Mali-G31 (`id 0x7093`) [verified] |
| Memory | 1 GB, 973 MB usable [verified]. Type: published as DDR3, but the original kernel names an "lpddr3" board [conflict] |
| Screen | 720x720 MIPI-DSI [verified] |
| Power, charger, sound chip | RK817 [verified] |
| Wi-Fi | RK915 on SDIO, ID `0296:5348` [verified]. No built-in Bluetooth found |
| Internal eMMC | **None found on this unit**: the original system runs from its own microSD [verified]. The rule never to write to an eMMC stays |
| Battery | label: 3.7 V, 3500 mAh, 12.95 Wh, 804068 [verified] |
| Vibration | no working motor on this unit [verified] |
| Board name GR36S-MB V1.4, EmuELEC 4.7 | not checked [published] |

## Summary of the published sources

| Area | Finding | Status | Source |
|---|---|---|---|
| SoC | Rockchip RK3326, 4× Cortex-A35 (~1.3 GHz) | [published] | r36sultra.com, 2bluebox, ROCKNIX EE-clone page |
| GPU | Mali-G31 (Bifrost). Mainline driver: Panfrost (Mesa). | [published] | ROCKNIX RK3326 `options` |
| RAM | 1 GB DDR3 (some clones 512 MB) | [published] | ROCKNIX EE-clone page |
| Display | 4.0" 720×720 IPS, MIPI-DSI; controller IC not published | [published] | r36sultra.com, ROCKNIX eeclone.dts |
| Board | "EmuELEC clone"; one report names PCB "GR36S-MB V1.4-2025-07-30"; ArkOS4Clone mentions an "R36Ultra V2" | [published] | dArkOSRE-R36 README, r36sultra.com |
| Internal storage | eMMC with stock EmuELEC (2 GB per RetroHandhelds; 7.28 GiB dump per another report) | [conflict] | retrohandhelds.gg, r36sultra.com |
| PMIC / audio | RK817 (PMIC + codec + charger + power key), external speaker amp | [published] | ROCKNIX eeclone.dts |
| Wi-Fi | RK915 2.4 GHz SDIO (rebranded Seekwave SV6160) | [published] | ArkOS4Clone release notes via r36sultra.com, codeberg aenertia/sv6160-rk915 |
| Controls | D-pad, A/B/X/Y, L1/L2/R1/R2, L3/R3, Select/Start, FN, 2 analog sticks, volume ±, power | [published] | ROCKNIX eeclone.dts, retrohandhelds.gg |
| Battery | 3500 mAh (review) vs 4000 mAh in ROCKNIX DT (generic clone value) | [conflict] | retrohandhelds.gg, ROCKNIX eeclone.dts |
| Stock DTB | `rk3326-evb-lp3-v12-linux.dtb` (also `rf3536k4ka.dtb` named for the clone family) | [conflict] | r36sultra.com, 2bluebox |
| Community DTB | ArkOS4Clone: `rk3326-r36ultra-linux.dtb` | [published] | github.com/lcdyk0517/arkos4clone |

## Boot chain (published, to verify)

ArkOS4Clone `boot/dArkOS/consoles/r36ultra/boot.ini` (MIT):

```
odroidgoa-uboot-config
setenv bootargs "root=/dev/mmcblk0p2 rootwait rw ... max_cpufreq=1296 boot_cpufreq=1248 max_gpufreq=520 max_ddrfreq=666"
setenv loadaddr "0x02000000"
setenv initrd_loadaddr "0x01100000"
setenv dtb_loadaddr "0x01f00000"
load mmc 1:1 ${loadaddr} Image
load mmc 1:1 ${initrd_loadaddr} uInitrd
load mmc 1:1 ${dtb_loadaddr} rk3326-r36ultra-linux.dtb
booti ${loadaddr} ${initrd_loadaddr} ${dtb_loadaddr}
```

* ArkOS4Clone ships `uboot/idbloader.img`, `uboot.img`, `trust.img` and
  `flash_uboot.sh` (offsets to be read in Stage 1 — see `docs/bootloader.md`).
* ROCKNIX uses mainline U-Boot v2025.10 (`rk3326-handheld_defconfig`) with
  rkbin blobs, written from byte offset 32 KiB (sector 64).
* All community OSes boot from microSD **with the stock eMMC still present**;
  the exact boot-order mechanism is not documented and is verified in Stage 1.

## Mainline support (ROCKNIX, Linux 7.1)

* Device tree `rk3326-gameconsole-eeclone.dts` covers "K36, R36Max/Pro and
  other EE clones" (experimental). Panel: `rocknix,generic-dsi` with the init
  sequence in the DT (`panel_description`), 720×720 timings present.
* Controls: `rocknix-singleadc-joypad` driver (buttons on GPIO, both sticks via
  a 4-way analog mux on SARADC channel 1). Volume: `adc-keys` on SARADC ch 2
  (disabled by default in that DT).
* Candidate pin map: see `docs/gpio-map.md`.

## RK915 Wi-Fi drivers (no in-kernel driver)

| Project | Target kernel | Notes |
|---|---|---|
| sunshineinabox/rk915 (ROCKNIX PR #3252) | 7.1 | packaged for ROCKNIX RK3326 |
| rei512/rk915 | 6.19 + 7.1 quirk patch | derived from vendor BSP |
| stolen/rk915 | 6.12 | README: not usable yet |
| aenertia/sv6160-rk915 (Codeberg) | 6.18+ | clean-room; "SDIO bidirectional data path working" |

Fallback: USB Wi-Fi dongle — only chipsets verified in `docs/usb-wifi.md`.

## Sources

* https://handhelds.wiki/R36_Ultra (403 to automated fetch; cited via others)
* https://r36sultra.com/r36-ultra-arkos-install/
* https://2bluebox.com/blogs/r36s/r36s-vs-r36h
* https://retrohandhelds.gg/r36-ultra-review/
* https://github.com/lcdyk0517/arkos4clone (and its wiki)
* https://github.com/AeolusUX/ArkOS4Clone
* https://github.com/southoz/dArkOSRE-R36
* https://github.com/christianhaitian/dArkOS
* https://rocknix.org/devices/unbranded/EE-clones/
* https://github.com/ROCKNIX/distribution (branch `next`, `projects/ROCKNIX/devices/RK3326/`)
* https://github.com/ROCKNIX/distribution/pull/3252
* https://github.com/rei512/rk915 · https://github.com/stolen/rk915 · https://codeberg.org/aenertia/sv6160-rk915
