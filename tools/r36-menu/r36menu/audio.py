"""Sound and screen-brightness helpers shared by the menu and r36-hotkeyd.

The RK817 codec has one playback path switch, 'Playback Mux' (HP or SPK):
mainline Linux does not flip it when headphones are plugged in, so
r36-hotkeyd does that, following the user's choice (auto / speaker /
headphones) stored in /var/lib/r36/audio-output.
"""
import os
import re

from r36selftest import hw

MODE_FILE = "/var/lib/r36/audio-output"
MODES = ("auto", "speaker", "headphones")
CARD = "0"


def get_mode():
    m = hw.read(MODE_FILE, "auto")
    return m if m in MODES else "auto"


def set_mode(mode):
    os.makedirs(os.path.dirname(MODE_FILE), exist_ok=True)
    with open(MODE_FILE, "w") as f:
        f.write(mode + "\n")


def route_for(mode, jack_in):
    if mode == "speaker":
        return "SPK"
    if mode == "headphones":
        return "HP"
    return "HP" if jack_in else "SPK"


def set_route(route):
    return hw.run(["amixer", "-q", "-c", CARD, "cset", "name=Playback Mux", route])


def parse_percent(out):
    m = re.search(r"\[(\d+)%\]", out)
    return int(m.group(1)) if m else None


def get_volume():
    return parse_percent(hw.run(["amixer", "-c", CARD, "sget", "Master"]))


def change_volume(step):
    arg = f"{abs(step)}%{'+' if step > 0 else '-'}"
    return parse_percent(hw.run(["amixer", "-c", CARD, "sset", "Master", arg, "unmute"]))


def set_volume(pct):
    return parse_percent(hw.run(["amixer", "-c", CARD, "sset", "Master", f"{int(pct)}%", "unmute"]))


def save_mixer():
    hw.run(["alsactl", "store"])


def brightness():
    bl = hw.backlight()
    if not bl:
        return None, None
    cur = int(hw.read(f"{bl}/brightness", "0") or 0)
    mx = int(hw.read(f"{bl}/max_brightness", "255") or 255)
    return cur, mx


def change_brightness(step_frac):
    bl = hw.backlight()
    if not bl:
        return None
    cur, mx = brightness()
    new = max(max(1, mx // 20), min(mx, cur + int(mx * step_frac)))
    with open(f"{bl}/brightness", "w") as f:
        f.write(str(new))
    return round(100 * new / mx)
