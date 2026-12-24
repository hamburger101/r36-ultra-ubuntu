# Bluetooth

**The R36 Ultra has no Bluetooth of its own.** Its RK915 chip is Wi-Fi only. You need a small USB adapter plus the USB-C dongle.
USB drives working on that dongle doesn't prove that a Bluetooth adapter will work.

## Which adapter
**None has been tested on this handheld yet.** On paper, these fit our kernel:

| Chip | Example | USB ID | Firmware | Note |
|---|---|---|---|---|
| **RTL8761BU** (first choice) | TP-Link UB500 | `2357:0604` | installed since .19 | Some need to be unplugged and plugged in again after a restart |
| RTL8761BU | ASUS USB-BT500 | `0b05:190e` | installed since .19 | |
| RTL8761BU | no-name | `0bda:8771` | installed since .19 | |
| CSR8510 A10 | many cheap ones | `0a12:0001` | not needed | Many are imitations that work badly |

Check the ID on a Windows PC: Device Manager > the adapter > Properties > Details > Hardware Ids.

## What should work
| | Status |
|---|---|
| Finding and pairing devices in R36 Settings > Bluetooth | The menu exists. Never tried with an adapter |
| Controllers, keyboards, mice | Drivers are included. Not tested |
| **Headphones and speakers** | **Not possible yet**: the sound system's Bluetooth part isn't installed. Planned for stage 5 |

## Memory
Without an adapter, the Bluetooth service doesn't run.
