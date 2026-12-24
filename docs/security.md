# Security

## How it is protected
| Part | Protection |
|---|---|
| R36 updates | Signed with a private key that is only on the build PC. The handheld refuses anything changed or unsigned. Tested with a tampered update |
| Ubuntu packages | Only from Ubuntu's official servers, checked by Ubuntu's own signatures |
| Remote login (SSH) | **Off** unless you switch it on in R36 Settings > Wi-Fi. Accepts only a key, never a password |
| Logs on the BOOT partition | Wi-Fi names, network addresses and the processor's serial number are hidden |
| Card and eMMC | Ubuntu's settings hide an internal eMMC from Linux. This is a Linux-level protection, not an absolute guarantee |

## Weak points, honestly
- **The kernel gets no more security fixes** (Linux 7.1 ended in September 2026). Next stage.
- **Ubuntu's security updates aren't automatic.** Install them now and then with R36 Settings > Updates > Ubuntu security updates.
- **No password.** Anyone holding the handheld can use it and change everything, and so can every program you start.
  That suits a device without a keyboard, but a browser should later run with fewer rights.
- **The card isn't encrypted.** Your files and saved Wi-Fi passwords can be read from the card on a Linux PC.
- **No firewall.** With remote login off, the emulator test found no program that accepts connections from the network, see
  [testing.md](testing.md). A firewall would have nothing to block today.
- **No AppArmor** (extra fences around programs), because the kernel is built without it. This matters more once there is a browser.
- **The bootloader is a ready-made file.** It is checked against a fixed checksum, but its exact source was never published.

## Where the parts come from
Exact versions and checksums are in [PINNED-sources.txt](PINNED-sources.txt).
