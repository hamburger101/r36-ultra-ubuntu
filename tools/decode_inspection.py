#!/usr/bin/env python3
"""Decode a report made by tools/inspect-stock.sh (runs on the PC / in WSL).

* Extracts every base64 DTB block to <outdir>/*.dtb (decompile with dtc).
* Decodes the raw input-event capture (24-byte struct input_event, 64-bit)
  into a per-device list of keys pressed and min/max of every axis.

Usage: python3 -I decode_inspection.py <report.txt> <outdir>
"""
import base64
import collections
import os
import re
import struct
import sys

EV_KEY, EV_ABS = 0x01, 0x03
KEY_NAMES = {
    0x72: "KEY_VOLUMEDOWN", 0x73: "KEY_VOLUMEUP", 0x74: "KEY_POWER",
    0x130: "BTN_SOUTH", 0x131: "BTN_EAST", 0x133: "BTN_NORTH", 0x134: "BTN_WEST",
    0x136: "BTN_TL", 0x137: "BTN_TR", 0x138: "BTN_TL2", 0x139: "BTN_TR2",
    0x13a: "BTN_SELECT", 0x13b: "BTN_START", 0x13c: "BTN_MODE",
    0x13d: "BTN_THUMBL", 0x13e: "BTN_THUMBR",
    0x220: "BTN_DPAD_UP", 0x221: "BTN_DPAD_DOWN", 0x222: "BTN_DPAD_LEFT", 0x223: "BTN_DPAD_RIGHT",
    0x2c0: "BTN_TRIGGER_HAPPY1", 0x2c1: "BTN_TRIGGER_HAPPY2", 0x2c2: "BTN_TRIGGER_HAPPY3",
    0x2c3: "BTN_TRIGGER_HAPPY4", 0x2c4: "BTN_TRIGGER_HAPPY5", 0x2c5: "BTN_TRIGGER_HAPPY6",
}
ABS_NAMES = {0x00: "ABS_X", 0x01: "ABS_Y", 0x02: "ABS_Z", 0x03: "ABS_RX", 0x04: "ABS_RY",
             0x05: "ABS_RZ", 0x10: "ABS_HAT0X", 0x11: "ABS_HAT0Y"}


def extract_dtbs(text, outdir):
    found = []
    for m in re.finditer(r"=== BEGIN-DTB (\S+)[^\n]*\n(.*?)\n=== END-DTB", text, re.S):
        name = m.group(1).strip("/").replace("/", "_") + ("" if m.group(1).endswith(".dtb") else ".dtb")
        data = base64.b64decode("".join(m.group(2).split()))
        path = os.path.join(outdir, name)
        with open(path, "wb") as f:
            f.write(data)
        found.append((path, len(data)))
    return found


def decode_events(text):
    raw = collections.defaultdict(bytearray)
    for line in text.splitlines():
        if line.startswith("EV "):
            _, dev, *hexes = line.split()
            raw[dev] += bytes(int(h, 16) for h in hexes)
    result = {}
    for dev, buf in raw.items():
        keys = collections.Counter()
        axes = {}
        for off in range(0, len(buf) - 23, 24):
            _sec, _usec, typ, code, value = struct.unpack_from("<qqHHi", buf, off)
            if typ == EV_KEY and value == 1:
                keys[KEY_NAMES.get(code, hex(code))] += 1
            elif typ == EV_ABS:
                name = ABS_NAMES.get(code, hex(code))
                lo, hi, first = axes.get(name, (value, value, value))
                axes[name] = (min(lo, value), max(hi, value), first)
        result[dev] = (keys, axes, len(buf) // 24)
    return result


def main():
    report, outdir = sys.argv[1], sys.argv[2]
    os.makedirs(outdir, exist_ok=True)
    text = open(report, encoding="utf-8", errors="replace").read()
    for path, size in extract_dtbs(text, outdir):
        print(f"DTB extracted: {path} ({size} bytes)")
    for dev, (keys, axes, n) in decode_events(text).items():
        print(f"\n{dev}: {n} events")
        for k, c in sorted(keys.items()):
            print(f"  pressed {k} x{c}")
        for a, (lo, hi, first) in sorted(axes.items()):
            print(f"  axis {a}: min={lo} max={hi} first={first}")


if __name__ == "__main__":
    main()
