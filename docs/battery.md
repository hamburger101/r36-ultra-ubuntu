# Battery and charging

## Your battery
Read from the label: **3.7 V, 3500 mAh, 12.95 Wh, size code 804068** (8 mm thick, 40 mm wide, 68 mm long).

The original system is set up for 2832 mAh, and so is Ubuntu. The percentage is calculated from that number.

## What Ubuntu does (since 2026.12.15.19)
| | Value | Source |
|---|---|---|
| Charging current | at most 500 mA | the original system's own files |
| Full at | 4.2 V | same |
| Empty at | 3.5 V: a warning, then switches off after 30 seconds | same limit as the original |
| Percentage table | copied from your original card | same |

A full charge takes **at least 7 hours**. Before .19 the limit was 1500 mA, three times the original's.

## Measured on the device
| Log | Current | Battery | Shown |
|---|---|---|---|
| 22 Dec, before .19, charging | 1516 mA | 3.94 V | 41% |
| 22 Dec, before .19, in use | 391 to 474 mA drawn | 3.75 to 3.52 V | 43 to 12% |
| 24 Dec, .19, charging | 386 mA | 4.18 V | 75% |
| 24 Dec, .19, full | 11 mA | 4.14 V | 100%, "Full" |

These are single readings about a minute after start-up. **Battery life was never measured**, so no claims about it.

## Good to know
- After a change of the battery settings, charge to 100% once so the percentage starts from the right point.
- **+** next to the percentage means it is charging or full.
- Don't run the battery empty on purpose.
- **Stop charging** if the battery gets hot, swells or smells.

## Replacing the battery
Look for **804068** (804065 and 804066 are slightly shorter), 3.7 V, with the same plug. **Check the plug's plus and minus
against the old battery**: the wire colors and order differ between sellers, and a swapped plug can destroy the handheld.
A real 5000 mAh battery doesn't fit in the compartment. If one this size claims 5000 mAh, the number is wrong.
