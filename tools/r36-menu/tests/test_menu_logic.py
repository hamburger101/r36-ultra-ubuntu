"""PC-side tests for the settings menu's pure logic and the update checks."""
import json
import os
import subprocess
import sys
import tarfile

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "r36-selftest"))

from r36menu import audio, kb, net, nettest, update  # noqa: E402


# --- on-screen keyboard -----------------------------------------------------
def test_keyboard_types_and_deletes():
    k = kb.Keyboard()
    k.row, k.col = 1, 0          # 'q'
    k.press()
    k.toggle_upper()
    k.press()
    assert k.text == "qQ"
    k.backspace()
    assert k.text == "q"


def test_keyboard_done_and_wraparound():
    k = kb.Keyboard()
    k.move(-2, 0)                # from row 1 up twice -> special row
    assert k.row == len(kb.LOWER)
    k.col = kb.SPECIAL.index("DONE")
    assert k.press() == "done"
    k.move(0, 1)                 # wraps to first special key
    assert k.current() == "ABC"


def test_keyboard_symbols_and_space():
    k = kb.Keyboard()
    k.toggle_symbols()
    k.row, k.col = 0, 0
    k.press()
    k.row, k.col = len(kb.LOWER), kb.SPECIAL.index("SPACE")
    k.press()
    assert k.text == "! "


def test_keyboard_max_length():
    k = kb.Keyboard("x" * 63)
    k.row, k.col = 1, 0
    k.press()
    assert len(k.text) == 63


# --- nmcli / bluetoothctl parsing ------------------------------------------
def test_split_terse_escapes():
    assert net.split_terse(r"*:My\:Net:80:WPA2") == ["*", "My:Net", "80", "WPA2"]


def test_parse_wifi_list_sorts_and_dedupes():
    out = "\n".join([" :Home:40:WPA2", " :Cafe:90:", "*:Office:55:WPA2 WPA3", " :Home:70:WPA2", " ::30:WPA2"])
    nets = net.parse_wifi_list(out)
    assert [n["ssid"] for n in nets] == ["Office", "Cafe", "Home"]
    assert nets[0]["inuse"] and nets[0]["secure"]
    assert not nets[1]["secure"]


def test_parse_bt_devices():
    out = "Device AA:BB:CC:DD:EE:FF 8BitDo Pro 2\nnoise\nDevice 11:22:33:44:55:66 \n"
    d = net.parse_bt_devices(out)
    assert d[0] == {"mac": "AA:BB:CC:DD:EE:FF", "name": "8BitDo Pro 2"}
    assert d[1]["name"] == "11:22:33:44:55:66"


# --- sound routing -----------------------------------------------------------
@pytest.mark.parametrize("mode,jack,route", [("auto", True, "HP"), ("auto", False, "SPK"),
                                             ("speaker", True, "SPK"), ("headphones", False, "HP")])
def test_route_for(mode, jack, route):
    assert audio.route_for(mode, jack) == route


def test_parse_percent():
    assert audio.parse_percent("Front Left: Playback 200 [78%] [-12.00dB] [on]") == 78
    assert audio.parse_percent("nothing") is None


# --- updates -----------------------------------------------------------------
def test_versions():
    assert update.is_newer("2026.12.16.1", "2026.12.15.1")
    assert update.is_newer("2026.12.15.1.99", "2026.12.15.1")
    assert not update.is_newer("2026.12.15.1", "2026.12.15.1")
    assert not update.is_newer("2026.12.14.9", "2026.12.15.1")
    for bad in ("", "1", "v1.2", "1.2.x", "1..2", None, "1.2; rm -rf /"):
        with pytest.raises(update.UpdateError):
            update.parse_version(bad)


def good_manifest(**kw):
    m = {"device": "r36ultra", "version": "2026.12.16.1", "notes": "x",
         "payload": {"name": "r36-update-2026.12.16.1.tar.xz", "size": 1000, "sha256": "a" * 64}}
    m.update(kw)
    return m


def test_manifest_validation():
    update.validate_manifest(good_manifest())
    bad = [good_manifest(device="rg351"), good_manifest(version="latest"),
           good_manifest(payload={"name": "../../etc/passwd", "size": 1, "sha256": "a" * 64}),
           good_manifest(payload={"name": "x.tar.xz", "size": 1, "sha256": "zz"}),
           good_manifest(payload={"name": "x.tar.xz", "size": 0, "sha256": "a" * 64}), []]
    for m in bad:
        with pytest.raises(update.UpdateError):
            update.validate_manifest(m)


def test_parse_kv():
    assert update.parse_kv('# c\nREPO=a/b\nNAME="R36 Ultra"\nbad line\n') == {"REPO": "a/b", "NAME": "R36 Ultra"}


def test_base_url(monkeypatch):
    monkeypatch.delenv("R36_UPDATE_BASE_URL", raising=False)
    assert update.base_url({"REPO": "me/r36"}) == "https://github.com/me/r36/releases/latest/download"
    with pytest.raises(update.UpdateError):
        update.base_url({"REPO": "../evil"})


@pytest.fixture
def keypair(tmp_path):
    key, pub = tmp_path / "k.key", tmp_path / "k.pem"
    subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", str(key)], check=True)
    subprocess.run(["openssl", "pkey", "-in", str(key), "-pubout", "-out", str(pub)], check=True)
    return key, pub


def sign(key, path):
    subprocess.run(["openssl", "pkeyutl", "-sign", "-inkey", str(key), "-rawin", "-in", str(path),
                    "-out", str(path) + ".sig"], check=True)


def test_signature_ok_and_tampered(tmp_path, keypair):
    key, pub = keypair
    f = tmp_path / "r36-update.json"
    f.write_text(json.dumps(good_manifest()))
    sign(key, f)
    update.verify_signature(str(f), str(f) + ".sig", str(pub))
    f.write_text(json.dumps(good_manifest(version="2099.1.1.1")))
    with pytest.raises(update.UpdateError):
        update.verify_signature(str(f), str(f) + ".sig", str(pub))


def test_signature_wrong_key(tmp_path, keypair):
    key, _ = keypair
    other = tmp_path / "other.pem"
    k2 = tmp_path / "other.key"
    subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", str(k2)], check=True)
    subprocess.run(["openssl", "pkey", "-in", str(k2), "-pubout", "-out", str(other)], check=True)
    f = tmp_path / "m.json"
    f.write_text("{}")
    sign(key, f)
    with pytest.raises(update.UpdateError):
        update.verify_signature(str(f), str(f) + ".sig", str(other))


def test_install_refuses_path_escape(tmp_path, monkeypatch):
    """A payload trying to write outside its folder must not be unpacked."""
    monkeypatch.setattr(update, "CACHE", str(tmp_path / "cache"))
    evil = tmp_path / "evil.tar.xz"
    victim = tmp_path / "victim.txt"
    src = tmp_path / "x.txt"
    src.write_text("pwned")
    with tarfile.open(evil, "w:xz") as t:
        t.add(src, arcname="../../victim.txt")
    m = good_manifest(payload={"name": "evil.tar.xz", "size": evil.stat().st_size,
                               "sha256": update.sha256_file(evil)})
    with pytest.raises(Exception):
        update.install(m, str(evil), log=lambda s: None)
    assert not victim.exists()


def test_install_checksum_mismatch(tmp_path, monkeypatch):
    monkeypatch.setattr(update, "CACHE", str(tmp_path / "cache"))
    p = tmp_path / "p.tar.xz"
    p.write_bytes(b"not the right file")
    with pytest.raises(update.UpdateError):
        update.install(good_manifest(), str(p), log=lambda s: None)


# --- date & time / controls ---------------------------------------------------
def test_group_zones():
    from r36menu import clock
    g = clock.group_zones(["Europe/London", "America/Argentina/Salta", "UTC"])
    assert g == {"Europe": ["London"], "America": ["Argentina/Salta"], "UTC": []}


def test_adjust_wraps_and_keeps_day_valid():
    from r36menu import clock
    assert clock.adjust([2026, 12, 31, 23, 59], 4, 1) == [2026, 12, 31, 23, 0]
    assert clock.adjust([2026, 12, 31, 0, 0], 3, -1) == [2026, 12, 31, 23, 0]
    assert clock.adjust([2026, 1, 31, 0, 0], 1, 1) == [2026, 2, 28, 0, 0]       # 31 Feb -> 28
    assert clock.adjust([2028, 2, 29, 0, 0], 2, 1) == [2028, 2, 1, 0, 0]        # leap year wraps
    assert clock.adjust([2024, 1, 1, 0, 0], 0, -1)[0] == 2024


def test_set_cfg_line(tmp_path):
    from r36menu import main
    p = tmp_path / "retroarch.cfg"
    p.write_text('a = "1"\ninput_analog_deadzone = "0.00"\n')
    main.set_cfg_line(str(p), "input_analog_deadzone", "0.12")
    assert p.read_text() == 'a = "1"\ninput_analog_deadzone = "0.12"\n'


def test_set_ini_keys_only_touches_its_section(tmp_path):
    from r36menu import clock
    p = tmp_path / "panel.conf"
    p.write_text("[a]\ncustomFormat=x\n\n[worldclock]\ntype=worldclock\ncustomFormat=old\n[b]\nk=1\n")
    clock.set_ini_keys(str(p), "worldclock", {"customFormat": "h:mm AP"})
    assert p.read_text() == "[a]\ncustomFormat=x\n\n[worldclock]\ntype=worldclock\ncustomFormat=h:mm AP\n[b]\nk=1\n"
    clock.set_ini_keys(str(p), "new", {"k": "v"})
    assert p.read_text().endswith("[new]\nk=v\n")



def test_low_battery_switches_off_only_after_30_s_below_3_5_v():
    from r36menu.hotkeyd import low_battery_step as step
    assert step("Discharging", 3600000, 0, None) == (None, None)
    since, act = step("Discharging", 3490000, 100, None)
    assert (since, act) == (100, "warn")
    assert step("Discharging", 3490000, 120, since) == (100, None)
    assert step("Discharging", 3490000, 130, since) == (100, "off")
    assert step("Discharging", 3550000, 130, since) == (None, None)      # recovered: start over
    assert step("Charging", 3400000, 130, since) == (None, None)
    assert step("Discharging", 0, 130, since) == (None, None)            # unreadable is not empty


def test_scrub_hides_private_details_and_keeps_the_rest():
    from r36menu.scrub import scrub
    assert scrub("wlan0: SME: Trying to authenticate with aa:bb:cc:dd:ee:0f (SSID='My Net' freq=2412 MHz)\n") \
        == "wlan0: SME: Trying to authenticate with <mac> (SSID='<wifi>' freq=2412 MHz)\n"
    assert scrub("wlan0: Connected WiFi access point: My Net (aa:bb:cc:dd:ee:0f)") \
        == "wlan0: Connected WiFi access point: <wifi> (<mac>)"
    assert scrub("connection 'My.Net' at 192.168.1.20, fe80::1:2:3:4", {"My.Net"}) == "connection '<wifi>' at <ip>, <ip>"
    assert scrub("cpuinfo: Serial\t\t: 2f18aa") == "cpuinfo: Serial\t\t: <serial>"
    assert scrub("Serial: AMBA PL011 UART driver") == "Serial: AMBA PL011 UART driver"
    keep = "Dec 24 21:59:20 R36 2026.12.15.18 mmc1:0001:1 vendor 0x0296 ff370000.mmc 100%"
    assert scrub(keep) == keep


def test_wifi_test_alternates_and_always_switches_the_fix_back_on(monkeypatch):
    log, count = [], [5]
    monkeypatch.setattr(nettest, "set_fix", log.append)
    monkeypatch.setattr(nettest, "crashes", lambda: count[0])
    monkeypatch.setattr(nettest, "PAUSE", 0)

    def fake(progress):
        count[0] += 0 if log[-1] else 9
        return 16_294_080, 25.0, "" if log[-1] else "TimeoutError"
    monkeypatch.setattr(nettest, "download", fake)
    rows = nettest.run_test(lambda *a: None)
    assert log == [1, 0, 1, 0, 1]
    assert [r[3] for r in rows] == [0, 9, 0, 9]
    text = nettest.lines(rows)
    assert text[0] == "New:  0 crashes   25 s   652 kB/s" and text[1].endswith("*")
    assert max(map(len, text)) <= 43

    monkeypatch.setattr(nettest, "download", lambda p: 1 / 0)
    with pytest.raises(ZeroDivisionError):
        nettest.run_test(lambda *a: None)
    assert log[-1] == 1
