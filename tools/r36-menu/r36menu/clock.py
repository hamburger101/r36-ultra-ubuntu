"""Date, time and time zone for R36 Settings (systemd's timedatectl does the work;
the RK817 chip keeps the time while the handheld is off)."""
import calendar
import subprocess

FIELDS = ("Year", "Month", "Day", "Hour", "Minute")


def run(*args):
    p = subprocess.run(["timedatectl", *args], capture_output=True, text=True)
    return p.returncode == 0, (p.stdout or p.stderr).strip()


def status():
    """(time zone, automatic time on?) as timedatectl reports them."""
    ok, out = run("show", "-p", "Timezone", "-p", "NTP", "--value")
    lines = out.splitlines() if ok else []
    return (lines[0] if lines else "UTC"), (len(lines) > 1 and lines[1] == "yes")


def zones():
    ok, out = run("list-timezones")
    return out.splitlines() if ok else ["UTC"]


def group_zones(names):
    """Time zone names -> {region: [rest]}; zones without a region (UTC) map to []."""
    groups = {}
    for n in names:
        region, _, rest = n.partition("/")
        groups.setdefault(region, [])
        if rest:
            groups[region].append(rest)
    return groups


def adjust(vals, field, step):
    """Change one of [year, month, day, hour, minute] by step, wrapping inside its range
    and keeping the day valid for the month."""
    v = list(vals)
    if field == 0:
        v[0] = max(2024, min(2099, v[0] + step))
    elif field == 1:
        v[1] = (v[1] - 1 + step) % 12 + 1
    elif field == 2:
        v[2] = (v[2] - 1 + step) % calendar.monthrange(v[0], v[1])[1] + 1
    elif field == 3:
        v[3] = (v[3] + step) % 24
    else:
        v[4] = (v[4] + step) % 60
    v[2] = min(v[2], calendar.monthrange(v[0], v[1])[1])
    return v
