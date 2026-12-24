# R36 Ultra — GPIO / hardware map (Stage 1, from published files)

Sources compared (all pinned in `PINNED-sources.txt`):

* **A44** — ArkOS4Clone `boot/dArkOS/consoles/r36ultra/rk3326-r36ultra-linux.dtb` (BSP 4.4 kernel), model `"UDT R36Ultra"`
* **A510** — ArkOS4Clone `boot/dArkOS/consoles/r36ultra/5.10/rk3326-r36ultra-linux.dtb` (BSP 5.10 kernel)
* **RX** — ROCKNIX `rk3326-gameconsole-eeclone.dts` (mainline 7.1, generic "EE clone")
* **Stock** — your unit's own DTB (to be filled in by `tools/inspect-stock.sh`)

Status: ✅ all published sources agree · ⚠️ sources differ (R36 Ultra value chosen) · ❔ not yet on your unit

## Buttons (`flags=1` = active low in all sources)

| Button | Pin | A44 | A510 | RX | Stock | Mainline evdev code (our DT) |
|---|---|---|---|---|---|---|
| D-pad Up | GPIO3_C6 | ✅ | ✅ | ✅ | ❔ | BTN_DPAD_UP |
| D-pad Down | GPIO3_C7 | ✅ | ✅ | ✅ | ❔ | BTN_DPAD_DOWN |
| D-pad Left | GPIO3_C4 | ✅ | ✅ | ✅ | ❔ | BTN_DPAD_LEFT |
| D-pad Right | GPIO3_C5 | ✅ | ✅ | ✅ | ❔ | BTN_DPAD_RIGHT |
| A | GPIO3_C0 | ✅ | ✅ | ✅ | ❔ | BTN_EAST |
| B | GPIO3_C1 | ✅ | ✅ | ✅ | ❔ | BTN_SOUTH |
| X | GPIO3_C2 | ✅ | ✅ | ✅ | ❔ | BTN_NORTH |
| Y | GPIO3_C3 | ✅ | ✅ | ✅ | ❔ | BTN_WEST |
| L1 | GPIO3_B5 | ✅ | ✅ | ✅ | ❔ | BTN_TL |
| R1 | GPIO3_B3 | ✅ | ✅ | ✅ | ❔ | BTN_TR |
| L2 | GPIO3_B6 | ✅ | ✅ | ✅ | ❔ | BTN_TL2 |
| R2 | GPIO3_B4 | ✅ | ✅ | ✅ | ❔ | BTN_TR2 |
| L3 | GPIO2_B5 | ✅ | ✅ | ✅ | ❔ | BTN_THUMBL |
| R3 | GPIO2_B6 | ✅ | ✅ | ✅ | ❔ | BTN_THUMBR |
| Select | GPIO3_D0 | ✅ | ✅ | ✅ | ❔ | BTN_SELECT |
| Start | GPIO3_D1 | ✅ | ✅ | ✅ | ❔ | BTN_START |
| FN | GPIO3_B2 | ✅ | ✅ | ✅ | ❔ | BTN_MODE |

Note: ArkOS4Clone reports Select/Start/FN as `BTN_TRIGGER_HAPPY1/2/5` (0x2c0/0x2c1/0x2c4); ROCKNIX and our DT use the standard `BTN_SELECT/BTN_START/BTN_MODE`, which SDL and desktop tools understand.

Volume up/down: `adc-keys` on SARADC channel 2 in both ArkOS4Clone DTBs and RX (RX has it disabled by default; we enable it). Power key: RK817 PMIC.

## Analog sticks (4-way analog multiplexer on SARADC channel 1)

| Signal | A44 / A510 (R36 Ultra) | RX (generic) | Chosen |
|---|---|---|---|
| mux A | GPIO2_C0, active low | GPIO2_C0 | GPIO2_C0 ✅ |
| mux B | GPIO2_B7, active low | GPIO2_B7 | GPIO2_B7 ✅ |
| mux enable | **GPIO2_B3**, active low | **GPIO2_B4** | **GPIO2_B3** ⚠️ (R36 Ultra-specific value) |
| channel mapping | `<2 3 1 0>` | `<2 3 1 0>` | `<2 3 1 0>` ✅ |
| axis tuning | 200 % all axes | 200 % all axes | 200 % ✅ |
| axis inversion | `invert-absx; invert-absy` | none | test on device ❔ |

## Display (MIPI-DSI, 4 lanes, 720×720)

| Item | A44 / A510 | RX | Chosen |
|---|---|---|---|
| Init sequence | 24 commands | 24 commands | **byte-identical** ✅ (verified by script `27-panel-and-misc.sh`) |
| Default timing | 50 MHz, H 720/140/80/140, V 720/20/4/20 | identical | ✅ |
| Physical size | 153 × 85 mm (as in DTB) | 153 × 85 | ✅ |
| DSI flags | `0xa03` | `0xe03` (adds non-continuous clock) | start with RX, fall back to `0xa03` ❔ |
| Reset GPIO | **GPIO3_D3**, active low | **GPIO3_B7** | **GPIO3_D3** ⚠️ |
| Enable GPIO | **GPIO3_A3**, active high | none | **GPIO3_A3** ⚠️ |
| Backlight | PWM1, 25 µs period, default 200/255 | PWM1, 25 µs | ✅ |

## Audio (RK817 codec on I2S1)

| Item | A44 / A510 | RX | Chosen |
|---|---|---|---|
| Speaker path | RK817 SPK output directly (no amp node) | `rk817-sound-simple` variant routes "SPKO" (disabled by default) | RX "simple" variant ✅ |
| External amp | none | `spk_amp` on GPIO3_A7 (amplified variant) | not used ⚠️ |
| Headphone detect | GPIO2_C6, **active low** | GPIO2_C6, **active high** | GPIO2_C6, polarity tested on device ❔ |

## Wi-Fi (RK915 on SDIO, `dwmmc@ff380000`)

| Item | A510 | A44 | RX | Chosen |
|---|---|---|---|---|
| Power/reset | `sdio-pwrseq` reset GPIO0_A2 active low, 200 ms delay | `poweren_gpio` GPIO0_A2 | GPIO0_A2 used as SDIO card-detect | `mmc-pwrseq-simple` reset GPIO0_A2 ⚠️ |
| Host wake IRQ | GPIO0_A1 | — | — | GPIO0_A1 |

## Other

| Item | Pin / value | Source |
|---|---|---|
| SD card detect | GPIO0_A3, active low | A44, A510, RX ✅ |
| USB host VBUS | GPIO3_A4 (`vbus_host` regulator, always on) | A44, A510 |
| Charger detect | GPIO3_A5 (RK817 charger `dc_det`) | A44, A510 |
| Vibration motor | GPIO3_A6 (`rumble-gpio`) | A44, A510 (absent in RX) |
| Red LED / blue LED | GPIO0_C1 / GPIO0_A0 | A510 (`arkos4clone-led`); RX same pins |
| Stick lights (`keros,lite` chip) | control GPIO0_B3, power enable GPIO0_B6 | stock card DTB (`udt_led` ctrl-gpios, `fb_keros@1C` led-gpio); pulse protocol from github.com/ImanolBarba/keros-leds |
| Battery | RK817 fuel gauge; design capacity 2832 mAh, qmax 3115 mAh (A510) vs 4000 mAh (RX) vs 3500 mAh (review) | ⚠️ use A510 values |

## MMC numbering — important for safety

| Controller | Hardware | Linux alias (A510) | U-Boot (ArkOS4Clone uboot.img) |
|---|---|---|---|
| `ff370000` | microSD slot | mmc0 | **mmc 1** |
| `ff380000` | RK915 Wi-Fi (SDIO) | mmc1 | not enabled |
| `ff390000` | **internal eMMC (stock EmuELEC)** | mmc2 | **mmc 0** |

Our Linux DT disables `ff390000` (Linux-level protection only — see README / plan §1c).


## Measured on the user's R36 Ultra (2026-12-25, self-test with wiring probe)

All 17 gamepad buttons and both volume keys report the expected codes
(raw press/release log in `docs/device-results/selftest-20261225-212948.txt`).

Stick mux, read on SARADC channel 1 while driving GPIO2 lines directly
(B3/B4 made no difference; the mux select lines are **B7** and **C0**):

| B7 | C0 | Reading | Meaning |
|---|---|---|---|
| 0 | 1 | ~500 centre, 100 with the right stick up | **right stick Y** |
| 1 | 1 | ~510 centre, 947 with the right stick right | **right stick X** |
| 0 | 0 | 300-400, random; ignores the left stick | left stick input, **not responding** |
| 1 | 0 | 0 always | left stick input, **not responding** |

Holding the left stick up or right changed **no** SARADC channel (0-5) at any mux
setting.

Same on the original system (2026-12-22, `tools/stock-diagnostics/stick-probe.c`,
result in `out/stock-card/r36-sticks.txt`):

- Its driver reads SARADC channel 1 through the same four B7/C0 settings, B3 low.
- GPIO2_A0-A2 change independently of the stick switching, so they aren't mux lines.
- At rest it reports the right stick centred (9 on a 0-18 scale) but the left stick
  at 18 on both axes. In the left-stick phase left X/Y stayed at 18 for all 1991
  reads; in the right-stick phase they wandered between 9 and 18.
- Not conclusive on its own: the right stick also moved during the left-stick phase.
- The user confirmed that the left stick doesn't move the original system's menu.

Both systems fail to see a centred left stick at rest, which points to the stick, its
cable or its board connection, not to the pin setup.

Vibration: the tested unit has no working motor. On its original system the driver
accepted rumble and drove GPIO3_A6 high three times (measured with
`tools/stock-rumble-test`), and nothing was felt.
