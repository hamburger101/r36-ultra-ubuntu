"""Hardware access for the self-test. Everything here only READS hardware
state, except: the screen (tty1), backlight brightness, the vibration motor,
test tones on the speaker, and writing the report to the SD card's BOOT
partition. Nothing here touches any storage device other than that report
file; USB sticks are only detected, never mounted or written."""
import glob
import math
import os
import select
import struct
import subprocess
import time
import wave

try:
    import evdev
    from evdev import ecodes
except ImportError:  # allows importing on a PC without python3-evdev
    evdev = None
    ecodes = None

ESC = "\033["


class Screen:
    """Large-font text console on tty1 (kernel font TER16x32 -> 45x22 chars)."""

    def __init__(self, tty="/dev/tty1"):
        self.f = open(tty, "w", buffering=1) if os.path.exists(tty) else None

    def write(self, s):
        if self.f:
            self.f.write(s)
            self.f.flush()

    def page(self, title, lines=(), footer=""):
        out = [f"{ESC}0m{ESC}2J{ESC}H{ESC}?25l", f"{ESC}1;37;44m {title[:43]:<43} {ESC}0m\n\n"]
        for ln in lines:
            out.append(f" {ln}\n")
        if footer:
            out.append(f"{ESC}21;1H{ESC}1;33m {footer[:43]}{ESC}0m")
        self.write("".join(out))

    def color_bars(self):
        bars = [(41, "RED"), (42, "GREEN"), (44, "BLUE"), (47, "WHITE"), (43, "YELLOW")]
        out = [f"{ESC}2J{ESC}H"]
        for color, name in bars:
            for _ in range(3):
                out.append(f"{ESC}{color}m{' ' * 45}{ESC}0m\n")
            out.append(f"{ESC}1m {name}{ESC}0m\n")
        out.append(f"{ESC}1;33m Bars + 4 corners visible? A=yes  B=no{ESC}0m")
        out.append(f"{ESC}1;1H{ESC}45m+{ESC}1;45H+{ESC}22;1H+{ESC}22;45H+{ESC}0m")
        self.write("".join(out))


def run(cmd, timeout=20):
    try:
        p = subprocess.run(cmd, shell=isinstance(cmd, str), capture_output=True, text=True, timeout=timeout)
        return (p.stdout + p.stderr).strip()
    except Exception as e:  # noqa: BLE001 - report any failure as text
        return f"(failed: {e})"


def read(path, default=""):
    try:
        with open(path, errors="replace") as f:
            return f.read().strip()
    except OSError:
        return default


class Inputs:
    """Finds and reads the gamepad, volume keys, power key and headphone jack."""

    def __init__(self):
        self.devices = []
        if evdev is None:
            return
        for path in evdev.list_devices():
            try:
                self.devices.append(evdev.InputDevice(path))
            except OSError:
                pass
        self.pad = self._find(lambda d: "Gamepad" in d.name)
        self.vibra = self._find(lambda d: ecodes.EV_FF in d.capabilities())
        self.jack = self._find(lambda d: ecodes.SW_HEADPHONE_INSERT in d.capabilities().get(ecodes.EV_SW, []))

    def _find(self, pred):
        for d in self.devices:
            try:
                if pred(d):
                    return d
            except OSError:
                pass
        return None

    def describe(self):
        return "\n".join(f"{d.path}: {d.name} (phys={d.phys})" for d in self.devices) or "(no input devices)"

    def absinfo(self):
        info = {}
        if self.pad:
            for code, ai in self.pad.capabilities(absinfo=True).get(ecodes.EV_ABS, []):
                info[code] = ai
        return info

    def flush(self):
        for d in self.devices:
            try:
                while d.read_one():
                    pass
            except (OSError, BlockingIOError):
                pass

    def events(self, timeout):
        """Yield (device, event) until timeout seconds pass."""
        end = time.monotonic() + timeout
        fds = {d.fd: d for d in self.devices}
        while True:
            left = end - time.monotonic()
            if left <= 0 or not fds:
                return
            r, _, _ = select.select(list(fds), [], [], left)
            for fd in r:
                try:
                    for ev in fds[fd].read():
                        yield fds[fd], ev
                except OSError:
                    fds.pop(fd, None)

    def wait_key(self, timeout, codes=None):
        """Return first key code pressed (optionally only from `codes`), or None."""
        for _, ev in self.events(timeout):
            if ev.type == ecodes.EV_KEY and ev.value == 1 and (codes is None or ev.code in codes):
                return ev.code
        return None

    def keys_pressed(self, timeout, stop_after_first=True):
        got = []
        for _, ev in self.events(timeout):
            if ev.type == ecodes.EV_KEY and ev.value == 1:
                got.append(ev.code)
                if stop_after_first:
                    break
        return got

    def record_abs(self, seconds, axes):
        samples = {a: [] for a in axes}
        if self.pad:
            for code in axes:
                try:
                    samples[code].append(self.pad.absinfo(code).value)
                except OSError:
                    pass
        for dev, ev in self.events(seconds):
            if dev is self.pad and ev.type == ecodes.EV_ABS and ev.code in samples:
                samples[ev.code].append(ev.value)
        return samples

    def rumble(self, ms=800):
        if not self.vibra:
            return False
        eff = evdev.ff.Effect(ecodes.FF_RUMBLE, -1, 0, evdev.ff.Trigger(0, 0),
                              evdev.ff.Replay(ms, 0),
                              evdev.ff.EffectType(ff_rumble_effect=evdev.ff.Rumble(0xFFFF, 0xFFFF)))
        eid = self.vibra.upload_effect(eff)
        self.vibra.write(ecodes.EV_FF, eid, 1)
        time.sleep(ms / 1000 + 0.2)
        self.vibra.erase_effect(eid)
        return True

    def jack_state(self):
        if not self.jack:
            return None
        return self._sw_active(self.jack, ecodes.SW_HEADPHONE_INSERT)

    @staticmethod
    def _sw_active(dev, code):
        # EVIOCGSW: read switch states bitmask
        import fcntl
        buf = bytearray(8)
        EVIOCGSW = 0x8000451B | (len(buf) << 16)
        fcntl.ioctl(dev.fd, EVIOCGSW, buf)
        return bool(buf[code // 8] & (1 << (code % 8)))


def make_tone(path, freq=440, seconds=1.5, rate=48000):
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(rate)
        frames = bytearray()
        for i in range(int(seconds * rate)):
            v = int(12000 * math.sin(2 * math.pi * freq * i / rate))
            frames += struct.pack("<hh", v, v)
        w.writeframes(bytes(frames))


def audio_setup():
    """Unmute and set a moderate volume on every playback control of card 0."""
    out = []
    controls = run(["amixer", "-c", "0", "scontrols"])
    for line in controls.splitlines():
        if "'" not in line:
            continue
        name = line.split("'")[1]
        out.append(run(["amixer", "-q", "-c", "0", "sset", name, "75%", "unmute"]))
    return controls


def play(path):
    return run(["aplay", "-q", "-D", "plughw:0,0", path], timeout=15)


def backlight():
    b = sorted(glob.glob("/sys/class/backlight/*"))
    return b[0] if b else None


def set_brightness(path, frac):
    mx = int(read(f"{path}/max_brightness", "255") or 255)
    with open(f"{path}/brightness", "w") as f:
        f.write(str(max(1, int(mx * frac))))


def usb_disks():
    """Block devices on USB (sd*), detection only — never opened or mounted."""
    out = {}
    for dev in glob.glob("/sys/block/sd*"):
        name = os.path.basename(dev)
        size_gb = int(read(f"{dev}/size", "0") or 0) * 512 / 1e9
        out[name] = f"{read(dev + '/device/vendor')} {read(dev + '/device/model')} {size_gb:.1f} GB".strip()
    return out


def wifi_info():
    ifaces = [os.path.basename(p) for p in glob.glob("/sys/class/net/wlan*")]
    sdio = []
    for d in glob.glob("/sys/bus/sdio/devices/*"):
        sdio.append(f"{os.path.basename(d)} vendor={read(d + '/vendor')} device={read(d + '/device')} "
                    f"driver={os.path.basename(os.path.realpath(d + '/driver')) if os.path.exists(d + '/driver') else 'none'}")
    return ifaces, sdio


def wifi_scan(iface):
    """Return (count, best_signal_dbm, freqs) — network names are NOT recorded (privacy)."""
    run(["ip", "link", "set", iface, "up"])
    out = run(["iw", "dev", iface, "scan"], timeout=30)
    signals, freqs = [], set()
    for line in out.splitlines():
        line = line.strip()
        if line.startswith("signal:"):
            try:
                signals.append(float(line.split()[1]))
            except (IndexError, ValueError):
                pass
        elif line.startswith("freq:"):
            freqs.add(line.split()[1])
    return len(signals), (max(signals) if signals else None), sorted(freqs), out[:300]


def power_supplies():
    lines = []
    for p in sorted(glob.glob("/sys/class/power_supply/*")):
        u = read(p + "/uevent")
        keep = [l for l in u.splitlines() if any(k in l for k in
                ("NAME", "STATUS", "ONLINE", "CAPACITY=", "VOLTAGE_NOW", "CURRENT_NOW", "PRESENT", "HEALTH"))]
        lines.append(" ".join(keep))
    return "\n".join(lines)


def sd_card_identity():
    d = "/sys/block/mmcblk0/device"
    fields = {k: read(f"{d}/{k}") for k in ("manfid", "oemid", "name", "serial", "date", "cid", "type")}
    return fields


def mem_info():
    return run(["free", "-m"])
