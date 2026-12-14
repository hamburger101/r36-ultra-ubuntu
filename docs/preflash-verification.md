# Pre-flash verification report (Stage 1)

**Status: complete as far as possible without the device.** The read-only
inspection of your unit could not be run (2026-12-14): the stock firmware
shows **no SSH option**, and its Wi-Fi did not connect to your network. So
every ⏳ item below remains **based on published files only (🟡), not verified
on your unit**. They will be checked on the device by the Stage 2 bring-up
image's on-screen self-test, before any desktop work.

Nothing has been flashed. The Stage 2 flash will only be *proposed* after you
approve this report, and needs its own confirmation.

Note: stock Wi-Fi not connecting may be a 2.4 GHz / router-band issue rather
than a hardware fault; it is recorded, not concluded.

Legend: ✅ verified · 🟡 consistent in all published sources, not yet on your unit · ⚠️ sources differ · ❌ blocker · ⏳ pending

| Area | Published-file result | On your unit | Status |
|---|---|---|---|
| **Bootloader** | ArkOS4Clone U-Boot 2017.09 (odroidgoa fork) + miniloader + BL31 v1.37; offsets 64 / 16384 / 24576; boots `boot.ini` from SD `mmc 1:1`; no eMMC write on normal boot path (`docs/bootloader.md`) | boot order and `/proc/cmdline` ⏳ | 🟡 |
| **Board revision** | Both ArkOS4Clone DTBs identify as "UDT R36Ultra"; V1/V2 not distinguishable from files; joystick RGB LED node present (V2 feature) | DT `model`, stock DTB ⏳ | ⏳ |
| **Display** | 720×720 4-lane DSI; init sequence **byte-identical** between ArkOS4Clone R36 Ultra DTB and ROCKNIX eeclone (24 commands); reset GPIO3_D3 and enable GPIO3_A3 differ from ROCKNIX generic → R36 Ultra values used | stock panel init sequence ⏳ | 🟡 |
| **Controller** | All 17 button pins agree across 3 sources; stick mux-enable GPIO2_B3 (R36 Ultra) vs B4 (generic) → B3 used; axis inversion to be tested | stock DTB + live button/stick capture ⏳ | 🟡 |
| **Audio** | RK817 codec, speaker direct from codec (no external amp); headphone detect GPIO2_C6, polarity differs between sources | ALSA cards/controls ⏳ | ⚠️ polarity |
| **RK915 Wi-Fi** | No mainline driver. Candidates: `rei512/rk915` (2026-10-01, IDs 0296:5347/5348, Linux 6.19 + 7.1 quirk patch, station mode tested), `aenertia/sv6160-rk915` (2026-11-08, IDs 3030:3030 & 0296:5348, Linux 6.18+, "usable", WPA2+DHCP), `sunshineinabox/rk915` (2025-07-08) | SDIO vendor:device ID ⏳ | ⏳ — USB dongle fallback (§5 of plan) |
| **Kernel** | Linux 7.1.2 (exact version ROCKNIX's RK3326 patches target), checksum verified | — | ✅ downloaded |

Full pin tables: `docs/gpio-map.md`. Sources and commits: `docs/PINNED-sources.txt`.

## What the inspection will settle

1. Your unit's DT `model` and the stock DTB → board revision; byte-compare
   panel init + every button/stick pin against `gpio-map.md`.
2. Live capture of every button and both sticks under the stock driver →
   confirms wiring and stick axis directions.
3. ALSA card and controls → audio path; headphone-detect polarity.
4. SDIO vendor:device ID of the Wi-Fi chip → which RK915 driver supports it.
5. `/proc/cmdline` + kernel log → which storage the stock system booted from.

## If the stock system has no SSH

Items 1–5 then stay "🟡 published only". I will tell you exactly which, and
you decide whether to proceed to the Stage 2 bring-up image (which contains
its own on-screen self-test of all of these).
