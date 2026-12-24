"""Wi-Fi (NetworkManager / nmcli) and Bluetooth (BlueZ / bluetoothctl) helpers.
Network names are shown on screen; r36menu.scrub hides them in the logs on BOOT."""
import glob
import os
import re

from r36selftest.hw import run


def split_terse(line):
    """Split one line of `nmcli -t` output (':' separated, '\\:' escaped)."""
    out, cur, esc = [], [], False
    for ch in line:
        if esc:
            cur.append(ch)
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    out.append("".join(cur))
    return out


# --- Wi-Fi -----------------------------------------------------------------
def wifi_device():
    for p in sorted(glob.glob("/sys/class/net/wlan*")):
        return os.path.basename(p)
    return None


def wifi_status():
    """(state text, connection name or '', ip or '')."""
    dev = wifi_device()
    if not dev:
        return "no Wi-Fi hardware found", "", ""
    out = run(["nmcli", "-t", "-f", "GENERAL.STATE,GENERAL.CONNECTION,IP4.ADDRESS", "dev", "show", dev])
    info = {}
    for line in out.splitlines():
        k, _, v = line.partition(":")
        info.setdefault(k.split("[")[0], v)
    state = re.sub(r"^\d+\s*", "", info.get("GENERAL.STATE", "unknown")).strip("() ") or "unknown"
    return state, info.get("GENERAL.CONNECTION", ""), info.get("IP4.ADDRESS", "").split("/")[0]


def parse_wifi_list(out):
    nets, seen = [], set()
    for line in out.splitlines():
        f = split_terse(line)
        if len(f) < 4 or not f[1] or f[1] in seen:
            continue
        seen.add(f[1])
        try:
            sig = int(f[2])
        except ValueError:
            sig = 0
        nets.append({"inuse": f[0] == "*", "ssid": f[1], "signal": sig,
                     "secure": f[3] not in ("", "--")})
    nets.sort(key=lambda n: (not n["inuse"], -n["signal"]))
    return nets


def wifi_list():
    run(["nmcli", "radio", "wifi", "on"])
    out = run(["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "--rescan", "yes"],
              timeout=40)
    return parse_wifi_list(out)


def wifi_saved():
    out = run(["nmcli", "-t", "-f", "NAME,TYPE", "con", "show"])
    return [split_terse(l)[0] for l in out.splitlines() if l.endswith(":802-11-wireless")]


def wifi_connect(ssid, password=None):
    cmd = ["nmcli", "--wait", "45", "dev", "wifi", "connect", ssid]
    if password:
        cmd += ["password", password]
    out = run(cmd, timeout=60)
    ok = "successfully activated" in out
    if not ok:
        # a failed attempt leaves a half-made profile behind; remove it
        run(["nmcli", "con", "delete", "id", ssid])
    return ok, out.replace(password or "\0", "***")


def wifi_forget(name):
    return run(["nmcli", "con", "delete", "id", name])


# --- remote login (SSH) --------------------------------------------------------
def ssh_on():
    return run(["systemctl", "is-active", "ssh.service"]) == "active"


def set_ssh(on):
    """Now and after every restart. Turning it off also closes the port right away."""
    if on:
        return run(["systemctl", "enable", "--now", "ssh.service"])
    return run(["systemctl", "disable", "--now", "ssh.service", "ssh.socket"])


# --- Bluetooth ---------------------------------------------------------------
def bt_present():
    return bool(glob.glob("/sys/class/bluetooth/hci*"))


def parse_bt_devices(out):
    devs = []
    for line in out.splitlines():
        m = re.match(r"^Device ([0-9A-F:]{17})(?: (.*))?$", line.strip())
        if m:
            devs.append({"mac": m.group(1), "name": (m.group(2) or "").strip() or m.group(1)})
    return devs


def bt_scan(seconds=12):
    run(["bluetoothctl", "power", "on"])
    run(["bluetoothctl", "--timeout", str(seconds), "scan", "on"], timeout=seconds + 10)
    return parse_bt_devices(run(["bluetoothctl", "devices"]))


def bt_paired():
    return parse_bt_devices(run(["bluetoothctl", "devices", "Paired"]))


def bt_pair(mac):
    out = run(["bluetoothctl", "--agent", "NoInputNoOutput", "--timeout", "25", "pair", mac], timeout=40)
    run(["bluetoothctl", "trust", mac])
    out += "\n" + run(["bluetoothctl", "--timeout", "15", "connect", mac], timeout=30)
    ok = "Connection successful" in out or "Pairing successful" in out
    return ok, out


def bt_remove(mac):
    return run(["bluetoothctl", "remove", mac])
