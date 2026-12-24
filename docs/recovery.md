# Recovery: when the handheld doesn't start

Nothing here touches the original card or any other disk. If Windows offers to **format** or
**repair** the Ubuntu card, click **Cancel**.

## 1. First, wait and restart
Give it two minutes. If the screen stays dark, hold **POWER** for 10 seconds, then switch it on again.

## 2. It stopped starting right after an update
Every update that brings a new kernel keeps the previous one, together with its own drivers
(since 2026.12.15.20).

1. Switch the handheld off and put the Ubuntu card in the PC. A small drive called **BOOT** opens.
2. Rename two files, then rename two more:

   | Rename | to |
   |---|---|
   | `Image` | `Image.bad` |
   | `rk3326-r36ultra.dtb` | `rk3326-r36ultra.dtb.bad` |
   | `Image.prev` | `Image` |
   | `rk3326-r36ultra.dtb.prev` | `rk3326-r36ultra.dtb` |

3. Eject the card, put it back in the handheld and switch it on.

Windows may hide file endings. In File Explorer, switch on **View > Show > File name extensions** first.

If that doesn't help and `boot.ini.prev` exists, rename `boot.ini` to `boot.ini.bad` and `boot.ini.prev` to `boot.ini`.

*Tested in the emulator (`build/61-upgrade-test.sh`). Not needed on the device so far.*

## 3. The desktop is broken, but the handheld starts
- **POWER** opens the menu to restart or power off.
- The logs are in the `r36-logs` folder on BOOT. They show what failed, with your Wi-Fi name and addresses hidden.

## 4. Start again with a fresh card
The full image is on the build PC in the `out` folder, named `r36ultra-desktop-<date>.img`. It is not on GitHub:
files there may be at most 2 GB.

- **Writing it erases everything on the card**, including your files, Wi-Fi password and settings.
- To save your files first, copy them to a USB drive on the handheld. Windows can't open the Linux part of the card.
- Only `tools/Write-R36Card.ps1` may write the card. It accepts one disk only, checked by size and contents, never a
  PC drive, and needs your confirmation for every single write.
- Afterwards, connect to Wi-Fi and install the newest update.

**If the SanDisk card itself breaks:** the writing tool refuses any other card, on purpose. A replacement card has to be
added to it first.

## 5. Go back to the original system
Switch off, take the Ubuntu card out and put the original card in. Ubuntu never changes the original card.

## What you should keep safe
- **The original card.**
- **The folder `Documents\R36-Ubuntu-PRIVATE-signing-key`**, copied to a place that isn't this PC. Without this key no more
  updates can be made for a handheld that is already set up. Never share or upload it.
