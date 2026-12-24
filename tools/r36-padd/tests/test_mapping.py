import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from r36padd import mapping as M  # noqa: E402


def press(m, code):
    return m.key(code, 1)


def release(m, code):
    return m.key(code, 0)


def test_a_is_left_click_held_until_release():
    m = M.Mapper()
    assert press(m, M.BTN_EAST) == [("key", M.BTN_LEFT, 1)]
    assert release(m, M.BTN_EAST) == [("key", M.BTN_LEFT, 0)]


def test_dpad_arrows_and_start_enter_b_escape():
    m = M.Mapper()
    assert press(m, M.BTN_DPAD_DOWN) == [("key", M.KEY_DOWN, 1)]
    assert press(m, M.BTN_START) == [("key", M.KEY_ENTER, 1)]
    assert press(m, M.BTN_SOUTH) == [("key", M.KEY_ESC, 1)]


def test_select_taps_main_menu_combo():
    m = M.Mapper()
    out = press(m, M.BTN_SELECT)
    assert out == [("key", M.KEY_LEFTALT, 1), ("key", M.KEY_F1, 1), ("key", M.KEY_F1, 0), ("key", M.KEY_LEFTALT, 0)]
    assert release(m, M.BTN_SELECT) == []


def test_fn_start_closes_window_not_enter():
    m = M.Mapper()
    m.key(M.BTN_MODE, 1)
    out = press(m, M.BTN_START)
    assert ("key", M.KEY_F4, 1) in out and ("key", M.KEY_ENTER, 1) not in out
    assert release(m, M.BTN_START) == []


def test_fn_dpad_brightness():
    m = M.Mapper()
    assert m.key(M.BTN_MODE, 1) == [("fn", True)]
    assert press(m, M.BTN_DPAD_UP) == [("brightness", 1)]
    assert press(m, M.BTN_DPAD_DOWN) == [("brightness", -1)]


def test_game_mode_toggle_releases_held_keys_and_silences():
    m = M.Mapper()
    press(m, M.BTN_EAST)                      # holding left click
    m.key(M.BTN_MODE, 1)
    out = press(m, M.BTN_SELECT)
    assert ("key", M.BTN_LEFT, 0) in out and ("mode", M.GAME) in out
    m.key(M.BTN_MODE, 0)
    assert press(m, M.BTN_EAST) == []         # game gets the pad, nothing emitted
    m.key(M.BTN_MODE, 1)
    assert ("mode", M.DESKTOP) in press(m, M.BTN_SELECT)


def test_autorepeat_ignored():
    m = M.Mapper()
    press(m, M.BTN_DPAD_UP)
    assert m.key(M.BTN_DPAD_UP, 2) == []


def test_virtual_keys_cover_all_outputs():
    m = M.Mapper()
    for code in list(M.HOLD) + list(M.TAP):
        for a in press(m, code) + release(m, code):
            if a[0] == "key":
                assert a[1] in M.VIRTUAL_KEYS


def test_stick_speed_curve():
    assert M.stick_speed(0, 1800) == 0
    assert M.stick_speed(100, 1800) == 0          # inside dead zone
    slow, fast = M.stick_speed(700, 1800), M.stick_speed(1800, 1800)
    assert 0 < slow < fast and abs(fast - M.TOP) < 1e-6
    assert M.stick_speed(-1800, 1800) == -fast


def test_accumulator_keeps_fractions():
    a = M.Accumulator()
    assert [a.step(0.4) for _ in range(5)] == [0, 0, 1, 0, 1]


def test_y_power_and_fn_x_start_programs():
    m = M.Mapper()
    assert press(m, M.BTN_WEST) == [("run", "keyboard")]
    assert release(m, M.BTN_WEST) == []
    assert press(m, M.KEY_POWER) == [("run", "leave")]
    m.key(M.BTN_MODE, 1)
    assert press(m, M.BTN_NORTH) == [("run", "settings")]   # not a right click
    assert release(m, M.BTN_NORTH) == []


def test_sdl_guid_layouts():
    # vendor/product known: bus, crc 0, vendor, 0, product, 0, version, 0
    assert M.sdl_guid(0x19, 0x1234, 0x5678, 0x0100, "x") == "19000000341200007856000000010000"
    # no vendor/product: bus, crc 0, first 12 bytes of the name
    g = M.sdl_guid(0x19, 0, 0, 0, "R36 Ultra Gamepad")
    assert g == "19000000" + b"R36 Ultra Ga".hex() and len(g) == 32
    assert M.sdl_mapping(g).startswith(g + ",R36 Ultra Gamepad,a:b0,b:b1,")


def test_right_stick_alone_moves_pointer():
    # the left stick gives no signal on some units: the right stick must work alone
    dx, dy, wv, wh = M.stick_motion({M.ABS_RX: 1800, M.ABS_RY: -1800}, 1800)
    assert dx > 5 and dy < -5 and wv == 0 and wh == 0


def test_left_stick_moves_pointer_and_rest_is_still():
    assert M.stick_motion({M.ABS_X: -1800}, 1800)[0] < -5
    assert M.stick_motion({M.ABS_X: 50, M.ABS_Y: -50, M.ABS_RX: 40, M.ABS_RY: 0}, 1800) == (0.0, 0.0, 0.0, 0.0)


def test_fn_plus_stick_scrolls_instead_of_moving():
    dx, dy, wv, wh = M.stick_motion({M.ABS_RY: -1800}, 1800, fn=True)
    assert dx == 0 and dy == 0 and wv > 0          # push up = scroll up
    dx, dy, wv, wh = M.stick_motion({M.ABS_RX: 1800}, 1800, fn=True)
    assert wh > 0 and wv == 0


def test_both_sticks_together_are_capped():
    dx, dy, _, _ = M.stick_motion({M.ABS_X: 1800, M.ABS_RX: 1800}, 1800)
    assert dx == M.TOP


def test_keyboard_dpad_steps_cover_all_four_directions():
    assert set(M.KEYBOARD_STEP) == {M.BTN_DPAD_UP, M.BTN_DPAD_DOWN, M.BTN_DPAD_LEFT, M.BTN_DPAD_RIGHT}
    assert M.KEYBOARD_STEP[M.BTN_DPAD_LEFT] == tuple(-v for v in M.KEYBOARD_STEP[M.BTN_DPAD_RIGHT])


def test_taskbar_stops_step_and_stay_on_screen():
    assert M.bar_stop(20, 1) == 60 and M.bar_stop(60, -1) == 20
    assert M.bar_stop(20, -1) == 20 and M.bar_stop(700, 1) == 700   # ends stay put
    assert M.bar_stop(333, 1) == 380                                 # off-grid x snaps onto the grid


def test_right_stick_doubles_as_left_stick_for_games():
    assert "leftx:a2,lefty:a3" in M.SDL_BINDINGS


def test_settings_scale_and_clamp():
    assert M.settings({}) == (M.TOP, 0.12)                       # defaults = the old fixed values
    assert M.settings({"pointer_speed": 100, "deadzone": 30}) == (2 * M.TOP, 0.30)
    assert M.settings({"pointer_speed": 999, "deadzone": -5}) == (2 * M.TOP, 0.0)
    assert M.settings({"pointer_speed": "x"}) == (M.TOP, 0.12)


def test_deadzone_setting_stops_small_pushes():
    ax = {M.ABS_RX: 300}                                         # 300 / 1800 = 17 % push
    assert M.stick_motion(ax, 1800, deadzone=0.12)[0] > 0
    assert M.stick_motion(ax, 1800, deadzone=0.20)[0] == 0


def test_loop_rests_while_the_stick_is_centred():
    from types import SimpleNamespace as NS
    import pytest
    pytest.importorskip("evdev")
    from r36padd import main
    sent = []
    pad = main.Pad.__new__(main.Pad)
    pad.map, pad.amax, pad.tuning, pad.pos = M.Mapper(), 1800, M.settings({}), [360, 360]
    pad.acc = {k: M.Accumulator() for k in "xywh"}
    pad.mouse = NS(write=lambda *a: sent.append(a), syn=lambda: None)
    pad.ax = {M.ABS_RX: 13, M.ABS_RY: -10}              # rest values of the tested unit
    assert pad.move() is False and not sent
    pad.ax = {M.ABS_RX: 1800, M.ABS_RY: 0}
    assert pad.move() is True and sent
    pad.map.set_mode(M.GAME)
    assert pad.move() is False
