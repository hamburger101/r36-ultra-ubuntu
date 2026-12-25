# Built-in Wi-Fi (RK915)

The RK915 chip has no driver in normal Linux. We use the open driver from
[rei512/rk915](https://github.com/rei512/rk915) (pinned in [PINNED-sources.txt](PINNED-sources.txt)) with our patches in
`kernel/patches/rk915-*.patch`.

## The crashes during large downloads
**What the logs show:** while updates .20 and .21 downloaded (16 MB each), the chip stopped answering 10 and 8 times. The
driver restarted it each time and the downloads finished. It also happened 7 times on 21 December.

**What others found:** the driver's own README lists it as a known issue. The author of
[ROCKNIX PR 3252](https://github.com/ROCKNIX/distribution/pull/3252) sees the same on another RK3326 handheld. No fix was published.

**Likely cause:** the chip hands over received data as a chain of packets. Our driver could send something in the middle of
that chain. A second, independent driver for the same chip,
[sv6160-rk915](https://codeberg.org/aenertia/sv6160-rk915), never does that. Its author measured about 2.6 MB/s and much
rarer crashes on another handheld.

**The change (2026.12.15.22, `rk915-0002`):**
1. Nothing is sent until the whole chain has been read.
2. While the chip is busy, the driver looks again every few microseconds instead of once per millisecond, like the
   manufacturer's own Linux did.

**This is a well-founded guess, not a proven fix.** Only the handheld can show it.

## Wi-Fi test
**R36 Settings > Wi-Fi > Wi-Fi test** downloads the same 16 MB file four times, with the change on, off, on and off, and
counts the crashes. The change is always on again afterwards. The result is also saved in `r36-logs` on BOOT.

| Result | Meaning |
|---|---|
| "New" has 0 crashes, "Old" has several | The change works |
| Both have about the same number | It doesn't help |
| Both have 0 | Not conclusive: repeat it later |

## If it doesn't help
The next option is the sv6160-rk915 driver. It is newer, larger, was never tried on an R36 Ultra, and also has a known
crash that it recovers from in about 10 seconds. Changing the driver would be a bigger step and needs approval first.
