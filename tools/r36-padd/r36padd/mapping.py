"""Pure mapping logic for r36-padd (no hardware access; unit-tested on the PC).

Desktop mode (the gamepad is grabbed, so apps see only the virtual mouse
and keyboard below):

  Left stick ...... mouse pointer          Right stick ... scroll
  A ............... left click             X ............. right click
  B ............... Escape (back)          Y ............. on-screen keyboard on/off
  D-pad ........... arrow keys             START ......... Enter
  SELECT .......... main menu              L3 ............ middle click
  L1 / R1 ......... previous / next window L2 / R2 ....... Shift+Tab / Tab
  R3 .............. hold Ctrl
  FN + START ...... close window           FN + D-pad up/down .. brightness
  FN + L1 / R1 .... Page Up / Page Down    FN + X ........ R36 Settings
  POWER ........... log out / restart / power off menu
  FN + SELECT ..... game mode on/off (games get the real gamepad)
"""
# Linux input codes (include/uapi/linux/input-event-codes.h)
BTN_SOUTH, BTN_EAST, BTN_NORTH, BTN_WEST = 0x130, 0x131, 0x133, 0x134
BTN_TL, BTN_TR, BTN_TL2, BTN_TR2 = 0x136, 0x137, 0x138, 0x139
BTN_SELECT, BTN_START, BTN_MODE, BTN_THUMBL, BTN_THUMBR = 0x13A, 0x13B, 0x13C, 0x13D, 0x13E
BTN_DPAD_UP, BTN_DPAD_DOWN, BTN_DPAD_LEFT, BTN_DPAD_RIGHT = 0x220, 0x221, 0x222, 0x223
BTN_LEFT, BTN_RIGHT, BTN_MIDDLE = 0x110, 0x111, 0x112
KEY_ESC, KEY_TAB, KEY_ENTER, KEY_LEFTCTRL, KEY_LEFTSHIFT, KEY_LEFTALT = 1, 15, 28, 29, 42, 56
KEY_F1, KEY_F4, KEY_POWER = 59, 62, 116
KEY_UP, KEY_LEFT, KEY_RIGHT, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN = 103, 105, 106, 108, 104, 109
ABS_X, ABS_Y, ABS_RX, ABS_RY = 0, 1, 3, 4

DESKTOP, GAME = "desktop", "game"

# plain button -> one key or mouse button (held while the button is held)
HOLD = {
    BTN_EAST: BTN_LEFT,         # A
    BTN_NORTH: BTN_RIGHT,       # X
    BTN_THUMBL: BTN_MIDDLE,     # L3
    BTN_SOUTH: KEY_ESC,         # B
    BTN_START: KEY_ENTER,
    BTN_DPAD_UP: KEY_UP, BTN_DPAD_DOWN: KEY_DOWN,
    BTN_DPAD_LEFT: KEY_LEFT, BTN_DPAD_RIGHT: KEY_RIGHT,
    BTN_TR2: KEY_TAB,
    BTN_THUMBR: KEY_LEFTCTRL,
}
# while the on-screen keyboard is open the D-pad jumps the pointer one key (px)
KEYBOARD_STEP = {BTN_DPAD_UP: (0, -50), BTN_DPAD_DOWN: (0, 50),
                 BTN_DPAD_LEFT: (-48, 0), BTN_DPAD_RIGHT: (48, 0)}
KEYBOARD_FIRST_KEY = (95, 499)   # screen position of "Q" on the keyboard at the bottom
SCREEN = 720
BAR_TOP, BAR_Y = 674, 697        # the 46 px taskbar at the bottom of the screen and its middle


def bar_stop(x, step):
    """Next taskbar stop from pointer x in direction step (-1 / +1). Stops sit
    every 40 px from 20 to 700: the menu and quick-launch icons, the window
    buttons and the tray icons on the right."""
    k = round((x - 20) / 40) + step
    return 20 + 40 * max(0, min(17, k))


def clamp(v):
    return max(0, min(SCREEN - 1, v))
# plain button -> key combination tapped once on press
TAP = {
    BTN_SELECT: (KEY_LEFTALT, KEY_F1),                 # LXQt main menu
    BTN_TL: (KEY_LEFTALT, KEY_LEFTSHIFT, KEY_TAB),     # previous window
    BTN_TR: (KEY_LEFTALT, KEY_TAB),                    # next window
    BTN_TL2: (KEY_LEFTSHIFT, KEY_TAB),
}
# FN + button -> action
FN_TAP = {
    BTN_START: (KEY_LEFTALT, KEY_F4),                  # close window
    BTN_TL: (KEY_PAGEUP,),
    BTN_TR: (KEY_PAGEDOWN,),
}
# button -> program started on press (desktop mode)
RUN = {BTN_WEST: "keyboard", KEY_POWER: "leave"}       # Y, POWER key
FN_RUN = {BTN_NORTH: "settings"}                        # FN + X
FN_ACTION = {
    BTN_DPAD_UP: ("brightness", +1),
    BTN_DPAD_DOWN: ("brightness", -1),
    BTN_SELECT: ("toggle_mode", None),
}

VIRTUAL_KEYS = sorted({v for v in HOLD.values()} | {k for t in TAP.values() for k in t}
                      | {k for t in FN_TAP.values() for k in t})


class Mapper:
    """Feed gamepad key events in; get a list of output actions back:
       ("key", code, value)  value 1 = press, 0 = release (mouse buttons too)
       ("brightness", step) / ("mode", new_mode) / ("run", name) / ("fn", held)
    """

    def __init__(self):
        self.mode = DESKTOP
        self.fn = False
        self.down = {}            # pad button -> virtual code it is holding

    def release_all(self):
        out = [("key", v, 0) for v in self.down.values() if v is not None]
        self.down.clear()
        return out

    def set_mode(self, mode):
        if mode == self.mode:
            return []
        out = self.release_all()
        self.mode = mode
        return out + [("mode", mode)]

    def key(self, code, value):
        if value == 2:            # autorepeat: ignore, we hold keys ourselves
            return []
        if code == BTN_MODE:
            self.fn = value == 1
            return [("fn", self.fn)]
        if value == 1 and self.fn and code in FN_ACTION:
            act, arg = FN_ACTION[code]
            if act == "toggle_mode":
                return self.set_mode(GAME if self.mode == DESKTOP else DESKTOP)
            if self.mode == DESKTOP:
                return [("brightness", arg)]
            return []
        if self.mode != DESKTOP:
            return []
        if value == 1:
            if self.fn and code in FN_RUN:
                self.down[code] = None
                return [("run", FN_RUN[code])]
            if code in RUN:
                self.down[code] = None
                return [("run", RUN[code])]
            if self.fn and code in FN_TAP:
                self.down[code] = None
                return tap(FN_TAP[code])
            if code in HOLD:
                self.down[code] = HOLD[code]
                return [("key", HOLD[code], 1)]
            if code in TAP:
                self.down[code] = None
                return tap(TAP[code])
            return []
        # release
        held = self.down.pop(code, None)
        return [("key", held, 0)] if held is not None else []


def tap(keys):
    return [("key", k, 1) for k in keys] + [("key", k, 0) for k in reversed(keys)]


TOP = 8.0   # pointer px per 10 ms at full push (16 felt too fast on the handheld)


def stick_speed(value, maximum, deadzone=0.12, top=TOP):
    """Stick position -> pointer speed in pixels per 10 ms tick (signed).
    Squared curve: small pushes give fine control, full push is fast."""
    if maximum <= 0:
        return 0.0
    x = max(-1.0, min(1.0, value / maximum))
    mag = abs(x)
    if mag < deadzone:
        return 0.0
    m = (mag - deadzone) / (1 - deadzone)
    return (1 if x > 0 else -1) * top * m * m


def settings(cfg):
    """controls.json from R36 Settings -> (pointer top speed, deadzone), clamped to sane values."""
    def num(key, default, lo, hi):
        try:
            return max(lo, min(hi, float(cfg.get(key, default))))
        except (TypeError, ValueError):
            return default
    return TOP * num("pointer_speed", 50, 10, 100) / 50, num("deadzone", 12, 0, 50) / 100


def stick_motion(ax, maximum, fn=False, top=TOP, deadzone=0.12):
    """Both sticks -> (pointer dx, pointer dy, wheel vertical, wheel horizontal),
    speeds per 10 ms tick. Either stick moves the pointer (the left stick gives
    no signal on some units, so the right stick must work on its own).
    While FN is held the sticks scroll instead."""
    lx, ly = (stick_speed(ax.get(ABS_X, 0), maximum, deadzone, top),
              stick_speed(ax.get(ABS_Y, 0), maximum, deadzone, top))
    rx, ry = (stick_speed(ax.get(ABS_RX, 0), maximum, deadzone, top),
              stick_speed(ax.get(ABS_RY, 0), maximum, deadzone, top))
    if fn:
        sx = (ax.get(ABS_X, 0) + ax.get(ABS_RX, 0))
        sy = (ax.get(ABS_Y, 0) + ax.get(ABS_RY, 0))
        sx = max(-maximum, min(maximum, sx))
        sy = max(-maximum, min(maximum, sy))
        return (0.0, 0.0, -stick_speed(sy, maximum, deadzone, 0.25), stick_speed(sx, maximum, deadzone, 0.25))
    dx = max(-top, min(top, lx + rx))
    dy = max(-top, min(top, ly + ry))
    return (dx, dy, 0.0, 0.0)


class Accumulator:
    """Turns fractional per-tick movement into whole steps."""

    def __init__(self):
        self.rest = 0.0

    def step(self, amount):
        self.rest += amount
        whole = int(self.rest)
        self.rest -= whole
        return whole


# --- SDL2 game controller mapping (so SDL games know which button is which) ---
# SDL numbers buttons in key-code order from BTN_JOYSTICK upward, and axes in
# ABS order: for this gamepad b0=B(south) b1=A(east) b2=X(north) b3=Y(west)
# b4=L1 b5=R1 b6=L2 b7=R2 b8=SELECT b9=START b10=FN b11=L3 b12=R3
# b13..b16 = D-pad up/down/left/right; a0..a3 = left X/Y, right X/Y.
# shortcut: games get the right stick as the left stick too (the left one sends random
# values on the tested unit); use leftx:a0,lefty:a1 again once it is fixed
SDL_BINDINGS = ("a:b0,b:b1,x:b3,y:b2,back:b8,start:b9,guide:b10,leftshoulder:b4,"
                "rightshoulder:b5,lefttrigger:b6,righttrigger:b7,leftstick:b11,rightstick:b12,"
                "dpup:b13,dpdown:b14,dpleft:b15,dpright:b16,leftx:a2,lefty:a3,rightx:a2,righty:a3,"
                "platform:Linux,")


def sdl_guid(bustype, vendor, product, version, name):
    """SDL 2.24+ joystick GUID with the name checksum left as 0 (SDL then
    matches it against any checksum)."""
    def le16(v):
        return bytes((v & 0xFF, (v >> 8) & 0xFF))
    if vendor and product:
        raw = (le16(bustype) + le16(0) + le16(vendor) + le16(0) + le16(product) + le16(0)
               + le16(version) + bytes(2))
    else:
        raw = le16(bustype) + le16(0) + name.encode()[:12].ljust(12, b"\0")
    return raw.hex()


def sdl_mapping(guid, name="R36 Ultra Gamepad"):
    return f"{guid},{name},{SDL_BINDINGS}"
