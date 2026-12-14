import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from r36selftest import core  # noqa: E402

R = {core.ABS_X: (-1800, 1800), core.ABS_Y: (-1800, 1800),
     core.ABS_RX: (-1800, 1800), core.ABS_RY: (-1800, 1800)}
C = {a: 0 for a in R}


def test_button_pass():
    r = core.evaluate_button(core.BTN_EAST, [core.BTN_EAST])
    assert r.status == "PASS"


def test_button_wrong_code_reports_both():
    r = core.evaluate_button(core.BTN_EAST, [core.BTN_SOUTH])
    assert r.status == "FAIL" and "BTN_SOUTH" in r.detail and "BTN_EAST" in r.detail


def test_button_extra_press_before_expected_is_noted():
    r = core.evaluate_button(core.BTN_SOUTH, [core.BTN_EAST, core.BTN_SOUTH])
    assert r.status == "PASS" and "BTN_EAST" in r.detail


def test_button_timeout():
    assert core.evaluate_button(core.BTN_START, []).status == "FAIL"


def test_all_19_buttons_have_unique_codes():
    codes = [c for _, c in core.BUTTONS]
    assert len(codes) == 19 and len(set(codes)) == 19


def test_direction_pass_left_up():
    s = {core.ABS_X: [0, 30, -20], core.ABS_Y: [0, -900, -1700]}
    r = core.evaluate_direction(s, C, core.ABS_Y, -1, "invert-absy", ranges=R)
    assert r.status == "PASS"


def test_direction_reversed_gives_fix_hint():
    s = {core.ABS_Y: [0, 1600]}
    r = core.evaluate_direction(s, C, core.ABS_Y, -1, "invert-absy", ranges=R)
    assert r.status == "FAIL" and "invert-absy" in r.detail


def test_direction_wrong_axis():
    s = {core.ABS_X: [0, 1700], core.ABS_Y: [0, 100]}
    r = core.evaluate_direction(s, C, core.ABS_Y, -1, "invert-absy", ranges=R)
    assert r.status == "FAIL" and "ABS_X" in r.detail


def test_direction_too_small_movement():
    s = {core.ABS_Y: [0, -100]}
    r = core.evaluate_direction(s, C, core.ABS_Y, -1, "invert-absy", ranges=R)
    assert r.status == "FAIL" and "not detected" in r.detail


def test_off_center_rest_position_is_handled():
    centers = {core.ABS_Y: 200}
    s = {core.ABS_Y: [200, -1400]}
    r = core.evaluate_direction(s, centers, core.ABS_Y, -1, "invert-absy", ranges=R)
    assert r.status == "PASS"


def test_drift_and_summary():
    rest = {core.ABS_X: [0, 40, -36], core.ABS_Y: [5, 0]}
    assert abs(core.drift(rest, C, R) - 40 / 1800) < 1e-9
    summ = core.stick_summary({core.ABS_X: [-1800, 1800]}, C, R)
    assert summ[core.ABS_X]["coverage"] == 1.0


def test_report_render_counts():
    rep = core.Report(header={"kernel": "7.1.2-r36ultra"})
    rep.add("A", core.Result("", "PASS", "BTN_EAST"))
    rep.add("Wi-Fi", core.Result("", "FAIL", "no wlan"))
    rep.attachments["dmesg"] = "line1\n"
    text = rep.render()
    assert "1 pass, 1 fail" in text and "[PASS] A: BTN_EAST" in text and "----- dmesg -----" in text


def test_analyse_mux_finds_moving_channel():
    centre = {"0000": {1: 500, 2: 10}, "1000": {1: 510, 2: 12}}
    left = {"0000": {1: 505, 2: 11}, "1000": {1: 1000, 2: 12}}
    res = dict(core.analyse_mux({"centre": centre, "left-up": left}))
    assert "ch1" in res["left-up"] and "1000" in res["left-up"] and "+490" in res["left-up"]
