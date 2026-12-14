# Stage 2: the hardware test card

This card is **not** the desktop yet. It is a small Ubuntu 26.04 system that
starts a guided **hardware self-test** on the R36 Ultra's screen, so we can check
every part (screen, buttons, sticks, sound, Wi-Fi, USB, battery) on *your*
handheld before building the full desktop.

## What is on the card

| Area | Contents |
|---|---|
| Hidden start area | the R36 Ultra bootloader (same files ArkOS4Clone uses, checksum-pinned) |
| `BOOT` (FAT32, 256 MB) | `boot.ini`, the Linux kernel `Image`, the device tree `rk3326-r36ultra.dtb`, and the **`r36-logs`** folder where test reports are saved |
| `ROOTFS` (ext4) | Ubuntu 26.04 (official packages), our kernel 7.1.2-r36ultra, joypad and RK915 Wi-Fi drivers, the self-test |

The handheld's internal memory (eMMC, with the original system) is switched
off in this Linux, so nothing in it can be changed by this system.

## 1. Write the card (on the PC)

Only do this after you've said yes in the chat. Claude gives you the go-ahead and the exact command.

1. Open the Start menu, type **PowerShell**, right-click **Windows PowerShell** and choose **Run as administrator**.
2. Run:
   ```powershell
   cd C:\Users\ADMIN\Documents\R36-Ubuntu
   powershell -ExecutionPolicy Bypass -File .\tools\Write-R36Card.ps1
   ```
3. The script:
   - lists every disk;
   - asks you to **take the card out**, press Enter, **put it back**, press Enter;
   - asks you to type the disk number (it shows it, normally **1**);
   - asks you to type `ERASE 63864569856`.
4. Writing takes a few minutes, then the card is read back and checked.
5. If Windows says *"You need to format the disk"*, click **Cancel**. Never format it.
6. When it says **VERIFIED**, eject the card (right-click the `BOOT` drive in File Explorer > **Eject**).

## 2. Run the test (on the R36 Ultra)

1. Turn the handheld **off**.
2. Take out its own card, if it has one, and keep it safe. Put the Ubuntu card in the slot.
   (If your handheld has two card slots, use the one ArkOS-type systems boot from: usually the one marked **TF1** / **OS**.)
3. Turn it on. After about 20–40 seconds the screen shows **R36 ULTRA SELF-TEST** in large letters.
4. Follow the yellow prompts. **A = yes, B = no.** Each step waits on its own and moves on if nothing happens.
   - Colour bars: answer whether you see red/green/blue/white/yellow bars and four corner marks.
   - Buttons: press the one shown (19 in total, including volume + and −).
   - Sticks: keep still, then push in the direction asked, then roll both in circles.
   - Power: a **short tap** only.
   - Vibration, speaker tone, headphones (optional), brightness, Wi-Fi scan.
   - USB: plug a USB stick in with an OTG adapter if you have one, or press B to skip.
5. At **DONE**, press **START**. The **SETTINGS** menu opens (D-pad or left stick = move,
   A = choose, B = back). To switch off, press **POWER** and choose **Power off**.
   The self-test runs by itself only the first time; later you can start it again from
   **Settings → Hardware self-test**.
6. Put the card in the PC. Open the **BOOT** drive > **r36-logs**. Tell Claude in the chat; Claude reads the reports from there.

## If something goes wrong

| What you see | What it means / what to do |
|---|---|
| The original EmuELEC menu starts | The handheld started from its internal memory instead of the card. Turn it off, re-seat the card, and try again. Tell Claude: the boot order is one of the open questions. |
| Black screen for more than 2 minutes | Turn it off (hold POWER about 10 s). Put the card in the PC: if `r36-logs` has a `boot-…` file, Linux started and the problem is the screen setup. If it doesn't, the bootloader/kernel didn't start. Tell Claude either way. |
| Screen shows text, but it's garbled or shifted | The display started, which is useful information. Finish what you can, or switch off. |
| Buttons do nothing | Every button step times out after 15 s, so just wait. The report records it. |

Nothing in these failures can harm the handheld: the original system is untouched, so
taking the Ubuntu card out brings the original system back.
