import os
import subprocess
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader

import pytest

OVERLAY = os.path.join(os.path.dirname(__file__), "../../../rootfs/desktop-overlay")
_l = SourceFileLoader("led36", os.path.join(OVERLAY, "usr/local/bin/led36"))
led36 = module_from_spec(spec_from_loader("led36", _l))
_l.exec_module(led36)


def test_every_item_can_be_reached_with_the_dpad():
    seen, todo = {0}, [0]
    while todo:
        i = todo.pop()
        for k in ("Left", "Right", "Up", "Down"):
            n = led36.move(i, k)
            assert 0 <= n < len(led36.ITEMS)
            if n not in seen:
                seen.add(n)
                todo.append(n)
    assert len(seen) == len(led36.ITEMS)


def test_dpad_edges():
    assert led36.move(4, "Right") == 4 and led36.move(5, "Left") == 5
    assert led36.move(9, "Down") == 13          # the indicator row is one shorter
    assert led36.move(13, "Right") == 13 and led36.move(2, "Up") == 2


@pytest.fixture
def helper(tmp_path):
    for led in ("r36:sticks", "red:charging", "blue:status"):
        (tmp_path / led).mkdir()
        (tmp_path / led / "brightness").write_text("x")
    env = dict(os.environ, R36_LEDS_SYS=str(tmp_path), R36_LEDS_CONF=str(tmp_path / "leds.conf"))

    def run(*args):
        rc = subprocess.run(["sh", os.path.join(OVERLAY, "usr/local/sbin/r36-leds"), *args], env=env,
                            capture_output=True).returncode
        return rc, [(tmp_path / d / "brightness").read_text().strip()
                    for d in ("r36:sticks", "red:charging", "blue:status")]
    run.conf = tmp_path / "leds.conf"
    return run


def test_helper_sets_saves_and_restores(helper):
    assert helper("apply") == (0, ["0", "0", "1"])          # nothing chosen yet: sticks off, blue light
    for kind, _, value, _ in led36.ITEMS:                   # the app only offers what the helper accepts
        assert helper(kind, value)[0] == 0
    assert helper("sticks", "5") == (0, ["5", "1", "1"])
    assert led36.read_conf(helper.conf) == {"sticks": "5", "light": "purple"}
    assert helper("light", "red") == (0, ["5", "1", "0"])
    assert helper("apply") == (0, ["5", "1", "0"])


def test_helper_rejects_bad_values(helper):
    for args in (("sticks", "10"), ("sticks", ""), ("light", "green"), ("sticks", "1; reboot"), ()):
        assert helper(*args)[0] == 2
    helper.conf.write_text("sticks=99\nlight=$(reboot)\n")
    assert helper("apply") == (0, ["0", "0", "1"])
    assert led36.read_conf(helper.conf) == {"sticks": "0", "light": "blue"}
