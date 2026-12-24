"""r36-padd: runs inside the desktop session (started by LXQt autostart, as the
logged-in user). Reads the built-in gamepad and drives a virtual mouse and
keyboard (uinput) in desktop mode. In game mode the gamepad is released so
games (SDL, RetroArch) and R36 Settings read it directly. Game mode switches
on by itself while a known program runs, or by hand with FN + SELECT."""
import glob
import json
import os
import select
import subprocess
import time

import evdev
from evdev import UInput, ecodes

from . import mapping as M

# programs (process names) that read the gamepad themselves
GAMES = {"retroarch", "r36-settings"}
FN_FILE = "/run/r36/fn-held"           # tells r36-hotkeyd that FN is held
CONTROLS = "/etc/r36/controls.json"     # pointer speed / deadzone, written by R36 Settings
TICK = 0.01
PROGRAMS = {
    "settings": ["r36-settings"],
    "leave": ["lxqt-leave"],
}


def find_devices():
    pad = power = None
    for path in evdev.list_devices():
        try:
            d = evdev.InputDevice(path)
        except OSError:
            continue
        keys = d.capabilities().get(ecodes.EV_KEY, [])
        if pad is None and "Gamepad" in d.name and "R36" in d.name:
            pad = d
        elif power is None and ecodes.KEY_POWER in keys and ecodes.BTN_SOUTH not in keys:
            power = d
        else:
            d.close()
    return pad, power


def game_running():
    for comm in glob.glob("/proc/[0-9]*/comm"):
        try:
            with open(comm) as f:
                if f.read().strip() in GAMES:
                    return True
        except OSError:
            pass
    return False


def brightness(step):
    for bl in glob.glob("/sys/class/backlight/*"):
        try:
            mx = int(open(f"{bl}/max_brightness").read())
            cur = int(open(f"{bl}/brightness").read())
            new = max(max(1, mx // 20), min(mx, cur + step * mx // 10))
            with open(f"{bl}/brightness", "w") as f:
                f.write(str(new))
        except (OSError, ValueError):
            pass


def notify(text):
    try:
        subprocess.Popen(["notify-send", "-t", "2500", "R36 controls", text],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass


def set_fn(held):
    try:
        if held:
            open(FN_FILE, "w").close()
        elif os.path.exists(FN_FILE):
            os.remove(FN_FILE)
    except OSError:
        pass


class Pad:
    def __init__(self):
        self.mouse = UInput({ecodes.EV_KEY: [M.BTN_LEFT, M.BTN_RIGHT, M.BTN_MIDDLE],
                             ecodes.EV_REL: [ecodes.REL_X, ecodes.REL_Y, ecodes.REL_WHEEL,
                                             ecodes.REL_HWHEEL]},
                            name="R36 Ultra Desktop Mouse")
        self.kbd = UInput({ecodes.EV_KEY: [k for k in M.VIRTUAL_KEYS
                                           if k not in (M.BTN_LEFT, M.BTN_RIGHT, M.BTN_MIDDLE)]},
                          name="R36 Ultra Desktop Keys")
        self.map = M.Mapper()
        self.auto_game = False
        self.dev = self.power = None
        self.onboard = None
        self.tuning = M.settings({})
        self.settings_mtime = None
        self.pos = [M.SCREEN // 2, M.SCREEN // 2]     # pointer position, kept by counting our own moves
        # shortcut: left stick ignored (on the tested unit it sends random X values), add M.ABS_X/Y back once it is fixed
        self.ax = {c: 0 for c in (M.ABS_RX, M.ABS_RY)}
        self.amax = 1800
        self.acc = {k: M.Accumulator() for k in ("x", "y", "w", "h")}

    def attach(self):
        self.dev, self.power = find_devices()
        if self.dev:
            try:
                self.amax = max(1, self.dev.absinfo(M.ABS_X).max)
            except OSError:
                pass
            self.apply_grab()

    def apply_grab(self):
        if not self.dev:
            return
        try:
            if self.map.mode == M.DESKTOP:
                self.dev.grab()
            else:
                self.dev.ungrab()
        except OSError:
            pass

    def run_program(self, name):
        if name == "keyboard":                       # Y: on-screen keyboard on / off
            if self.onboard and self.onboard.poll() is None:
                self.onboard.terminate()
                self.onboard = None
                return
            # xvkbd: opens in well under a second, ~7 MB only while open (onboard took ~5-10 s).
            # The strut reserves the bottom 296 px (keyboard + panel) so windows and drop-down
            # lists stay above the keyboard; exec keeps xvkbd as this process, so Y can close it.
            cmd = ["sh", "-c", "( for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do sleep 0.1; "
                   "xprop -name 'xvkbd - Virtual Keyboard' -f _NET_WM_STRUT_PARTIAL 32c "
                   "-set _NET_WM_STRUT_PARTIAL '0, 0, 0, 296, 0, 0, 0, 0, 0, 0, 0, 719' 2>/dev/null && break; done ) & "
                   "exec xvkbd -xtest -compact -no-keypad -geometry 720x250+0+424"]
        else:
            cmd = PROGRAMS[name]
        try:
            p = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if name == "keyboard":
                self.onboard = p
                self.warp(*M.KEYBOARD_FIRST_KEY)
        except OSError:
            pass

    def emit(self, actions, quiet=False):
        for a in actions:
            if a[0] == "key":
                ui = self.mouse if a[1] in (M.BTN_LEFT, M.BTN_RIGHT, M.BTN_MIDDLE) else self.kbd
                ui.write(ecodes.EV_KEY, a[1], a[2])
                ui.syn()
            elif a[0] == "brightness":
                brightness(a[1])
            elif a[0] == "fn":
                set_fn(a[1])
            elif a[0] == "run":
                self.run_program(a[1])
            elif a[0] == "mode":
                self.apply_grab()
                if not quiet:
                    notify("Game mode: games get the real gamepad. FN + SELECT goes back."
                           if a[1] == M.GAME else "Desktop mode: sticks and buttons drive the desktop.")

    def jump(self, dx, dy):
        self.mouse.write(ecodes.EV_REL, ecodes.REL_X, dx)
        self.mouse.write(ecodes.EV_REL, ecodes.REL_Y, dy)
        self.mouse.syn()
        self.pos = [M.clamp(self.pos[0] + dx), M.clamp(self.pos[1] + dy)]

    def warp(self, x, y):
        """Put the pointer on an exact screen spot (the virtual mouse has no acceleration)."""
        self.jump(-4000, -4000)
        self.jump(x, y)

    def taskbar_nav(self, ev):
        """FN + D-pad left/right jumps onto the taskbar and along it; while the pointer
        is on the taskbar the D-pad alone steps left/right and UP leaves it."""
        on_bar = self.pos[1] >= M.BAR_TOP
        lr = ev.code in (M.BTN_DPAD_LEFT, M.BTN_DPAD_RIGHT)
        if (self.map.mode != M.DESKTOP or ev.code in self.map.down
                or not ((self.map.fn and lr) or (on_bar and not self.map.fn and ev.code in M.KEYBOARD_STEP))):
            return False
        if ev.value == 1:
            if ev.code == M.BTN_DPAD_UP:
                self.jump(0, -150)
            elif lr:
                step = 1 if ev.code == M.BTN_DPAD_RIGHT else -1
                x = M.bar_stop(self.pos[0], step) if on_bar else (20 if step > 0 else 700)
                self.warp(x, M.BAR_Y)
        return True

    def keyboard_nav(self, ev):
        """D-pad moves between on-screen keyboard keys while it is open."""
        if (self.map.mode != M.DESKTOP or self.map.fn or ev.code not in M.KEYBOARD_STEP
                or ev.code in self.map.down or not (self.onboard and self.onboard.poll() is None)):
            return False
        if ev.value == 1:
            self.jump(*M.KEYBOARD_STEP[ev.code])
        return True

    def move(self):
        """One pointer / scroll step; False while the stick is at rest."""
        if self.map.mode != M.DESKTOP:
            return False
        sdx, sdy, swv, swh = M.stick_motion(self.ax, self.amax, self.map.fn, *self.tuning)
        dx = self.acc["x"].step(sdx)
        dy = self.acc["y"].step(sdy)
        wv = self.acc["w"].step(swv)
        wh = self.acc["h"].step(swh)
        wrote = False
        for code, v in ((ecodes.REL_X, dx), (ecodes.REL_Y, dy), (ecodes.REL_WHEEL, wv),
                        (ecodes.REL_HWHEEL, wh)):
            if v:
                self.mouse.write(ecodes.EV_REL, code, v)
                wrote = True
        if wrote:
            self.mouse.syn()
            self.pos = [M.clamp(self.pos[0] + dx), M.clamp(self.pos[1] + dy)]
        return any((sdx, sdy, swv, swh))

    def check_games(self):
        running = game_running()
        if running and self.map.mode == M.DESKTOP:
            self.auto_game = True
            self.emit(self.map.set_mode(M.GAME), quiet=True)
        elif not running and self.auto_game:
            self.auto_game = False
            self.emit(self.map.set_mode(M.DESKTOP), quiet=True)

    def load_settings(self):
        """Pick up pointer speed / deadzone from R36 Settings when the file changes."""
        try:
            mtime = os.stat(CONTROLS).st_mtime
            if mtime != self.settings_mtime:
                with open(CONTROLS) as f:
                    self.tuning = M.settings(json.load(f))
                self.settings_mtime = mtime
        except (OSError, ValueError, AttributeError):
            pass

    def run(self):
        last_check = last_input = 0.0
        moving = False
        while True:
            if not self.dev:
                self.attach()
                if not self.dev:
                    time.sleep(2)
                    continue
            now = time.monotonic()
            if moving:
                last_input = now
            # untouched for a while: look for games less often so the processor can rest
            every = 0.7 if now - last_input < 15 else 3.0
            if now - last_check >= every:
                last_check = now
                self.check_games()
                self.load_settings()
            fds = [self.dev.fd] + ([self.power.fd] if self.power else [])
            r, _, _ = select.select(fds, [], [], TICK if moving else every)
            for fd in r:
                dev = self.dev if fd == self.dev.fd else self.power
                try:
                    for ev in dev.read():
                        if ev.type == ecodes.EV_KEY:
                            last_input = now
                            if dev is self.power and ev.code != ecodes.KEY_POWER:
                                continue
                            if dev is self.dev and (self.keyboard_nav(ev) or self.taskbar_nav(ev)):
                                continue
                            self.emit(self.map.key(ev.code, ev.value))
                        elif ev.type == ecodes.EV_ABS and dev is self.dev and ev.code in self.ax:
                            self.ax[ev.code] = ev.value
                except OSError:          # device went away (driver re-attached)
                    self.emit(self.map.release_all())
                    set_fn(False)
                    self.dev = self.power = None
                    break
            moving = bool(self.dev) and self.move()


def main():
    set_fn(False)
    Pad().run()


if __name__ == "__main__":
    main()
