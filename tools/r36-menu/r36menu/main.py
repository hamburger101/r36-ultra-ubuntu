"""R36 Ultra settings menu (runs on the screen at start-up, controller only).

D-pad or left stick = move, A = choose, B = back, POWER = power menu.
"""
import datetime
import glob
import json
import os
import subprocess
import sys
import textwrap
import time

from r36selftest import hw

from . import audio, clock, net, nettest, ui, update

CONTROLS = "/etc/r36/controls.json"     # read by r36-padd (desktop pointer)
CONTROL_DEFAULTS = {"pointer_speed": 50, "deadzone": 12}
RETROARCH_CFG = "/home/r36/.config/retroarch/retroarch.cfg"

SELFTEST_DONE = "/var/lib/r36/selftest-done"
A, B, LEFT, RIGHT = ui.A, ui.B, ui.LEFT, ui.RIGHT


def battery():
    for p in glob.glob("/sys/class/power_supply/*"):
        if hw.read(p + "/type") == "Battery":
            cap = hw.read(p + "/capacity")
            st = hw.read(p + "/status")
            return (int(cap) if cap.isdigit() else None), st
    return None, ""


def online():
    return bool(hw.run(["ip", "route", "show", "default"]).strip())


def wrap(text, width=43, limit=9):
    lines = []
    for para in str(text).splitlines() or [""]:
        lines += textwrap.wrap(para, width) or [""]
    return lines[:limit]


class Menu:
    def __init__(self):
        self.ui = ui.UI()

    # --- helpers --------------------------------------------------------
    def refresh_status(self):
        cap, st = battery()
        chg = "+" if st in ("Charging", "Full") else ""
        self.ui.status = f"{cap}%{chg}" if cap is not None else ""

    def busy(self, title, *lines):
        self.ui.draw(title, ["", *lines, "", "Please wait..."], "")

    def slider(self, title, label, get, change, hint=""):
        self.ui.flush()
        while True:
            v = get()
            bar = "#" * ((v or 0) // 5)
            self.ui.draw(title, ["", f"{label}: {v if v is not None else '?'}%", "",
                                 f"[{bar:<20}]", "", hint], "LEFT / RIGHT = change    B = back")
            k = self.ui.key()
            if k == LEFT:
                change(-1)
            elif k == RIGHT:
                change(+1)
            elif k in (A, B):
                return

    # --- main menu ------------------------------------------------------
    def run(self):
        if not DESKTOP and not os.path.exists(SELFTEST_DONE):
            self.selftest()
        idx = 0
        while True:
            self.refresh_status()
            upd = hw.read("/run/r36-update/status.json")
            new = '"available": true' in upd
            state, conn, ip = net.wifi_status()
            items = ["Wi-Fi", "Bluetooth", "Sound", "Display", "Controls", "Date & time",
                     "Updates" + ("   ** NEW VERSION **" if new else ""),
                     "Controller test", "Hardware self-test", "System information", "Restart / Power off"]
            actions = [self.wifi, self.bluetooth, self.sound, self.display, self.controls, self.date_time,
                       self.updates,
                       self.controller_test, self.selftest, self.sysinfo, self.power]
            if DESKTOP:              # the self-test needs the whole screen: console image only
                del items[8], actions[8]
            header = [f"R36 Ultra Ubuntu {update.current_version()}",
                      f"Wi-Fi: {conn or state}" + (f"  {ip}" if ip else "")]
            r = self.ui.menu("SETTINGS", items,
                             "A = choose   B = close" if DESKTOP else "A = choose   POWER = power menu",
                             index=idx, header=header, timeout=30)
            if r == "timeout":
                continue
            if r is None:
                if DESKTOP:
                    return
                continue
            idx = r
            try:
                actions[r]()
            except Exception as e:  # noqa: BLE001 - never leave the screen dead
                self.ui.message("SOMETHING WENT WRONG", wrap(repr(e)))

    # --- Wi-Fi ----------------------------------------------------------
    def wifi(self):
        idx = 0
        while True:
            state, conn, ip = net.wifi_status()
            header = [f"Status:  {state}", f"Network: {conn or '-'}", f"Address: {ip or '-'}"]
            ssh = net.ssh_on()
            r = self.ui.menu("WI-FI", ["Find networks and connect", "Saved networks (forget)", "Wi-Fi test",
                                       f"Remote login (SSH): {'on' if ssh else 'off'}"],
                             index=idx, header=header)
            if r is None:
                return
            idx = r
            if r == 0:
                self.wifi_connect()
            elif r == 1:
                self.wifi_forget()
            elif r == 2:
                self.wifi_test()
            elif ssh or self.ui.confirm("REMOTE LOGIN", ["For repairs from a PC that has this", "project's key. No passwords.", "",
                                                         "Leave it off when you don't need it."],
                                        yes="A = turn on", no="B = cancel"):
                self.busy("WI-FI", "Changing remote login...")
                net.set_ssh(not ssh)

    def wifi_connect(self):
        if not net.wifi_device():
            self.ui.message("WI-FI", ["No Wi-Fi hardware was found.", "",
                                      "A USB Wi-Fi adapter on the USB-C port", "(with an OTG adapter) can be used."])
            return
        self.busy("WI-FI", "Searching for networks...")
        nets = net.wifi_list()
        if not nets:
            self.ui.message("WI-FI", ["No networks found.", "", "Only 2.4 GHz networks work with the",
                                      "built-in Wi-Fi. Move closer and try again."])
            return
        labels = [f"{'*' if n['inuse'] else ' '} {n['signal']:>3}%  {n['ssid'][:30]}{' (lock)' if n['secure'] else ''}"
                  for n in nets]
        r = self.ui.menu("CHOOSE A NETWORK", labels, header=["* = connected now"])
        if r is None:
            return
        n = nets[r]
        if n["ssid"] in net.wifi_saved():
            self.busy("WI-FI", f"Connecting to {n['ssid'][:30]}")
            out = hw.run(["nmcli", "--wait", "45", "con", "up", "id", n["ssid"]], timeout=60)
            ok = "successfully activated" in out
            if ok:
                self.ui.message("WI-FI", ["Connected.", "", n["ssid"][:43]])
                return
        pw = None
        if n["secure"]:
            pw = self.ui.text_input("WI-FI PASSWORD", f"Password for {n['ssid'][:28]}:")
            if pw is None:
                return
        self.busy("WI-FI", f"Connecting to {n['ssid'][:30]}")
        ok, out = net.wifi_connect(n["ssid"], pw)
        if ok:
            self.ui.message("WI-FI", ["Connected!", "", n["ssid"][:43], "",
                                      "It will reconnect automatically."])
        else:
            self.ui.message("WI-FI: NOT CONNECTED", ["Could not connect.", "",
                                                     "Check the password (capitals matter).",
                                                     "Only 2.4 GHz networks work.", "", *wrap(out, limit=5)])

    def wifi_test(self):
        if not os.path.exists(nettest.FIX):
            self.ui.message("WI-FI TEST", ["This test is only for the built-in Wi-Fi.", "",
                                           "Did you just install an update?", "Restart first."])
            return
        if not online():
            self.ui.message("WI-FI TEST", ["Connect to Wi-Fi first."])
            return
        if not self.ui.confirm("WI-FI TEST", ["Downloads 65 MB in four parts and counts", "how often the Wi-Fi chip crashes, with",
                                              "the new driver change on and off.", "",
                                              "It takes about 3 minutes, at most 10.", "Nothing is installed."],
                               yes="A = start", no="B = cancel"):
            return
        self.wait_for_clock()
        last = [0.0]

        def prog(n, done, total):
            if time.monotonic() - last[0] > 0.4:
                last[0] = time.monotonic()
                self.ui.draw("WI-FI TEST", ["", f"Part {n} of {len(nettest.ROUNDS)}", "",
                                            f"{done / 1e6:.1f} / {total / 1e6:.1f} MB"], "Please wait")
        rows = nettest.run_test(prog)
        nettest.save(rows)
        self.ui.message("WI-FI TEST", [*nettest.lines(rows), "", "Saved on the card, in r36-logs."])

    def wifi_forget(self):
        saved = net.wifi_saved()
        if not saved:
            self.ui.message("SAVED NETWORKS", ["No saved networks."])
            return
        r = self.ui.menu("FORGET A NETWORK", saved)
        if r is not None and self.ui.confirm("FORGET?", ["", f"Forget {saved[r][:35]}?"]):
            net.wifi_forget(saved[r])

    # --- Bluetooth ------------------------------------------------------
    def bluetooth(self):
        if not net.bt_present():
            self.ui.message("BLUETOOTH", [
                "No Bluetooth adapter found.", "",
                "The R36 Ultra has no built-in Bluetooth",
                "(its RK915 chip is Wi-Fi only).", "",
                "Plug a USB Bluetooth adapter into the",
                "USB-C port with an OTG adapter, then",
                "open this menu again."])
            return
        idx = 0
        while True:
            r = self.ui.menu("BLUETOOTH", ["Find and pair a device", "Paired devices (remove)"], index=idx)
            if r is None:
                return
            idx = r
            if r == 0:
                self.busy("BLUETOOTH", "Searching for 12 seconds...", "Put your device in pairing mode.")
                devs = net.bt_scan()
                if not devs:
                    self.ui.message("BLUETOOTH", ["No devices found."])
                    continue
                c = self.ui.menu("CHOOSE A DEVICE", [f"{d['name'][:30]}" for d in devs])
                if c is None:
                    continue
                self.busy("BLUETOOTH", f"Pairing {devs[c]['name'][:30]}")
                ok, out = net.bt_pair(devs[c]["mac"])
                self.ui.message("BLUETOOTH", ["Paired and connected." if ok else "Pairing failed.", "",
                                              *wrap(out, limit=8)])
            else:
                devs = net.bt_paired()
                if not devs:
                    self.ui.message("BLUETOOTH", ["No paired devices."])
                    continue
                c = self.ui.menu("REMOVE A DEVICE", [d["name"][:40] for d in devs])
                if c is not None and self.ui.confirm("REMOVE?", ["", f"Remove {devs[c]['name'][:30]}?"]):
                    net.bt_remove(devs[c]["mac"])

    # --- Sound / display ------------------------------------------------
    def sound(self):
        idx = 0
        while True:
            mode = audio.get_mode()
            r = self.ui.menu("SOUND", [f"Volume: {audio.get_volume()}%", f"Output: {mode}", "Play a test sound"],
                             index=idx, header=["VOL+ / VOL- work everywhere."])
            if r is None:
                audio.save_mixer()
                return
            idx = r
            if r == 0:
                self.slider("SOUND", "Volume", audio.get_volume,
                            lambda d: audio.change_volume(5 * d), "VOL+ / VOL- also change it.")
            elif r == 1:
                choices = ["auto (headphones when plugged in)", "speaker", "headphones"]
                c = self.ui.menu("SOUND OUTPUT", choices, index=audio.MODES.index(mode))
                if c is not None:
                    audio.set_mode(audio.MODES[c])
                    audio.set_route(audio.route_for(audio.MODES[c], bool(self.ui.inp.jack_state())))
            else:
                tone = "/tmp/r36-tone.wav"
                if not os.path.exists(tone):
                    hw.make_tone(tone, 660, 1.2)
                self.busy("SOUND", "Playing a tone...")
                hw.play(tone)

    def display(self):
        def get():
            cur, mx = audio.brightness()
            return round(100 * cur / mx) if cur is not None else None
        self.slider("DISPLAY", "Brightness", get, lambda d: audio.change_brightness(0.05 * d),
                    "FN + VOL+/- also changes it.")

    # --- controls -------------------------------------------------------
    def controls(self):
        try:
            with open(CONTROLS) as f:
                cfg = {**CONTROL_DEFAULTS, **json.load(f)}
        except (OSError, ValueError):
            cfg = dict(CONTROL_DEFAULTS)

        def setter(key, step, lo, hi):
            def change(d):
                cfg[key] = max(lo, min(hi, cfg[key] + step * d))
                os.makedirs(os.path.dirname(CONTROLS), exist_ok=True)
                with open(CONTROLS + ".tmp", "w") as f:
                    json.dump(cfg, f)
                os.replace(CONTROLS + ".tmp", CONTROLS)
                if key == "deadzone" and os.path.exists(RETROARCH_CFG):
                    set_cfg_line(RETROARCH_CFG, "input_analog_deadzone", f"{cfg[key] / 100:.2f}")
            return change
        idx = 0
        while True:
            r = self.ui.menu("CONTROLS", [f"Pointer speed: {cfg['pointer_speed']}%",
                                          f"Stick deadzone: {cfg['deadzone']}%", "Reset to defaults"],
                             index=idx, header=["Pointer speed: how fast the stick moves",
                                                "the mouse pointer on the desktop.",
                                                "Deadzone: how far the stick must move",
                                                "before anything happens (desktop and",
                                                "games). Raise it if the pointer drifts."])
            if r is None:
                return
            idx = r
            if r == 0:
                self.slider("CONTROLS", "Pointer speed", lambda: cfg["pointer_speed"],
                            setter("pointer_speed", 5, 10, 100), "Try it on the desktop after.")
            elif r == 1:
                self.slider("CONTROLS", "Stick deadzone", lambda: cfg["deadzone"],
                            setter("deadzone", 1, 0, 50), "12% is the default.")
            else:
                cfg.update(CONTROL_DEFAULTS)
                setter("deadzone", 0, 0, 50)(0)

    # --- date & time ----------------------------------------------------
    def date_time(self):
        idx = 0
        while True:
            tz, auto = clock.status()
            now = datetime.datetime.now().astimezone().strftime("%a %d %b %Y  %H:%M")
            r = self.ui.menu("DATE & TIME", [f"Time zone: {tz}",
                                             f"Automatic time (internet): {'on' if auto else 'off'}",
                                             "Set date and time by hand"]
                             + ([f"24-hour clock: {'on' if clock.clock_24h() else 'off'}"] if DESKTOP else []),
                             index=idx, header=[now])
            if r is None:
                return
            idx = r
            if r == 0:
                self.pick_zone()
            elif r == 1:
                ok, out = clock.run("set-ntp", "false" if auto else "true")
                if not ok:
                    self.ui.message("DATE & TIME", wrap(out))
            elif r == 2:
                self.set_time_by_hand()
            else:
                clock.set_clock_24h(not clock.clock_24h())

    def pick_zone(self):
        groups = clock.group_zones(clock.zones())
        regions = sorted(groups)
        r = self.ui.menu("TIME ZONE: REGION", regions, footer="A = choose  B = back  L1/R1 = page")
        if r is None:
            return
        region = regions[r]
        name = region
        if groups[region]:
            places = groups[region]
            c = self.ui.menu(f"TIME ZONE: {region.upper()}", [p.replace("_", " ") for p in places],
                             footer="A = choose  B = back  L1/R1 = page")
            if c is None:
                return
            name = f"{region}/{places[c]}"
        ok, out = clock.run("set-timezone", name)
        self.ui.message("DATE & TIME", [f"Time zone set to {name}." if ok else "Could not set it:", "",
                                        *(wrap(out) if not ok else
                                          ["The taskbar clock shows it", "after the next restart."])])

    def set_time_by_hand(self):
        n = datetime.datetime.now()
        vals, field = [n.year, n.month, n.day, n.hour, n.minute], 0
        self.ui.flush()
        while True:
            text = f"{vals[0]:04d}-{vals[1]:02d}-{vals[2]:02d}   {vals[3]:02d}:{vals[4]:02d}"
            col = (0, 5, 8, 13, 16)[field]
            width = 4 if field == 0 else 2
            self.ui.draw("SET DATE & TIME", ["", "   " + text, "   " + " " * col + "^" * width, "",
                                             f"Changing: {clock.FIELDS[field]}", "",
                                             "This turns automatic time off."],
                         "UP/DOWN change  LEFT/RIGHT move  A save")
            k = self.ui.key()
            if k == LEFT:
                field = (field - 1) % 5
            elif k == RIGHT:
                field = (field + 1) % 5
            elif k in (ui.UP, ui.DOWN):
                vals = clock.adjust(vals, field, 1 if k == ui.UP else -1)
            elif k == B:
                return
            elif k == A:
                clock.run("set-ntp", "false")
                ok, out = clock.run("set-time", f"{vals[0]:04d}-{vals[1]:02d}-{vals[2]:02d} "
                                                f"{vals[3]:02d}:{vals[4]:02d}:00")
                if not ok:
                    self.ui.message("DATE & TIME", wrap(out))
                return

    # --- updates --------------------------------------------------------
    def updates(self):
        idx = 0
        while True:
            header = [f"This system: version {update.current_version()}"]
            r = self.ui.menu("UPDATES", ["Check for R36 Ultra updates", "Ubuntu security updates"],
                             index=idx, header=header)
            if r is None:
                return
            idx = r
            if not online():
                self.ui.message("UPDATES", ["Not connected to the internet.", "", "Connect to Wi-Fi first",
                                            "(Settings > Wi-Fi)."])
                continue
            self.wait_for_clock()
            if r == 0:
                self.r36_update()
            else:
                self.ubuntu_update()

    def wait_for_clock(self):
        if update.time_is_sane():
            return
        self.busy("UPDATES", "Setting the clock from the internet...")
        for _ in range(30):
            if update.time_is_sane():
                return
            time.sleep(1)

    def battery_ok(self):
        cap, st = battery()
        if cap is None or cap >= 30 or st in ("Charging", "Full"):
            return True
        self.ui.message("CHARGE FIRST", [f"Battery is at {cap}%.", "",
                                         "Plug in the charger or charge to",
                                         "at least 30% before updating."])
        return False

    def show_log(self, title):
        lines = []
        last = [0.0]

        def log(line):
            lines.append(line[:43])
            if time.monotonic() - last[0] > 0.3:
                last[0] = time.monotonic()
                self.ui.draw(title, lines[-15:], "Working... do not turn off")
        return log, lines

    def r36_update(self):
        self.busy("UPDATES", "Checking for a new version...")
        try:
            res = update.check()
        except update.UpdateError as e:
            self.ui.message("UPDATES", ["Could not check for updates.", "", *wrap(str(e))])
            return
        m = res["manifest"]
        if not res["available"]:
            self.ui.message("UPDATES", ["You have the latest version.", "", f"Version {res['current']}"])
            return
        size = m["payload"]["size"] / 1e6
        if not self.ui.confirm("UPDATE AVAILABLE", [f"New version:  {m['version']}",
                                                   f"This system:  {res['current']}",
                                                   f"Download:     {size:.1f} MB", "",
                                                   *wrap(m.get("notes", ""), limit=8)],
                               yes="A = download and install", no="B = not now"):
            return
        if not self.battery_ok():
            return
        last = [0.0]

        def prog(done, total):
            if time.monotonic() - last[0] > 0.4:
                last[0] = time.monotonic()
                pct = int(100 * done / total) if total else 0
                self.ui.draw("DOWNLOADING", ["", f"{pct}%   {done / 1e6:.1f} / {total / 1e6:.1f} MB", "",
                                             f"[{'#' * (pct // 5):<20}]"], "Keep Wi-Fi on")
        try:
            path = update.download(m, prog)
            log, _ = self.show_log("INSTALLING")
            update.install(m, path, log)
        except update.UpdateError as e:
            self.ui.message("UPDATE FAILED", ["Nothing was changed if this failed", "before installing.", "",
                                              *wrap(str(e))])
            return
        if self.ui.confirm("UPDATE INSTALLED", ["", f"Version {m['version']} is installed.", "",
                                                "Restart now to finish?"],
                           yes="A = restart now", no="B = later"):
            self.restart()

    def ubuntu_update(self):
        if not self.ui.confirm("UBUNTU UPDATES", ["Downloads security and bug fixes", "from Ubuntu's servers.", "",
                                                  "This can take 5 - 20 minutes.", "Keep the handheld charged."],
                               yes="A = start", no="B = cancel"):
            return
        if not self.battery_ok():
            return
        log, lines = self.show_log("UBUNTU UPDATES")
        try:
            update.apt_upgrade(log)
        except update.UpdateError as e:
            self.ui.message("UBUNTU UPDATES", ["Update stopped:", *wrap(str(e)), "", *lines[-6:]])
            return
        if os.path.exists("/run/reboot-required") or os.path.exists("/var/run/reboot-required"):
            if self.ui.confirm("UBUNTU UPDATES", ["Done. A restart is needed.", "", "Restart now?"],
                               yes="A = restart now", no="B = later"):
                self.restart()
        else:
            self.ui.message("UBUNTU UPDATES", ["Done. Everything is up to date."])

    # --- other ----------------------------------------------------------
    def selftest(self):
        env = dict(os.environ, R36_FROM_MENU="1")
        subprocess.run([sys.executable, "-m", "r36selftest.main"], env=env)
        os.makedirs(os.path.dirname(SELFTEST_DONE), exist_ok=True)
        open(SELFTEST_DONE, "w").close()
        # the self-test may re-attach the joystick driver (new input devices):
        # restart the hotkey service and this menu so both see the current ones
        hw.run(["systemctl", "restart", "r36-hotkeyd"])
        os.execv(sys.executable, [sys.executable, "-m", "r36menu.main"])

    def controller_test(self):
        """Live view of both sticks and every button. Hold START + SELECT to leave.
        A summary (min/max per axis, buttons seen) is saved to the SD card."""
        from evdev import ecodes as ec
        pad = self.ui.inp.pad
        if pad is None:
            self.ui.message("CONTROLLER TEST", ["No gamepad device found."])
            return
        axes = [("Left  X", ec.ABS_X), ("Left  Y", ec.ABS_Y), ("Right X", ec.ABS_RX), ("Right Y", ec.ABS_RY)]
        names = {ec.BTN_DPAD_UP: "UP", ec.BTN_DPAD_DOWN: "DOWN", ec.BTN_DPAD_LEFT: "LEFT",
                 ec.BTN_DPAD_RIGHT: "RIGHT", ec.BTN_EAST: "A", ec.BTN_SOUTH: "B", ec.BTN_NORTH: "X",
                 ec.BTN_WEST: "Y", ec.BTN_TL: "L1", ec.BTN_TR: "R1", ec.BTN_TL2: "L2", ec.BTN_TR2: "R2",
                 ec.BTN_THUMBL: "L3", ec.BTN_THUMBR: "R3", ec.BTN_SELECT: "SELECT", ec.BTN_START: "START",
                 ec.BTN_MODE: "FN"}
        lo = {c: 0 for _, c in axes}
        hi = {c: 0 for _, c in axes}
        seen = []
        try:
            amax = max(1, pad.absinfo(ec.ABS_X).max)
        except OSError:
            amax = 1800

        def bar(v):
            n = int(10 * max(-1.0, min(1.0, v / amax)))
            return ("-" * -n).rjust(10) + "|" + ("+" * n).ljust(10)
        self.ui.flush()
        exit_since = None
        while True:
            vals = {}
            for _, c in axes:
                try:
                    vals[c] = pad.absinfo(c).value
                except OSError:
                    vals[c] = 0
                lo[c], hi[c] = min(lo[c], vals[c]), max(hi[c], vals[c])
            try:
                held = [names.get(k, str(k)) for k in pad.active_keys() if k in names]
            except OSError:
                held = []
            for h in held:
                if h not in seen:
                    seen.append(h)
            lines = ["Move the sticks, press buttons.", "FN + A = vibrate", ""]
            for label, c in axes:
                lines.append(f"{label} {vals[c]:+5d} {bar(vals[c])}")
            lines += ["", "Held now: " + (" ".join(held) or "-"), "",
                      "Seen: " + " ".join(seen[:12]), "       " + " ".join(seen[12:])]
            self.ui.draw("CONTROLLER TEST", lines, "Hold START + SELECT for 1 s to leave")
            if "FN" in held and "A" in held and time.monotonic() - getattr(self, "_rumbled", 0) > 2:
                self._rumbled = time.monotonic()
                try:
                    self.ui.inp.rumble(700)
                except Exception:  # noqa: BLE001
                    pass
            if "START" in held and "SELECT" in held:
                exit_since = exit_since or time.monotonic()
                if time.monotonic() - exit_since > 1.0:
                    break
            else:
                exit_since = None
            self.ui.inp.flush()
            time.sleep(0.05)
        try:
            os.makedirs("/boot/firmware/r36-logs", exist_ok=True)
            stamp = time.strftime("%Y%m%d-%H%M%S")
            with open(f"/boot/firmware/r36-logs/controller-{stamp}.txt", "w") as f:
                for label, c in axes:
                    f.write(f"{label}: min {lo[c]} max {hi[c]} (range -{amax}..{amax})\n")
                f.write("buttons seen: " + " ".join(seen) + "\n")
            os.sync()
        except OSError:
            pass
        self.ui.flush()

    def sysinfo(self):
        cap, st = battery()
        mem = hw.run(["free", "-m"]).splitlines()
        memline = mem[1].split() if len(mem) > 1 else []
        disk = hw.run(["df", "-h", "/"]).splitlines()[-1].split()
        temp = hw.read("/sys/class/thermal/thermal_zone0/temp", "0")
        ips = hw.run(["hostname", "-I"]).split()
        lines = [f"Version:  {update.current_version()}",
                 f"Kernel:   {os.uname().release}",
                 f"Battery:  {cap}%  {st}",
                 f"Memory:   {memline[2] if memline else '?'} MB used of {memline[1] if memline else '?'} MB",
                 f"Storage:  {disk[2]} used, {disk[3]} free" if len(disk) > 3 else "Storage: ?",
                 f"CPU temp: {int(temp) // 1000 if temp.isdigit() else '?'} C",
                 f"Uptime:   {hw.run(['uptime', '-p'])[3:]}",
                 "Address:  " + (", ".join(ips[:2]) or "-"), "",
                 f"Remote login (SSH): {'on' if net.ssh_on() else 'off'}"]
        self.ui.message("SYSTEM INFORMATION", lines)

    def restart(self):
        self.ui.draw("RESTARTING", ["", "Restarting..."])
        os.sync()
        hw.run(["systemctl", "reboot"])
        time.sleep(30)

    def power(self):
        r = self.ui.menu("POWER", ["Restart", "Power off", "Back"])
        if r == 0:
            self.restart()
        elif r == 1:
            self.ui.draw("POWERING OFF", ["", "Wait until the screen goes dark."])
            os.sync()
            hw.run(["systemctl", "poweroff"])
            time.sleep(30)


DESKTOP = False


def set_cfg_line(path, key, value):
    """Set `key = "value"` in a RetroArch-style config file, adding the line if missing."""
    with open(path) as f:
        lines = [ln for ln in f.read().splitlines() if not ln.startswith(key + " ")]
    lines.append(f'{key} = "{value}"')
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


def set_process_name(name):
    """Shown in /proc/<pid>/comm; r36-padd releases the gamepad while it runs."""
    try:
        import ctypes
        ctypes.CDLL(None).prctl(15, name.encode()[:15], 0, 0, 0)   # PR_SET_NAME
    except (OSError, AttributeError):
        pass


def main():
    global DESKTOP
    if "--desktop" in sys.argv:
        DESKTOP = True
        os.environ["R36_TTY"] = "/dev/tty"
        set_process_name("r36-settings")
    m = Menu()
    orig_key = m.ui.key

    def key(timeout=None):
        k = orig_key(timeout)
        if k == ui.POWER:
            m.power()
            return -1          # not a real button: the current screen just redraws
        return k
    m.ui.key = key
    m.run()


if __name__ == "__main__":
    main()
