# Performance

## Measured on the device (.19)
| What | Result |
|---|---|
| Start-up | 10.6 seconds, plus a few more until the desktop is complete |
| of that, the kernel | 2.0 seconds |
| Memory | see [memory-report.md](memory-report.md) |
| Download over built-in Wi-Fi | about 100 kB/s, once, from Ubuntu's server. Not a proper speed test |

## Measured only in the emulator
| What | Before | Now |
|---|---|---|
| Controls program, wake-ups per second when nothing is touched | about 100 | 0.3 to 0.4 |

## Settings we use, and why
| Setting | Reason |
|---|---|
| Processor speed follows the load (`schedutil`) | The kernel's own default is always full speed |
| Compressed memory (zram), used early | Much faster than the card, and saves the card from wear |
| Card writes in small, steady batches | Fewer hiccups |
| No Snap, no automatic update timers | They cost memory and run at bad moments |
| Suggested extra packages are not installed | Smaller and faster |

## Known limits
- The slowest processor speed is **1008 MHz**. The original also uses 408 to 816 MHz. Changing this can affect stability, so it
  gets its own test in stage 3.
- Graphics speed was never measured. The Mali-G31 driver loads, which doesn't prove games run well.
