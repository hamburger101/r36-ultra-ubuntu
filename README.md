# R36 Ultra Ubuntu

A custom Ubuntu 26.04 LTS (ARM64) system for the **R36 Ultra** handheld
(Rockchip RK3326, Mali-G31, 1 GB RAM, 4" 720×720 screen), designed to be used
entirely with the built-in buttons and sticks.

> **Status:** the desktop runs on the device. Screen, buttons, right stick, speaker, Wi-Fi, USB drives,
> charging, lights and signed updates work there. The left stick and the vibration motor of the test unit are
> faulty hardware. Open points: [docs/known-issues.md](docs/known-issues.md).

## On the handheld

It starts straight into the **LXQt desktop**. The **right stick** moves the mouse pointer, **A** clicks,
**X** right-clicks, **B** goes back, **SELECT** opens the main menu, **Y** shows the on-screen keyboard and
**FN + X** opens R36 Settings (Wi-Fi, sound, display, controls, date and time, updates). **VOL+/VOL-** change
the volume, **FN + VOL+/VOL-** the brightness, and **POWER** opens the power menu.

| I want to... | Read |
|---|---|
| see all controls | [controls.md](docs/controls.md) |
| update | [updates.md](docs/updates.md) |
| fix a handheld that doesn't start | [recovery.md](docs/recovery.md) |
| know what works and what doesn't | [known-issues.md](docs/known-issues.md), [testing.md](docs/testing.md) |
| know about the battery, memory, speed | [battery.md](docs/battery.md), [memory-report.md](docs/memory-report.md), [performance.md](docs/performance.md) |
| understand the built-in Wi-Fi and its crashes | [wifi.md](docs/wifi.md) |
| use USB Wi-Fi or Bluetooth | [usb-wifi.md](docs/usb-wifi.md), [bluetooth.md](docs/bluetooth.md) |
| play or browse | [gaming.md](docs/gaming.md), [browser.md](docs/browser.md) |
| know how safe it is | [security.md](docs/security.md) |
| see the plan | [audit-2026-12-24.md](docs/audit-2026-12-24.md) |

## Build steps (run inside WSL Ubuntu 26.04 as root)

| Script | What it does |
|---|---|
| `build/00-setup-host.sh` | installs the build tools in WSL |
| `build/10-fetch-sources.sh`, `11-fetch-extra.sh` | downloads and pins all sources (checksums in `docs/PINNED-sources.txt`) |
| `build/30-build-kernel.sh` | Linux 7.1.13 + ROCKNIX RK3326 patches + `kernel/dts/rk3326-r36ultra.dts`, joypad and RK915 drivers |
| `build/35-usb-wifi-report.sh` | writes `docs/usb-wifi.md` (which USB Wi-Fi chipsets are supported) |
| `build/40-build-rootfs.sh` | Ubuntu 26.04 arm64 root filesystem (bring-up; `DESKTOP=1` adds the LXQt desktop) |
| `build/50-assemble-image.sh` | builds and verifies `out/r36ultra-bringup-<date>.img` or, with `DESKTOP=1`, `out/r36ultra-desktop-<date>.img` (a file; no disks touched) |
| `build/60-qemu-smoke-test.sh` | starts copies of the image in an emulator and checks the desktop, settings, a signed update and a restart (`DESKTOP=1`) |
| `build/70-make-update.sh` | makes a signed update (see `docs/updates.md`) |
| `build/61-upgrade-test.sh` | old image, then the published release, then the new update, then back to the previous kernel |
| `build/80-check-release.py` | after publishing: checks the release the way the handheld does |
| `tools/Write-R36Card.ps1` | the **only** tool that writes a card (you run it, as Administrator) |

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
