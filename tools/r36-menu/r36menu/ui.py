"""Controller-driven text interface on tty1 (45 x 22 characters).

Only the built-in controls are needed: D-pad (or left stick) to move,
A to choose, B to go back. Nothing here writes to any storage device.
"""
import select
import time

from r36selftest import core, hw
from r36selftest.hw import ESC

from . import kb

try:
    from evdev import ecodes
except ImportError:  # PC without python3-evdev (unit tests)
    ecodes = None

UP, DOWN, LEFT, RIGHT = core.BTN_DPAD_UP, core.BTN_DPAD_DOWN, core.BTN_DPAD_LEFT, core.BTN_DPAD_RIGHT
A, B, X, Y = core.BTN_EAST, core.BTN_SOUTH, core.BTN_NORTH, core.BTN_WEST
START, SELECT, FN = core.BTN_START, core.BTN_SELECT, core.BTN_MODE
L1, R1 = core.BTN_TL, core.BTN_TR
POWER = core.KEY_POWER
NAV = {UP, DOWN, LEFT, RIGHT, A, B, X, Y, START, SELECT, L1, R1, POWER}
REPEATABLE = {UP, DOWN, LEFT, RIGHT}

COLS, ROWS = 45, 22
BODY_TOP, BODY_ROWS = 3, 17          # rows 3..19 hold list items / text


def clip(s, n=COLS - 2):
    s = str(s)
    return s if len(s) <= n else s[: n - 1] + "~"


class UI:
    def __init__(self):
        self.scr = hw.Screen()
        self.inp = hw.Inputs()
        self.held = None              # (code, next_repeat_time)
        self.stick = {}               # axis -> -1/0/+1 (left stick used as D-pad)
        self.status = ""              # shown in the title bar's right side

    # --- input ----------------------------------------------------------
    def _stick_key(self, ev):
        pad = self.inp.pad
        if ecodes is None or pad is None or ev.code not in (core.ABS_X, core.ABS_Y):
            return None
        try:
            ai = pad.absinfo(ev.code)
            half = (ai.max - ai.min) / 2 or 1
            centre = (ai.max + ai.min) / 2
        except OSError:
            return None
        pos = (ev.value - centre) / half
        state = -1 if pos < -0.6 else (1 if pos > 0.6 else 0)
        if abs(pos) < 0.35:
            state = 0
        elif state == 0:
            state = self.stick.get(ev.code, 0)          # hysteresis
        prev = self.stick.get(ev.code, 0)
        self.stick[ev.code] = state
        if state == prev:
            return None
        if state == 0:
            if self.held and self.held[0] in ((UP, DOWN) if ev.code == core.ABS_Y else (LEFT, RIGHT)):
                self.held = None
            return None
        if ev.code == core.ABS_Y:
            return UP if state < 0 else DOWN
        return LEFT if state < 0 else RIGHT

    def key(self, timeout=None):
        """Next button press (with auto-repeat for the D-pad), or None on timeout."""
        end = None if timeout is None else time.monotonic() + timeout
        fds = {d.fd: d for d in self.inp.devices}
        while True:
            now = time.monotonic()
            if self.held and now >= self.held[1]:
                self.held = (self.held[0], now + 0.11)
                return self.held[0]
            waits = []
            if end is not None:
                if now >= end:
                    return None
                waits.append(end - now)
            if self.held:
                waits.append(self.held[1] - now)
            wait = max(0.0, min(waits)) if waits else None
            if not fds:
                time.sleep(wait if wait is not None else 1)
                continue
            r, _, _ = select.select(list(fds), [], [], wait)
            for fd in r:
                try:
                    events = list(fds[fd].read())
                except OSError:
                    fds.pop(fd, None)
                    continue
                for ev in events:
                    if ecodes and ev.type == ecodes.EV_ABS and fds.get(fd) is self.inp.pad:
                        k = self._stick_key(ev)
                        if k is not None:
                            self.held = (k, time.monotonic() + 0.45)
                            return k
                    elif ecodes and ev.type == ecodes.EV_KEY and ev.code in NAV:
                        if ev.value == 1:
                            if ev.code in REPEATABLE:
                                self.held = (ev.code, time.monotonic() + 0.45)
                            return ev.code
                        if ev.value == 0 and self.held and self.held[0] == ev.code:
                            self.held = None

    def flush(self):
        self.held = None
        self.inp.flush()

    # --- drawing --------------------------------------------------------
    def draw(self, title, lines=(), footer="", highlight=None):
        status = self.status[:16]
        head = f" {clip(title, 42 - len(status))}"
        head = f"{head:<{44 - len(status)}}{status} "
        out = [f"{ESC}0m{ESC}2J{ESC}H{ESC}?25l", f"{ESC}1;37;44m{head[:COLS]:<{COLS}}{ESC}0m\n\n"]
        for i, ln in enumerate(list(lines)[:BODY_ROWS]):
            if i == highlight:
                out.append(f"{ESC}1;30;43m {clip(ln, 43):<43} {ESC}0m\n")
            else:
                out.append(f" {clip(ln, 43)}\n")
        if footer:
            out.append(f"{ESC}21;1H{ESC}1;33m {clip(footer, 43)}{ESC}0m")
        self.scr.write("".join(out))

    def menu(self, title, items, footer="A = choose    B = back", index=0, header=(), timeout=None):
        """Scrolling list. Returns the chosen index, None for B, or 'timeout'."""
        if not items:
            return None
        index = max(0, min(index, len(items) - 1))
        header = list(header)
        rows = BODY_ROWS - len(header) - (1 if header else 0)
        top = 0
        self.flush()
        while True:
            if index < top:
                top = index
            elif index >= top + rows:
                top = index - rows + 1
            view = items[top: top + rows]
            lines = header + ([""] if header else []) + [
                ("> " if top + i == index else "  ") + str(it) for i, it in enumerate(view)]
            hl = (len(header) + (1 if header else 0)) + (index - top)
            more = ""
            if top > 0 or top + rows < len(items):
                more = f"  [{index + 1}/{len(items)}]"
            self.draw(title, lines, footer + more, highlight=hl)
            k = self.key(timeout)
            if k is None:
                return "timeout"
            if k == UP:
                index = (index - 1) % len(items)
            elif k == DOWN:
                index = (index + 1) % len(items)
            elif k == L1:
                index = max(0, index - rows)
            elif k == R1:
                index = min(len(items) - 1, index + rows)
            elif k in (A, START):
                return index
            elif k == B:
                return None

    def message(self, title, lines, footer="A / B = OK", wait=True):
        self.draw(title, lines, footer)
        if wait:
            self.flush()
            while self.key() not in (A, B, START):
                pass

    def confirm(self, title, lines, yes="A = yes", no="B = no"):
        self.draw(title, lines, f"{yes}    {no}")
        self.flush()
        while True:
            k = self.key()
            if k == A:
                return True
            if k == B:
                return False

    def text_input(self, title, prompt, initial="", secret=False):
        """On-screen keyboard. Returns the text, or None if cancelled."""
        board = kb.Keyboard(initial)
        show = not secret
        self.flush()
        while True:
            shown = board.text if show else "*" * len(board.text)
            out = [prompt, "", f"[{shown[-38:]}_]", ""]
            for r, row in enumerate(board.rows()):
                cells = []
                for c, ch in enumerate(row):
                    cell = f" {ch} " if ch != " " else "   "
                    if r == board.row and c == board.col:
                        cell = f"{ESC}1;30;43m{cell}{ESC}0m"
                    cells.append(cell)
                out.append("".join(cells))
                out.append("")
            sp = []
            for c, name in enumerate(kb.SPECIAL):
                cell = f" {name} "
                if board.row == len(kb.LOWER) and c == board.col:
                    cell = f"{ESC}1;30;43m{cell}{ESC}0m"
                sp.append(cell)
            out.append(" ".join(sp))
            mode = "SYMBOLS" if board.symbols else ("UPPER" if board.upper else "lower")
            self.draw(title, out, f"A type B del X {mode[:5]} Y sym START ok")
            k = self.key()
            if k == UP:
                board.move(-1, 0)
            elif k == DOWN:
                board.move(1, 0)
            elif k == LEFT:
                board.move(0, -1)
            elif k == RIGHT:
                board.move(0, 1)
            elif k == A:
                if board.press() == "done":
                    return board.text
            elif k == B:
                board.backspace()
            elif k == X:
                board.toggle_upper()
            elif k == Y:
                board.toggle_symbols()
            elif k == L1:
                show = not show
            elif k == START:
                return board.text
            elif k == SELECT:
                return None
