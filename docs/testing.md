# Testing guide

## Stage 1 — read-only inspection of the stock system

Nothing is written to the handheld or any card. You need the handheld, your
home Wi-Fi, and this PC on the same network.

1. **Leave the handheld's own card(s) inside** — on some units the stock
   system runs from that card. Never remove or insert a card while the
   handheld is on. (The handheld's card is *not* the SanDisk card used for
   Ubuntu; keep it as a backup of the original system.)
2. Power on normally. In the stock menu, open **Settings → Network**:
   * connect to your Wi-Fi,
   * turn **SSH** on (EmuELEC: *Main Menu → Network Settings → Enable SSH*),
   * note the **IP address** shown (looks like `192.168.1.50`).
3. Put the handheld somewhere you can press its buttons — keep it on a menu
   screen (not inside a game).
4. On the PC, open PowerShell in the project folder and run (with your IP):

   ```powershell
   .\tools\Inspect-Stock.ps1 -DeviceIp 192.168.1.50
   ```

   * type `yes` if asked to trust the device,
   * type the SSH password yourself (stock EmuELEC is usually `emuelec`),
   * when the console says **NOW: press every button**, press each button
     once (D-pad, A, B, X, Y, L1, R1, L2, R2, L3, R3, Select, Start, FN,
     Vol+, Vol−), then roll each stick to its limits and in a circle. You
     have 60 seconds.
5. The report is saved in `docs\stock\inspect-<date>.txt`. Tell me when it is
   there and I will analyse it.

If your menu has no SSH option, tell me — we will skip to the on-device
self-test of Stage 2 (after your approval of the pre-flash report).
