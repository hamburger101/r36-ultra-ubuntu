"""Wi-Fi test for the built-in RK915 chip. Downloads one 16 MB file four times, with the
driver's fix (kernel/patches/rk915-0002) on, off, on, off, and counts the chip's crashes."""
import os
import time
import urllib.request

from r36selftest.hw import run

from .update import UA

URL = ("https://github.com/hamburger101/r36-ultra-ubuntu/releases/download/"
       "v2026.12.15.21/r36-update-2026.12.15.21.tar.xz")
FIX = "/sys/module/rk915/parameters/r36_fix"
LOGS = "/boot/firmware/r36-logs"
ROUNDS = (1, 0, 1, 0)
LIMIT = 120         # seconds per download
PAUSE = 10          # a crash just after the download still counts, and Wi-Fi can recover


def set_fix(on):
    with open(FIX, "w") as f:
        f.write(f"{on}\n")


def crashes():
    return run(["journalctl", "-k", "-b", "-o", "cat", "--no-pager"]).count("fw error recovery (")


def download(progress):
    """(bytes, seconds, problem or '')"""
    start, done, total, problem = time.monotonic(), 0, 0, ""
    try:
        req = urllib.request.Request(URL, headers={"User-Agent": UA})
        with urllib.request.urlopen(req, timeout=30) as r:
            total = int(r.headers.get("Content-Length") or 0)
            while chunk := r.read(1 << 16):
                done += len(chunk)
                progress(done, total)
                if time.monotonic() - start > LIMIT:
                    break
    except Exception as e:  # noqa: BLE001  a broken connection is a result here
        problem = type(e).__name__
    if not problem and (done < total or not done):
        problem = "not finished"
    return done, time.monotonic() - start, problem


def run_test(progress):
    rows = []
    try:
        for n, fix in enumerate(ROUNDS, 1):
            set_fix(fix)
            before = crashes()
            done, secs, problem = download(lambda d, t, n=n: progress(n, d, t))
            time.sleep(PAUSE)
            rows.append((fix, done, secs, crashes() - before, problem))
    finally:
        set_fix(1)
    return rows


def lines(rows):
    out = []
    for fix, done, secs, n, problem in rows:
        out.append(f"{'New' if fix else 'Old'}: {n:2} crashes {secs:4.0f} s {done / 1000 / max(secs, 1):5.0f} kB/s"
                   + (" *" if problem else ""))
    if any(r[4] for r in rows):
        out.append("* the download did not finish")
    return out


def save(rows):
    path = os.path.join(LOGS, time.strftime("wifi-test-%Y%m%d-%H%M%S.txt"))
    with open(path, "w") as f:
        f.write("\n".join([run(["uname", "-r"]).strip(), *lines(rows), *map(str, rows)]) + "\n")
        f.flush()
        os.fsync(f.fileno())
    return path
