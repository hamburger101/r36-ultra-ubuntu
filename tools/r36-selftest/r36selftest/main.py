"""R36 Ultra bring-up self-test. Runs on tty1 at boot, guides the user with
large on-screen prompts, and writes a report to the SD card's BOOT partition
(/boot/firmware/r36-logs/ = the r36-logs folder on the card's BOOT partition) so it can be read on the PC.

Every step has a timeout, so an unresponsive control is recorded as FAIL
instead of hanging. B (or no answer) is always "no / skip"."""
import datetime
import os
import sys
import tempfile
import time

from . import core, hw
from .core import Result

LOGDIR = os.environ.get("R36_LOGDIR", "/boot/firmware/r36-logs")
BTN_YES = {core.BTN_EAST}            # A
BTN_NO = {core.BTN_SOUTH}            # B


class SelfTest:
    def __init__(self):
        self.scr = hw.Screen()
        self.inp = hw.Inputs()
        self.rep = core.Report()
        self.log_path = None

    # ---------- helpers ----------
    def ask(self, title, lines, timeout=30):
        """Yes/no question answered with A/B. Returns True, False, or None (timeout)."""
        self.scr.page(title, lines, "A = YES     B = NO")
        self.inp.flush()
        code = self.inp.wait_key(timeout, BTN_YES | BTN_NO)
        if code in BTN_YES:
            return True
        if code in BTN_NO:
            return False
        return None

    def save(self):
        """Write the report after every section, so a crash/power-off keeps partial results."""
        try:
            os.makedirs(LOGDIR, exist_ok=True)
            if not self.log_path:
                stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
                self.log_path = os.path.join(LOGDIR, f"selftest-{stamp}.txt")
            tmp = self.log_path + ".tmp"
            with open(tmp, "w") as f:
                f.write(self.rep.render())
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, self.log_path)
        except OSError as e:
            print(f"could not save report: {e}", file=sys.stderr)

    # ---------- sections ----------
    def system_info(self):
        r = self.rep
        r.header["date"] = datetime.datetime.now().isoformat(timespec="seconds")
        r.header["kernel"] = hw.run(["uname", "-r"])
        r.header["model"] = hw.read("/proc/device-tree/model").rstrip("\x00")
        r.header["compatible"] = hw.read("/proc/device-tree/compatible").replace("\x00", " ").strip()
        r.header["cmdline"] = hw.read("/proc/cmdline")
        cid = hw.sd_card_identity()
        r.header["sd card"] = f"manfid={cid['manfid']} oemid={cid['oemid']} name={cid['name']} " \
                              f"serial={cid['serial']} date={cid['date']}"
        r.header["sd cid"] = cid["cid"]
        # SanDisk manufacturer id is 0x000003
        sandisk = cid["manfid"].lower() in ("0x000003", "0x03")
        r.add("SD card is SanDisk (CID manfid 0x03)", Result("", "PASS" if sandisk else "FAIL",
              f"manfid={cid['manfid']} name={cid['name']}"))
        emmc_visible = os.path.exists("/sys/bus/platform/devices/ff390000.mmc/mmc_host")
        r.add("internal eMMC hidden from Linux", Result("", "FAIL" if emmc_visible else "PASS",
              "eMMC host present!" if emmc_visible else "ff390000.mmc not registered"))
        r.attachments["input devices"] = self.inp.describe()
        r.attachments["memory (free -m) at start"] = hw.mem_info()
        self.save()

    def display(self):
        self.scr.color_bars()
        self.inp.flush()
        code = self.inp.wait_key(60, BTN_YES | BTN_NO)
        if code is None:
            res = Result("", "FAIL", "no answer (buttons may not work)")
        else:
            res = Result("", "PASS" if code in BTN_YES else "FAIL",
                         "user saw bars and corners" if code in BTN_YES else "user reported a problem")
        self.rep.add("display: colour bars, 4 corners", res)
        self.save()

    def buttons(self):
        if not self.inp.pad:
            self.rep.add("gamepad device", Result("", "FAIL", "no input device named '*Gamepad*'"))
        else:
            self.rep.add("gamepad device", Result("", "PASS", f"{self.inp.pad.name} at {self.inp.pad.path}"))
        total = len(core.BUTTONS)
        for i, (label, code) in enumerate(core.BUTTONS, 1):
            self.scr.page(f"BUTTONS  {i}/{total}", ["", "Press and release:", "", f"   >>  {label}  <<", "",
                                                     "(wait 15 s to skip)"])
            self.inp.flush()
            got, log = self.inp.key_log(15, until=code)
            res = core.evaluate_button(code, got)
            self.rep.attachments.setdefault("button events (raw)", "")
            self.rep.attachments["button events (raw)"] += f"{label}: {log}\n"
            self.rep.add(f"button {label}", res)
            self.scr.page(f"BUTTONS  {i}/{total}", ["", f"{label}: {res.status}", res.detail])
            time.sleep(0.6)
            # swallow the release + any bounce
            list(self.inp.events(0.2))
        self.save()

    def sticks(self):
        info = self.inp.absinfo()
        axes = [core.ABS_X, core.ABS_Y, core.ABS_RX, core.ABS_RY]
        ranges = {a: (info[a].min, info[a].max) for a in axes if a in info}
        if len(ranges) < 4:
            self.rep.add("sticks: 4 axes present", Result("", "FAIL", f"axes found: {sorted(ranges)}"))
            self.save()
            return
        self.rep.add("sticks: 4 axes present", Result("", "PASS",
                     ", ".join(f"{core.AXIS_NAMES[a]} {lo}..{hi}" for a, (lo, hi) in ranges.items())))
        self.scr.page("STICKS: rest", ["", "Do NOT touch the sticks", "for 4 seconds..."])
        time.sleep(1)
        self.inp.flush()
        rest = self.inp.record_abs(3, axes)
        centers = {a: (sorted(v)[len(v) // 2] if v else 0) for a, v in rest.items()}
        d = core.drift(rest, centers, ranges)
        self.rep.add("sticks: drift at rest", Result("", "PASS" if d < 0.10 else "FAIL",
                     f"max {d:.1%} of half-range; centers {centers}"))
        for prompt, axis, sign, hint in core.STICK_DIRECTIONS:
            self.scr.page("STICKS: direction", ["", prompt, "", "(3 seconds)"])
            time.sleep(1.0)
            s = self.inp.record_abs(3, axes)
            self.rep.add(f"stick: {prompt.lower()}", core.evaluate_direction(s, centers, axis, sign, hint,
                                                                              ranges=ranges))
            self.scr.page("STICKS", ["", "Let go of the stick."])
            time.sleep(1.5)
        self.scr.page("STICKS: circles", ["", "Roll BOTH sticks slowly", "around the full edge,", "",
                                          "several times (8 seconds)"])
        time.sleep(1)
        s = self.inp.record_abs(8, axes)
        summ = core.stick_summary(s, centers, ranges)
        for a, v in summ.items():
            self.rep.add(f"stick range {core.AXIS_NAMES[a]}", Result("", "PASS" if v["coverage"] > 0.6 else "FAIL",
                         f"min {v['min']} max {v['max']} center {v['center']} ({v['coverage']:.0%} of range)"))
        self.save()

    def stick_probe(self):
        """Measure which ADC channel / mux setting each stick really uses (the
        left stick did not respond on the first device test). Buttons are paused
        while the joystick driver is detached, so every step is timed."""
        if not hw.probe_ready():
            self.rep.add("stick wiring probe", Result("", "SKIP", "saradc or gpiod tools not available"))
            return
        phases = [("centre", "Do NOT touch the sticks."),
                  ("left-up", "Hold the LEFT stick fully UP."),
                  ("left-right", "Hold the LEFT stick fully RIGHT."),
                  ("right-up", "Hold the RIGHT stick fully UP."),
                  ("right-right", "Hold the RIGHT stick fully RIGHT.")]
        self.scr.page("STICK WIRING CHECK", ["", "Next: 5 short steps, about", "6 seconds each.", "",
                                             "Buttons do nothing during", "this check. Just follow", "the words.",
                                             "", "Starting in 5 seconds..."])
        time.sleep(5)
        table = {}
        try:
            hw.joypad_driver(False)
            for name, words in phases:
                for left in (3, 2, 1):
                    self.scr.page("STICK WIRING CHECK", ["", words, "", f"Measuring in {left}..."])
                    time.sleep(1)
                self.scr.page("STICK WIRING CHECK", ["", words, "", "Measuring... keep holding"])
                table[name] = hw.mux_scan()
                self.scr.page("STICK WIRING CHECK", ["", "Let go.", ""])
                time.sleep(1.5)
        finally:
            hw.joypad_driver(True)
            time.sleep(1.5)
            self.inp = hw.Inputs()
        self.rep.attachments["stick wiring probe (raw)"] = hw.format_mux_table(table)
        for line in core.analyse_mux(table):
            self.rep.add("stick wiring: " + line[0], Result("", "INFO", line[1]))
        self.save()

    def rumble_probe(self):
        """Drive the stock rumble pin (GPIO3_A6) low (it is active-low) directly, bypassing the driver."""
        if not hw.probe_ready():
            return
        try:
            hw.vibrator_driver(False)
            self.scr.page("VIBRATION PIN CHECK", ["", "The motor pin is switched on", "for 2 seconds now..."])
            hw.gpio_pulse("ff270000", 6, 0, 2.0)
        finally:
            hw.vibrator_driver(True)
        felt = self.ask("VIBRATION PIN CHECK", ["", "Did it vibrate just now?"], timeout=20)
        self.rep.add("vibration pin GPIO3_A6 driven low directly", Result("", "INFO", f"felt: {felt}"))
        self.save()

    def power_key(self):
        self.scr.page("POWER KEY", ["", "Tap the POWER button", "briefly (do NOT hold it).", "",
                                    "(wait 15 s to skip)"])
        self.inp.flush()
        got = self.inp.keys_pressed(15)
        self.rep.add("power key", core.evaluate_button(core.KEY_POWER, got))
        self.save()

    def rumble(self):
        if not self.inp.vibra:
            self.rep.add("vibration motor", Result("", "FAIL", "no force-feedback device"))
            self.save()
            return
        self.scr.page("VIBRATION", ["", "The handheld will vibrate", "for 1 second..."])
        self.inp.rumble(1000)
        ok = self.ask("VIBRATION", ["", "Did it vibrate?"])
        self.rep.add("vibration motor", Result("", {True: "PASS", False: "FAIL", None: "FAIL"}[ok],
                     {True: "felt", False: "not felt", None: "no answer"}[ok]))
        self.save()

    def audio(self):
        cards = hw.read("/proc/asound/cards")
        self.rep.attachments["/proc/asound/cards"] = cards
        if not cards or "no soundcards" in cards:
            self.rep.add("sound card", Result("", "FAIL", "no ALSA card"))
            self.save()
            return
        self.rep.add("sound card", Result("", "PASS", cards.splitlines()[0].strip()))
        self.rep.attachments["mixer controls"] = hw.audio_setup()
        tone = os.path.join(tempfile.gettempdir(), "r36-tone.wav")
        hw.make_tone(tone, 440, 1.5)
        # speaker: headphones must be unplugged
        jack = self.inp.jack_state()
        self.scr.page("SPEAKER", ["", "UNPLUG headphones now.", "", "A tone plays in 3 seconds..."])
        time.sleep(3)
        # RK817 has one output switch ('Playback Mux': SPK or HP); set it explicitly
        self.rep.attachments["route -> speaker"] = hw.run(["amixer", "-c", "0", "cset", "name=Playback Mux", "SPK"])
        self.rep.add("headphone detect (unplugged)", Result("", "INFO", f"jack reported: {jack}"))
        err = hw.play(tone)
        ok = self.ask("SPEAKER", ["", "Did you hear a tone", "from the speaker?", "", err[:40]])
        self.rep.add("speaker tone", Result("", "PASS" if ok else "FAIL", "heard" if ok else f"not heard {err}"))
        self.save()
        # headphones (optional)
        has = self.ask("HEADPHONES", ["", "Do you have headphones", "to test with?"], timeout=20)
        if not has:
            self.rep.add("headphones", Result("", "SKIP", "no headphones"))
            self.save()
            return
        self.scr.page("HEADPHONES", ["", "Plug the headphones in", "now (10 seconds)..."])
        before = self.inp.jack_state()
        time.sleep(10)
        after = self.inp.jack_state()
        det = after is True and before is not True
        self.rep.add("headphone detect (plug in)",
                     Result("", "PASS" if after else "FAIL",
                            f"before={before} after={after}" +
                            ("" if after else " -> if the sound still switches, HP-detect polarity may be inverted")))
        self.rep.attachments["route -> headphones"] = hw.run(["amixer", "-c", "0", "cset", "name=Playback Mux", "HP"])
        hw.play(tone)
        hw.run(["amixer", "-q", "-c", "0", "cset", "name=Playback Mux", "SPK" if not self.inp.jack_state() else "HP"])
        ok = self.ask("HEADPHONES", ["", "Did you hear the tone", "in the HEADPHONES?"])
        self.rep.add("headphone tone", Result("", "PASS" if ok else "FAIL", "heard" if ok else "not heard"))
        _ = det
        self.save()

    def brightness(self):
        bl = hw.backlight()
        if not bl:
            self.rep.add("backlight", Result("", "FAIL", "no /sys/class/backlight device"))
            self.save()
            return
        orig = hw.read(bl + "/brightness")
        for frac, name in ((0.15, "DIM"), (1.0, "BRIGHT"), (0.6, "NORMAL")):
            hw.set_brightness(bl, frac)
            self.scr.page("BRIGHTNESS", ["", f"Screen should be {name}"])
            time.sleep(1.5)
        ok = self.ask("BRIGHTNESS", ["", "Did the screen go", "dim, then bright?"])
        self.rep.add("backlight steps", Result("", "PASS" if ok else "FAIL",
                     f"{os.path.basename(bl)} max={hw.read(bl + '/max_brightness')} orig={orig}"))
        self.save()

    def wifi(self):
        ifaces, sdio = hw.wifi_info()
        self.rep.attachments["sdio devices"] = "\n".join(sdio) or "(none)"
        self.rep.add("RK915 on SDIO bus", Result("", "PASS" if sdio else "FAIL",
                     "; ".join(sdio) or "no SDIO device enumerated"))
        if not ifaces:
            self.rep.add("wlan interface", Result("", "FAIL", "no wlan* interface (driver not bound?)"))
            self.save()
            return
        self.rep.add("wlan interface", Result("", "PASS", ", ".join(ifaces)))
        self.scr.page("WI-FI", ["", "Scanning for networks...", "(names are NOT recorded)"])
        n, best, freqs, raw = hw.wifi_scan(ifaces[0])
        self.rep.add("Wi-Fi scan", Result("", "PASS" if n else "FAIL",
                     f"{n} networks, strongest {best} dBm, freqs {freqs[:6]}" if n else f"none found: {raw}"))
        self.save()

    def usb(self):
        before = hw.usb_disks()
        self.scr.page("USB", ["", "Plug a USB stick into", "the USB-C port (with an", "OTG adapter) now.", "",
                              "Waiting 20 s... B = skip"])
        self.inp.flush()
        found = {}
        end = time.monotonic() + 20
        while time.monotonic() < end:
            if self.inp.wait_key(1, BTN_NO):
                break
            found = {k: v for k, v in hw.usb_disks().items() if k not in before}
            if found:
                break
        if found:
            self.rep.add("USB stick detected (not mounted)", Result("", "PASS",
                         "; ".join(f"{k}: {v}" for k, v in found.items())))
        else:
            self.rep.add("USB stick detected", Result("", "SKIP" if not before else "INFO",
                         f"nothing new; already present: {before or 'none'}"))
        self.rep.attachments["usb devices"] = hw.run(["lsusb"]) if os.path.exists("/usr/bin/lsusb") else \
            hw.run("cat /sys/bus/usb/devices/*/product 2>/dev/null")
        self.save()

    def power(self):
        ps = hw.power_supplies()
        self.rep.attachments["power supplies"] = ps
        bat = "battery" in ps.lower() or "CAPACITY=" in ps
        self.rep.add("battery / charger readings", Result("", "PASS" if bat else "FAIL",
                     ps.replace("\n", " | ")[:200] or "no power_supply devices"))
        self.save()

    def finish(self):
        time.sleep(1)
        self.rep.attachments["memory (free -m) at end"] = hw.mem_info()
        self.rep.attachments["meminfo"] = hw.read("/proc/meminfo")
        self.rep.attachments["dmesg (errors/warnings)"] = hw.run("dmesg --level=err,warn | tail -150")
        self.rep.attachments["dmesg (full)"] = hw.run("dmesg | tail -600")
        self.rep.attachments["loaded modules"] = hw.read("/proc/modules")
        self.save()
        c = self.rep.counts()
        if os.environ.get("R36_FROM_MENU"):
            # started from the settings menu: go back there instead of powering off
            self.scr.page("DONE", ["", f"PASS {c['PASS']}   FAIL {c['FAIL']}   SKIP {c['SKIP']}", "",
                                   "Report saved to the SD card:", f"  {os.path.basename(self.log_path or '')}",
                                   "", "Press START to go back to the menu.", "",
                                   "(SELECT = run the test again)"])
            self.inp.flush()
            code = self.inp.wait_key(24 * 3600, {core.BTN_START, core.BTN_SELECT})
            if code == core.BTN_SELECT:
                os.execv(sys.executable, [sys.executable, "-m", "r36selftest.main"])
            return
        self.scr.page("DONE", ["", f"PASS {c['PASS']}   FAIL {c['FAIL']}   SKIP {c['SKIP']}", "",
                               "Report saved to the SD card:", f"  {os.path.basename(self.log_path or '')}", "",
                               "Press START to turn off,", "then put the card in your PC.", "",
                               "(SELECT = run the test again)"])
        self.inp.flush()
        code = self.inp.wait_key(24 * 3600, {core.BTN_START, core.BTN_SELECT})
        if code == core.BTN_SELECT:
            os.execv(sys.executable, [sys.executable, "-m", "r36selftest.main"])
        self.scr.page("POWERING OFF", ["", "Wait until the screen", "goes dark."])
        os.sync()
        hw.run(["systemctl", "poweroff"])

    def run(self):
        self.scr.page("R36 ULTRA SELF-TEST", ["", "This checks the screen,", "buttons, sticks, sound,",
                                               "Wi-Fi and more.", "", "Follow the yellow prompts.",
                                               "", "Starting in 5 seconds..."])
        time.sleep(5)
        for step in (self.system_info, self.display, self.buttons, self.sticks, self.stick_probe,
                     self.power_key, self.rumble, self.rumble_probe,
                     self.audio, self.brightness, self.wifi, self.usb, self.power):
            try:
                step()
            except Exception as e:  # noqa: BLE001 - one broken section must not stop the rest
                self.rep.add(f"{step.__name__} (crashed)", Result("", "FAIL", repr(e)))
                self.save()
        self.finish()


def main():
    SelfTest().run()


if __name__ == "__main__":
    main()
