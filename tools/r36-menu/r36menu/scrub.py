"""Filter for logs saved to the BOOT partition, which any PC can open: hides Wi-Fi
names, IP and hardware addresses and the processor's serial number.

  python3 -m r36menu.scrub < log > clean-log
"""
import glob
import re
import sys

PATTERNS = (
    (r"(SSID ?[=:]? ?)'[^']*'", r"\1'<wifi>'"),
    (r"(WiFi access point: ).*( \()", r"\1<wifi>\2"),
    (r"(cpuinfo: Serial\s*: )\S+", r"\1<serial>"),
    (r"\b(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}\b", "<mac>"),
    (r"\b(?:\d{1,3}\.){3}\d{1,3}\b", "<ip>"),
    (r"\b[0-9a-fA-F]{1,4}(?::[0-9a-fA-F]{0,4}){3,7}", "<ip>"),
)


def wifi_names(root=""):
    # Ubuntu stores Wi-Fi through netplan: those profiles are only in /run
    names = set()
    for path in glob.glob(root + "/etc/NetworkManager/system-connections/*") + \
            glob.glob(root + "/run/NetworkManager/system-connections/*"):
        with open(path, errors="replace") as f:
            names |= {ln.split("=", 1)[1].strip() for ln in f if ln.startswith(("id=", "ssid="))}
    return names


def scrub(text, names=()):
    for n in sorted((n for n in names if len(n) > 2), key=len, reverse=True):
        text = text.replace(n, "<wifi>")
    for pattern, new in PATTERNS:
        text = re.sub(pattern, new, text)
    return text


if __name__ == "__main__":
    saved = wifi_names()
    sys.stdin.reconfigure(errors="replace")
    for line in sys.stdin:
        sys.stdout.write(scrub(line, saved))
