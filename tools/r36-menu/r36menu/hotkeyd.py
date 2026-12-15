"""r36-hotkeyd: always-on helper for the built-in keys.

  VOL+ / VOL-          sound volume up / down (5 % steps)
  FN + VOL+ / VOL-     screen brightness up / down
  headphone jack       switches between speaker and headphones
It only listens (no grab), so games and the menu still see every key.
On the desktop the gamepad is held by r36-padd, which signals FN through
the file /run/r36/fn-held.
"""
import os
import select
import time

from r36selftest import hw

from . import audio

try:
    import evdev
    from evdev import ecodes
except ImportError:
    evdev = ecodes = None


def first_boot_mixer():
    # No saved mixer state yet (first boot): pick a sensible volume.
    if not os.path.exists("/var/lib/alsa/asound.state"):
        audio.set_volume(70)
        audio.save_mixer()


def main():
    if evdev is None:
        raise SystemExit("python3-evdev missing")
    inp = hw.Inputs()
    first_boot_mixer()
    jack = inp.jack_state()
    audio.set_route(audio.route_for(audio.get_mode(), bool(jack)))
    fn_held = False
    fds = {d.fd: d for d in inp.devices}
    last_save = 0.0
    dirty = False
    while fds:
        r, _, _ = select.select(list(fds), [], [], 5)
        if not r and dirty and time.monotonic() - last_save > 5:
            audio.save_mixer()
            dirty = False
        for fd in r:
            dev = fds[fd]
            try:
                events = list(dev.read())
            except OSError:
                fds.pop(fd, None)
                continue
            for ev in events:
                if ev.type == ecodes.EV_KEY:
                    if ev.code == ecodes.BTN_MODE:
                        fn_held = ev.value != 0
                    elif ev.code in (ecodes.KEY_VOLUMEUP, ecodes.KEY_VOLUMEDOWN) and ev.value in (1, 2):
                        up = ev.code == ecodes.KEY_VOLUMEUP
                        # on the desktop r36-padd holds the gamepad and reports FN here
                        if fn_held or os.path.exists("/run/r36/fn-held"):
                            audio.change_brightness(0.1 if up else -0.1)
                        else:
                            audio.change_volume(5 if up else -5)
                            dirty = True
                            last_save = time.monotonic()
                elif ev.type == ecodes.EV_SW and ev.code == ecodes.SW_HEADPHONE_INSERT:
                    audio.set_route(audio.route_for(audio.get_mode(), ev.value == 1))


if __name__ == "__main__":
    main()
