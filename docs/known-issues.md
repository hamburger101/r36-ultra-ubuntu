# Known issues

Last checked: 25 December 2026, release 2026.12.15.21 on the device.

## Hardware (an update can't fix these)
| Issue | What we know |
|---|---|
| **Left stick** | Works only now and then, on the original system too. Most likely a loose connection. The desktop ignores it, so it can't move the pointer by itself. The right stick does the pointer |
| **Vibration** | No working motor. The original system switched the motor pin on three times and nothing was felt |
| **Red charging light** | Stays on while charging even when LED36 is set to Off. It doesn't seem to be controlled by software |

## Software
| Issue | Status |
|---|---|
| Linux 7.1 gets no new security fixes since September 2026 | 2026.12.15.21 has its last release, 7.1.13. Moving to a newer series is planned |
| The clock can be wrong after start-up, once by 11 days | The clock chip sometimes loses its time. It corrects itself as soon as Wi-Fi is connected |
| **The Wi-Fi chip crashes during large downloads** | 7, 10 and 8 times in three sessions, the last two while updates .20 and .21 downloaded. It restarts by itself within seconds, and a damaged update would be refused. A known fault of this driver on other handhelds too. **2026.12.15.22 has a likely fix, not proven on the device yet:** R36 Settings > Wi-Fi > Wi-Fi test shows whether it helps. Details: [wifi.md](wifi.md) |
| Wi-Fi may be slow | One download ran at about 100 kB/s. The Wi-Fi crashes above may be the reason |
| Bluetooth sound | Not installed yet. The handheld has no Bluetooth of its own either, see [bluetooth.md](bluetooth.md) |
| Sleep | Switched off, because waking up was never tested |
| No web browser yet | See [browser.md](browser.md) |
| Charger input | Ubuntu may draw up to 1500 mA from the charger (original: 500 mA). The battery itself gets at most 500 mA |

## Not confirmed on the device yet
- Switching off by itself at 3.5 V
- Sound through headphones (plugging them in is detected)
- USB Wi-Fi and USB Bluetooth adapters, PS5 controller, external keyboard and mouse
- Graphics speed, and anything that runs for hours
