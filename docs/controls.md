# Using the R36 Ultra desktop with the built-in controls

The desktop image starts straight into the **LXQt desktop** (no password).
A small program, **r36-padd**, turns the sticks and buttons into a mouse and
keyboard, so no real mouse or keyboard is needed.

## Desktop mode (normal)

| Control | What it does |
|---|---|
| Right stick | move the mouse pointer (push a little = slow, all the way = fast) |
| FN + right stick | scroll (up/down and sideways) |
| A | left click (hold A and move the right stick to drag) |
| X | right click (menus such as "Copy", "Paste", "Properties") |
| L3 (press the left stick) | middle click |
| B | Escape: back / close a menu or dialog |
| START | Enter |
| D-pad | arrow keys (move in lists, menus and file views) |
| SELECT | open the main menu (bottom-left) |
| FN + X, then Controls | pointer speed and stick deadzone |
| FN + D-pad left / right | jump onto the taskbar, then along it (A clicks) |
| D-pad (pointer on the taskbar) | left / right = next item, up = leave the taskbar |
| D-pad (keyboard open) | move key by key on the on-screen keyboard, A types |
| L1 / R1 | switch to the previous / next window |
| L2 / R2 | Shift+Tab / Tab: move between buttons and fields |
| R3 (press the right stick) | held = Ctrl (e.g. R3 + A on files selects several) |
| Y | on-screen keyboard on / off (click its keys with the pointer and A) |
| FN + START | close the current window |
| FN + X | open **R36 Settings** |
| FN + D-pad up / down | screen brighter / darker |
| FN + L1 / R1 | Page Up / Page Down |
| VOL+ / VOL- | volume (FN + VOL = brightness) |
| POWER | log out / restart / power off menu |
| FN + SELECT | game mode on / off (see below) |

> **Left stick:** on the tested R36 Ultra it works only now and then, on the original
> system too. Most likely a loose connection. Its random values made the pointer drift,
> so the desktop ignores it. Games still see it and may drift.

## Game mode

Games need the real gamepad, not a mouse. Game mode switches on **by itself**
while RetroArch or R36 Settings is open and switches back when they close.
For other games, press **FN + SELECT** before starting the game and again
afterwards (a small message tells you which mode is on).

## R36 Settings

Open it from the **first icon in the bottom panel**, the main menu
(System > R36 Settings) or **FN + X**. It is the same controller menu as on
the test image: Wi-Fi (with the remote login switch), Bluetooth (USB adapter), sound,
brightness, controls, date and time, updates, controller test, system information,
restart / power off.
D-pad moves, A chooses, **B on its first page closes it**.

## LED36 (light colors)

Main menu (SELECT) > Preferences > **LED36**. D-pad moves, A chooses, B closes.
Changes apply at once and are put back at every start-up.

* **Stick lights:** off, red, yellow, green, cyan, blue, pink, white, pulse, rainbow.
  These are fixed effects of the light chip: no other colors or brightness, and
  both sticks always match.
* **Indicator light:** off, blue, red, purple (it is one blue and one red LED). While charging, a
  red light stays on even when this is off: it doesn't seem to be controlled by software.

## Games (RetroArch)

1. Copy your own game files into the **ROMs** folder in your home folder
   (with a USB stick and the file manager, or over the network).
2. Open **RetroArch** (third icon in the bottom panel), choose **Load Content**,
   then the game. Included: NES, SNES, Game Boy / Color / Advance, PC Engine.
3. In a game: **FN + X** = RetroArch menu, **FN + START** = quit,
   **FN + R1 / L1** = save / load state.

SDL games get a ready-made controller layout automatically (set when the
desktop starts).

## USB sticks

Plug a USB stick into the USB-C port with an OTG adapter. It appears in the
**file manager** and in the bottom panel (eject icon). FAT32, exFAT, NTFS and
ext4 work. Always use **Eject** before unplugging.

## Not available (yet)

* **Suspend / sleep** is switched off: it has not been tested on this hardware
  (the screen or Wi-Fi might not wake up). Use Power off.
* The **hardware self-test** runs only on the console image, because it needs
  the whole screen.
* A **web browser**: see [browser.md](browser.md).

## Technical notes

* r36-padd runs inside the desktop session as the user `r36`. It holds the
  gamepad exclusively in desktop mode (so games and X do not see stray
  presses) and creates two virtual devices through `/dev/uinput`
  ("R36 Ultra Desktop Mouse", "R36 Ultra Desktop Keys").
* While FN is held it creates `/run/r36/fn-held`, so the always-running
  volume-key helper (`r36-hotkeyd`) knows that FN + VOL means brightness.
* The user `r36` has no password and may use `sudo` without one (the handheld
  has one user and no keyboard). Set a password in a terminal with
  `sudo passwd r36` if you want one.
* The mapping logic is unit-tested on the PC: `tools/r36-padd/tests/`.
