# Test report

Last update: 25 December 2026, version 2026.12.15.22.

**2026.12.15.22 changes the Wi-Fi driver and has not run on the handheld yet.**

**2026.12.15.21 has a newer kernel (Linux 7.1.13) and runs on the handheld.** The user checked screen, controls, sound, Wi-Fi
and LED36. **USB drives and charging have not been checked with this kernel.** "Passed" in the last column is from the
version in brackets, or older.

**The emulator never proves that hardware works.** It checks Ubuntu, the desktop, the controls program and updates on the
PC. Screen, sound, Wi-Fi, buttons and battery can only be tested on the handheld.

## Results

| Part | Emulator / PC | On the handheld |
|---|---|---|
| Start-up, desktop | Passed | Passed (.21): 10.7 seconds, nothing failed to start |
| Card check at every start | Passed | Passed (.19) |
| Signed update, refusing a changed one | Passed | Installing: passed (.21) |
| Going back to the previous kernel with its drivers | Passed | Not tested. Both kernels are on the card |
| Full image (.20) | Passed | **Not tested** |
| Screen, brightness | can't be tested | Passed (.21) |
| Buttons, volume, power key | can't be tested | Passed (.21) |
| Right stick | program only: passed | Passed (.21) |
| Left stick | can't be tested | **Failed**: faulty hardware, on the original system too |
| Vibration | can't be tested | **Failed**: no working motor |
| Speaker | can't be tested | Passed (.21) |
| Headphones | can't be tested | Plugging in is detected. Sound not confirmed |
| Built-in Wi-Fi, connecting | driver loads | Passed (.21) |
| Built-in Wi-Fi, large downloads | can't be tested | **Unstable** (.19, .20): the chip restarted 10 and 8 times while an update downloaded. The downloads still finished. The change in .22 needs the Wi-Fi test on the handheld |
| USB drives, eject | can't be tested | Passed with the older kernel. Not tested with .21 |
| Charging, percentage, "Full" | can't be tested | Passed (.19), from single readings. Not tested with .21 |
| Switching off at 3.5 V | rule only: passed | Not tested. Please don't drain the battery for it |
| Crash recorder | can't be tested | Passed (.20): 16 wrong bytes repaired, nothing lost. A real crash has not happened |
| LED36 lights | window only: passed | Passed (.21) |
| Extract here, 12/24-hour clock | Passed | Not confirmed |
| Remote login off, private details hidden in logs | Passed | Passed (.20) |
| USB Wi-Fi and Bluetooth adapters | drivers and firmware are there | Not tested |
| PS5 controller, external keyboard and mouse | drivers are there | Not tested |
| Graphics speed, games, browser, long use | not tested | Not tested |

## Network check
With remote login on for the test, the emulator found **no other program that accepts connections** from the network
(only DHCP, which gets the handheld its address, and services reachable from the handheld itself).

## How to run the tests
In WSL, as root. All of them work on throwaway copies and never touch a card.

| Test | Command | Takes about |
|---|---|---|
| Program logic (66 tests) | `cd tools && PYTHONPATH=r36-selftest:r36-menu:r36-padd python3 -m pytest r36-menu/tests` (also `r36-selftest`, `r36-padd`, `led36`) | seconds |
| New image: desktop, settings, update, restart | `DESKTOP=1 bash build/60-qemu-smoke-test.sh` | 5 minutes |
| Upgrade: recovery image, published release, new update, back to the old kernel | `bash build/61-upgrade-test.sh` | 5 minutes |
| A published release | `python3 build/80-check-release.py` | seconds |

Screenshots from the emulator are saved in `out/`.

## Tests on the handheld
- **R36 Settings > Controller test** shows live what every button and stick reports.
- About a minute after each start, a report is saved in the `r36-logs` folder on the card's BOOT partition: battery, memory,
  errors, and the end of the previous session.
