"""Pure logic of the self-test: no hardware access, fully unit-tested on the PC."""
from dataclasses import dataclass, field

# Linux input event codes (include/uapi/linux/input-event-codes.h)
KEY_VOLUMEDOWN, KEY_VOLUMEUP, KEY_POWER = 114, 115, 116
BTN_SOUTH, BTN_EAST, BTN_NORTH, BTN_WEST = 0x130, 0x131, 0x133, 0x134
BTN_TL, BTN_TR, BTN_TL2, BTN_TR2 = 0x136, 0x137, 0x138, 0x139
BTN_SELECT, BTN_START, BTN_MODE, BTN_THUMBL, BTN_THUMBR = 0x13A, 0x13B, 0x13C, 0x13D, 0x13E
BTN_DPAD_UP, BTN_DPAD_DOWN, BTN_DPAD_LEFT, BTN_DPAD_RIGHT = 0x220, 0x221, 0x222, 0x223
ABS_X, ABS_Y, ABS_RX, ABS_RY = 0x00, 0x01, 0x03, 0x04

CODE_NAMES = {
    KEY_VOLUMEDOWN: "KEY_VOLUMEDOWN", KEY_VOLUMEUP: "KEY_VOLUMEUP", KEY_POWER: "KEY_POWER",
    BTN_SOUTH: "BTN_SOUTH", BTN_EAST: "BTN_EAST", BTN_NORTH: "BTN_NORTH", BTN_WEST: "BTN_WEST",
    BTN_TL: "BTN_TL", BTN_TR: "BTN_TR", BTN_TL2: "BTN_TL2", BTN_TR2: "BTN_TR2",
    BTN_SELECT: "BTN_SELECT", BTN_START: "BTN_START", BTN_MODE: "BTN_MODE",
    BTN_THUMBL: "BTN_THUMBL", BTN_THUMBR: "BTN_THUMBR",
    BTN_DPAD_UP: "BTN_DPAD_UP", BTN_DPAD_DOWN: "BTN_DPAD_DOWN",
    BTN_DPAD_LEFT: "BTN_DPAD_LEFT", BTN_DPAD_RIGHT: "BTN_DPAD_RIGHT",
}
AXIS_NAMES = {ABS_X: "ABS_X", ABS_Y: "ABS_Y", ABS_RX: "ABS_RX", ABS_RY: "ABS_RY"}

# (what the user is asked to press, expected code) — order shown on screen
BUTTONS = [
    ("D-pad UP", BTN_DPAD_UP), ("D-pad DOWN", BTN_DPAD_DOWN),
    ("D-pad LEFT", BTN_DPAD_LEFT), ("D-pad RIGHT", BTN_DPAD_RIGHT),
    ("A", BTN_EAST), ("B", BTN_SOUTH), ("X", BTN_NORTH), ("Y", BTN_WEST),
    ("L1", BTN_TL), ("R1", BTN_TR), ("L2", BTN_TL2), ("R2", BTN_TR2),
    ("L3 (press left stick in)", BTN_THUMBL), ("R3 (press right stick in)", BTN_THUMBR),
    ("SELECT", BTN_SELECT), ("START", BTN_START), ("FN", BTN_MODE),
    ("VOLUME +", KEY_VOLUMEUP), ("VOLUME -", KEY_VOLUMEDOWN),
]

# (prompt, axis expected to move most, expected sign) — Linux convention: up = negative Y
STICK_DIRECTIONS = [
    ("Push the LEFT stick UP and hold it", ABS_Y, -1, "invert-absy"),
    ("Push the LEFT stick RIGHT and hold it", ABS_X, +1, "invert-absx"),
    ("Push the RIGHT stick UP and hold it", ABS_RY, -1, "invert-absry"),
    ("Push the RIGHT stick RIGHT and hold it", ABS_RX, +1, "invert-absrx"),
]


def code_name(code):
    return CODE_NAMES.get(code, f"code {code:#x}")


@dataclass
class Result:
    name: str
    status: str          # PASS, FAIL, SKIP, INFO
    detail: str = ""


def evaluate_button(expected, received):
    """received: key codes pressed (in order) while the prompt was shown.
    PASS if the expected button arrived; any other presses are listed."""
    if not received:
        return Result("", "FAIL", "no press detected (timeout)")
    if expected in received:
        before = received[:received.index(expected)]
        note = f" (first also got {', '.join(code_name(c) for c in before)})" if before else ""
        return Result("", "PASS", code_name(expected) + note)
    return Result("", "FAIL", f"got {', '.join(code_name(c) for c in received[:4])}, expected {code_name(expected)}")


def evaluate_direction(samples, centers, expected_axis, expected_sign, fix_hint, min_travel=0.25, ranges=None):
    """samples: {axis: [values]} recorded while the user held the stick.
    centers: {axis: resting value}. ranges: {axis: (min, max)} from absinfo.
    The axis with the largest deviation from its center (relative to its range)
    must be expected_axis, moving in expected_sign direction."""
    best_axis, best_dev, best_rel = None, 0, 0.0
    for axis, vals in samples.items():
        if not vals or axis not in centers:
            continue
        c = centers[axis]
        dev = max(vals, key=lambda v: abs(v - c)) - c
        span = 1.0
        if ranges and axis in ranges:
            lo, hi = ranges[axis]
            span = max(1.0, (hi - lo) / 2.0)
        rel = abs(dev) / span
        if rel > best_rel:
            best_axis, best_dev, best_rel = axis, dev, rel
    if best_axis is None or best_rel < min_travel:
        return Result("", "FAIL", "stick movement not detected")
    name = AXIS_NAMES.get(best_axis, hex(best_axis))
    sign = 1 if best_dev > 0 else -1
    if best_axis != expected_axis:
        return Result("", "FAIL", f"moved {name} instead of {AXIS_NAMES[expected_axis]}")
    if sign != expected_sign:
        return Result("", "FAIL", f"{name} direction reversed -> add '{fix_hint};' to the joypad node")
    return Result("", "PASS", f"{name} {'+' if sign > 0 else '-'}{best_rel:.0%} of range")


def stick_summary(samples, centers, ranges):
    """Min/max seen while circling, plus how much of the declared range was reached."""
    out = {}
    for axis, vals in samples.items():
        if not vals:
            continue
        lo, hi = min(vals), max(vals)
        rlo, rhi = ranges.get(axis, (lo, hi))
        cover = (hi - lo) / max(1, rhi - rlo)
        out[axis] = {"min": lo, "max": hi, "center": centers.get(axis), "coverage": cover}
    return out


def drift(samples, centers, ranges):
    """Largest deviation from center while the sticks are released, as fraction of half-range."""
    worst = 0.0
    for axis, vals in samples.items():
        if not vals or axis not in centers:
            continue
        lo, hi = ranges.get(axis, (-1, 1))
        half = max(1.0, (hi - lo) / 2.0)
        worst = max(worst, max(abs(v - centers[axis]) for v in vals) / half)
    return worst


@dataclass
class Report:
    header: dict = field(default_factory=dict)
    results: list = field(default_factory=list)
    attachments: dict = field(default_factory=dict)

    def add(self, name, result):
        result.name = name
        self.results.append(result)
        return result

    def counts(self):
        c = {"PASS": 0, "FAIL": 0, "SKIP": 0, "INFO": 0}
        for r in self.results:
            c[r.status] = c.get(r.status, 0) + 1
        return c

    def render(self):
        lines = ["R36 Ultra bring-up self-test report", "=" * 40]
        for k, v in self.header.items():
            lines.append(f"{k}: {v}")
        c = self.counts()
        lines += ["", f"SUMMARY: {c['PASS']} pass, {c['FAIL']} fail, {c['SKIP']} skipped", ""]
        for r in self.results:
            lines.append(f"[{r.status:4}] {r.name}: {r.detail}")
        for title, text in self.attachments.items():
            lines += ["", f"----- {title} -----", text.rstrip()]
        return "\n".join(lines) + "\n"


def analyse_mux(table, phases=("left-up", "left-right", "right-up", "right-right")):
    """For each stick phase, find the (pin combination, ADC channel) whose reading
    moved most compared with 'centre'. Returns [(phase, text)]."""
    out = []
    centre = table.get("centre", {})
    for ph in phases:
        rows = table.get(ph)
        if not rows:
            continue
        best = None
        for combo, vals in rows.items():
            for ch, v in vals.items():
                c = centre.get(combo, {}).get(ch)
                if v is None or c is None:
                    continue
                d = v - c
                if best is None or abs(d) > abs(best[0]):
                    best = (d, combo, ch, c, v)
        if best:
            d, combo, ch, c, v = best
            out.append((ph, f"biggest change on ch{ch} with pins {combo}: {c} -> {v} ({d:+d})"))
    return out
