# R36 Ultra Ubuntu

A custom Ubuntu 26.04 LTS (ARM64) system for the **R36 Ultra** handheld
(Rockchip RK3326, Mali-G31, 1 GB RAM, 4" 720×720 screen), designed to be used
entirely with the built-in buttons and sticks.

> **Status: Stage 3 (desktop) built, not yet tried on the device.**
> Confirmed on the real device (test image): screen, all 19 buttons, right stick, speaker,
> headphone detection, Wi-Fi scan, battery, brightness. Still open: the left stick (it moves
> menus, but the self-test measured almost nothing; being checked with Settings > Controller
> test) and the vibration motor. See `docs/stage2-bringup.md` and `docs/controls.md`.

## On the handheld

After start-up, the screen shows **SETTINGS**. Use the D-pad or the left stick to move,
**A** to choose, **B** to go back and **POWER** for the power menu. It contains:
Wi-Fi (with an on-screen keyboard), Bluetooth (needs a USB adapter: the R36 Ultra has no
built-in Bluetooth), Sound, Display, **Updates**, the hardware self-test, system
information and Restart / Power off. Two shortcuts work everywhere: **VOL+/VOL-** change
the volume, and **FN + VOL+/VOL-** change the brightness.
Updates are signed and come from this repository's releases. See `docs/updates.md`.

### Desktop image (Stage 3)

The desktop image starts straight into the **LXQt desktop**. The left stick moves the
mouse pointer, **A** clicks, **X** right-clicks, **B** goes back, **SELECT** opens the
main menu, **Y** shows the on-screen keyboard and **FN + X** opens R36 Settings. Games in
RetroArch get the real gamepad automatically. Full list: `docs/controls.md`.

## Build steps (run inside WSL Ubuntu 26.04 as root)

| Script | What it does |
|---|---|
| `build/00-setup-host.sh` | installs the build tools in WSL |
| `build/10-fetch-sources.sh`, `11-fetch-extra.sh` | downloads and pins all sources (checksums in `docs/PINNED-sources.txt`) |
| `build/30-build-kernel.sh` | Linux 7.1.2 + ROCKNIX RK3326 patches + `kernel/dts/rk3326-r36ultra.dts`, joypad and RK915 drivers |
| `build/35-usb-wifi-report.sh` | writes `docs/usb-wifi.md` (which USB Wi-Fi chipsets are supported) |
| `build/40-build-rootfs.sh` | Ubuntu 26.04 arm64 root filesystem (bring-up; `DESKTOP=1` adds the LXQt desktop) |
| `build/50-assemble-image.sh` | builds and verifies `out/r36ultra-bringup-<date>.img` or, with `DESKTOP=1`, `out/r36ultra-desktop-<date>.img` (a file; no disks touched) |
| `build/60-qemu-smoke-test.sh` | boots a copy of the image in an emulator on the PC; also tests installing a signed update (`DESKTOP=1`: checks the desktop and saves screenshots to `out/`) |
| `build/70-make-update.sh` | makes a signed update for Settings → Updates (see `docs/updates.md`) |
| `tools/Write-R36Card.ps1` | the **only** tool that writes a card (you run it, as Administrator) |

## How the project is staged

| Stage | What happens | Gate |
|---|---|---|
| 1 | Research, build tools, read-only inspection of the stock device | You approve `docs/preflash-verification.md` |
| 2 | Console-only "bring-up" image with a hardware self-test | All hardware tests pass on your device |
| 3 | Full LXQt desktop image with controller navigation | Desktop checklist passes on your device |

## Safety rules (always apply)

* The **only** disk ever written is the microSD card you confirm, using
  `tools/Write-R36Card.ps1`, after a removal test and a typed confirmation.
* The handheld's **internal eMMC** (stock EmuELEC) is never written.
* PC drives are never partitioned or formatted; the build only creates
  ordinary files.

## Beginner glossary

* **Bootloader (U-Boot):** the small program that runs first when the device
  powers on. It loads the Linux kernel from the microSD card.
* **Kernel:** the core of Linux that talks to the hardware.
* **Device tree (DTB):** a file that tells the kernel what hardware exists and
  which chip pins it is wired to (screen, buttons, sticks, audio...).
* **Root filesystem (rootfs):** everything else — Ubuntu's programs, desktop,
  settings.
* **Panfrost:** the open-source graphics driver for the Mali-G31 GPU.
* **evdev / uinput:** how Linux reports button presses, and how a program can
  create a virtual mouse/keyboard (used to drive the desktop with the pad).

See `docs/hardware-research.md` for the research behind every decision.
