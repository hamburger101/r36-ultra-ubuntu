# Memory use

The handheld has 1 GB, of which Linux can use **973 MB**.

## Measured on the device
About one minute after start-up, desktop open, nothing else running:

| Version | Used | Free for programs |
|---|---|---|
| Text-only test image | 236 to 243 MB | |
| Desktop, 21 December | 538 to 566 MB (first two starts: 646 and 656 MB) | |
| Desktop, 22 December and .18 | 554 to 591 MB | 418 MB in the .18 log |
| **Desktop .19** | **535 to 536 MB** | **436 to 438 MB** |
| Desktop .20 | 554 MB (579 MB with R36 Settings open) | 419 MB (394 MB) |

The differences between versions are small enough to be partly chance: each number is one or two start-ups.
Two logs with a wrong date (574 and 635 MB) are left out, because their version isn't certain.

## Who uses it (.19, device)
| Program | Own share |
|---|---|
| Xorg (draws the screen) | 99 MB |
| File manager, also draws the desktop | 38 MB |
| USB drive and trash helpers (4 programs) | 54 MB |
| Our two controls programs | 31 MB |
| Taskbar | 28 MB |
| Wi-Fi tray icon | 25 MB |
| Power settings program | 25 MB |
| Sound (WirePlumber) | 18 MB |

## The 350 MB goal
**Not reached, and not realistic with LXQt.** Removing duplicates may save 50 to 90 MB (an estimate). That is planned for
stage 4, together with the browser.

## When memory runs out
1. Unused data is squeezed into **zram**: compressed memory, up to half the RAM. Nothing is written to the card.
2. If that isn't enough, **earlyoom** closes the largest program before the whole system freezes.

## Not measured yet
A web browser, several tabs, games, and use over several hours.
