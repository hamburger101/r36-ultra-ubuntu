"""Runs as root inside the emulator, on the live desktop: a pretend R36 gamepad checks
that r36-padd rests while nothing is touched and still reacts.
build/60-qemu-smoke-test.sh:  ssh ... python3 - < emulator_pad.py"""
import os
import subprocess
import time

from evdev import AbsInfo, InputDevice, UInput, ecodes as e, list_devices

axis = AbsInfo(value=0, min=-1800, max=1800, fuzz=32, flat=32, resolution=0)
keys = [e.BTN_SOUTH, e.BTN_EAST, e.BTN_NORTH, e.BTN_WEST, e.BTN_TL, e.BTN_TR, e.BTN_TL2, e.BTN_TR2,
        e.BTN_SELECT, e.BTN_START, e.BTN_MODE, e.BTN_THUMBL, e.BTN_THUMBR]
pad = UInput({e.EV_KEY: keys, e.EV_ABS: [(c, axis) for c in (e.ABS_X, e.ABS_Y, e.ABS_RX, e.ABS_RY)]},
             name="R36 Ultra Gamepad (emulator test)")
time.sleep(6)
pid = subprocess.run(["pgrep", "-u", "r36", "-f", "r36padd.main"], capture_output=True, text=True).stdout.split()[-1]
devices = {d.name: d for d in map(InputDevice, list_devices())}
mouse = devices["R36 Ultra Desktop Mouse"]


def wakeups():
    with open(f"/proc/{pid}/status") as f:
        return sum(int(ln.split()[1]) for ln in f if "ctxt_switches" in ln)


def moved():
    total = 0
    try:
        for ev in mouse.read():
            total += ev.value if ev.type == e.EV_REL and ev.code == e.REL_X else 0
    except BlockingIOError:
        pass
    return total


def grabbed():
    try:
        devices[pad.name].grab()
        devices[pad.name].ungrab()
        return False
    except OSError:
        return True


time.sleep(16)
before = wakeups()
time.sleep(12)
rest = (wakeups() - before) / 12
moved()
pad.write(e.EV_ABS, e.ABS_RX, 1800); pad.syn()
time.sleep(1)
pad.write(e.EV_ABS, e.ABS_RX, 0); pad.syn()
time.sleep(0.3)
right = moved()
time.sleep(1)
after = moved()
held = grabbed()
time.sleep(16)
with open("/tmp/retroarch", "w") as f:          # r36-padd recognises games by process name
    f.write("#!/bin/sh\nsleep 8\n:\n")
os.chmod("/tmp/retroarch", 0o755)
game = subprocess.Popen(["/tmp/retroarch"])
time.sleep(5)
released = not grabbed()
game.wait()
time.sleep(4)
back = grabbed()
print(f"wakeups/s at rest: {rest:.1f}; pointer moved {right} px, then {after}; "
      f"desktop holds pad: {held}; game gets pad: {released}; desktop takes it back: {back}")
assert rest < 10 and right > 50 and after == 0 and held and released and back
