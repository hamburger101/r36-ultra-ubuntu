"""R36 Ultra OS updates from the project's public GitHub releases.

How an update is trusted:
  1. r36-update.json (the manifest) and r36-update.json.sig are downloaded
     from https://github.com/<repo>/releases/latest/download/.
  2. The signature is checked with the Ed25519 public key baked into the
     image (/etc/r36/update-signing.pem). Only the project's private key,
     which never leaves the build PC, can make a valid signature.
  3. The manifest names the payload file and its SHA-256; the payload is
     downloaded and must match exactly.
  4. Only a newer version for this device ("r36ultra") is accepted.
The payload is unpacked with tarfile's 'data' filter (no absolute paths,
no '..', no device files) and its signed apply.sh installs it.

Ubuntu's own package updates come separately from Ubuntu's servers (apt).

Command line:  r36-update check | install | status | apt
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request

CONF = "/etc/r36/update.conf"
PUBKEY = "/etc/r36/update-signing.pem"
RELEASE = "/etc/r36-release"
CACHE = "/var/cache/r36-update"
STATE = "/run/r36-update"
DEVICE = "r36ultra"
MANIFEST = "r36-update.json"
NAME_RE = re.compile(r"^[A-Za-z0-9._-]{1,100}$")
VERSION_RE = re.compile(r"^\d{1,4}(\.\d{1,4}){1,5}$")
UA = "r36-update/1 (+https://github.com)"


class UpdateError(Exception):
    pass


# --- small helpers (pure; unit-tested) ---------------------------------
def parse_kv(text):
    out = {}
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        out[k.strip()] = v.strip().strip('"')
    return out


def parse_version(v):
    if not isinstance(v, str) or not VERSION_RE.match(v):
        raise UpdateError(f"bad version string {v!r}")
    return tuple(int(x) for x in v.split("."))


def is_newer(candidate, current):
    return parse_version(candidate) > parse_version(current)


def validate_manifest(m):
    if not isinstance(m, dict):
        raise UpdateError("manifest is not an object")
    if m.get("device") != DEVICE:
        raise UpdateError(f"update is for device {m.get('device')!r}, not {DEVICE}")
    parse_version(m.get("version"))
    p = m.get("payload")
    if not isinstance(p, dict):
        raise UpdateError("manifest has no payload")
    if not NAME_RE.match(str(p.get("name", ""))):
        raise UpdateError("bad payload name")
    if not re.fullmatch(r"[0-9a-f]{64}", str(p.get("sha256", ""))):
        raise UpdateError("bad payload sha256")
    if not isinstance(p.get("size"), int) or not 0 < p["size"] < 2_000_000_000:
        raise UpdateError("bad payload size")
    return m


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# --- configuration -------------------------------------------------------
def config():
    try:
        with open(CONF) as f:
            c = parse_kv(f.read())
    except OSError:
        c = {}
    if os.environ.get("R36_UPDATE_BASE_URL"):
        c["BASE_URL"] = os.environ["R36_UPDATE_BASE_URL"]
    return c


def base_url(c=None):
    c = c or config()
    if c.get("BASE_URL"):
        return c["BASE_URL"].rstrip("/")
    repo = c.get("REPO", "")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*", repo):
        raise UpdateError("no update repository configured (/etc/r36/update.conf)")
    return f"https://github.com/{repo}/releases/latest/download"


def current_version():
    try:
        with open(RELEASE) as f:
            return parse_kv(f.read()).get("VERSION", "0.0")
    except OSError:
        return "0.0"


# --- network -------------------------------------------------------------
def fetch(url, dest, progress=None, timeout=30, limit=2_000_000_000):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r, open(dest, "wb") as f:
            total = int(r.headers.get("Content-Length") or 0)
            done = 0
            while True:
                chunk = r.read(1 << 16)
                if not chunk:
                    break
                done += len(chunk)
                if done > limit:
                    raise UpdateError("download larger than expected")
                f.write(chunk)
                if progress:
                    progress(done, total)
    except UpdateError:
        raise
    except Exception as e:  # noqa: BLE001
        code = getattr(e, "code", None)
        if code == 404:
            raise UpdateError("no update has been published yet") from e
        raise UpdateError(f"download failed: {e}") from e


def verify_signature(data_path, sig_path, pubkey=PUBKEY):
    if not os.path.exists(pubkey):
        raise UpdateError("update signing key missing from this system")
    p = subprocess.run(["openssl", "pkeyutl", "-verify", "-pubin", "-inkey", pubkey, "-rawin",
                        "-in", data_path, "-sigfile", sig_path], capture_output=True, text=True)
    if p.returncode != 0 or "Verified Successfully" not in (p.stdout + p.stderr):
        raise UpdateError("SIGNATURE CHECK FAILED - update rejected")


def time_is_sane():
    # HTTPS needs a correct clock; the build date is a safe lower bound.
    return time.time() > 1_790_000_000      # 2026-09


def check(pubkey=PUBKEY):
    """Return {'available': bool, 'current': v, 'manifest': {...}}."""
    cur = current_version()
    url = base_url()
    os.makedirs(CACHE, exist_ok=True)
    tmp = tempfile.mkdtemp(dir=CACHE)
    try:
        man, sig = os.path.join(tmp, MANIFEST), os.path.join(tmp, MANIFEST + ".sig")
        fetch(f"{url}/{MANIFEST}", man, limit=1_000_000)
        fetch(f"{url}/{MANIFEST}.sig", sig, limit=4096)
        verify_signature(man, sig, pubkey)
        with open(man) as f:
            m = validate_manifest(json.load(f))
        shutil.copy(man, os.path.join(CACHE, MANIFEST))
        shutil.copy(sig, os.path.join(CACHE, MANIFEST + ".sig"))
        res = {"available": is_newer(m["version"], cur), "current": cur, "manifest": m}
        os.makedirs(STATE, exist_ok=True)
        with open(os.path.join(STATE, "status.json"), "w") as f:
            json.dump({"available": res["available"], "current": cur, "version": m["version"],
                       "checked": int(time.time())}, f)
        return res
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def download(m, progress=None):
    p = m["payload"]
    dest = os.path.join(CACHE, p["name"])
    if not (os.path.exists(dest) and os.path.getsize(dest) == p["size"] and sha256_file(dest) == p["sha256"]):
        part = dest + ".part"
        fetch(f"{base_url()}/{p['name']}", part, progress=progress, limit=p["size"])
        if os.path.getsize(part) != p["size"] or sha256_file(part) != p["sha256"]:
            os.unlink(part)
            raise UpdateError("downloaded file is damaged (checksum mismatch) - try again")
        os.replace(part, dest)
    return dest


def install(m, payload, log=print):
    """Unpack the verified payload and run its signed apply.sh."""
    if sha256_file(payload) != m["payload"]["sha256"]:
        raise UpdateError("payload checksum mismatch")
    stage = os.path.join(CACHE, "stage")
    shutil.rmtree(stage, ignore_errors=True)
    os.makedirs(stage)
    with tarfile.open(payload, "r:*") as t:
        t.extractall(stage, filter="data")
    script = os.path.join(stage, "apply.sh")
    if not os.path.exists(script):
        raise UpdateError("update has no apply.sh")
    env = dict(os.environ, R36_STAGE=stage, R36_NEW_VERSION=m["version"],
               DEBIAN_FRONTEND="noninteractive", PATH="/usr/sbin:/usr/bin:/sbin:/bin")
    p = subprocess.Popen(["/bin/bash", script], env=env, stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, text=True)
    lines = []
    for line in p.stdout:
        line = line.rstrip()
        lines.append(line)
        log(line)
    rc = p.wait()
    os.makedirs("/var/log", exist_ok=True)
    with open("/var/log/r36-update.log", "a") as f:
        f.write(f"\n=== {time.strftime('%F %T')} install {m['version']} rc={rc}\n" + "\n".join(lines) + "\n")
    if rc != 0:
        raise UpdateError(f"update script failed (code {rc}); details in /var/log/r36-update.log")
    with open(RELEASE + ".new", "w") as f:
        f.write(f"VERSION={m['version']}\nNAME=\"R36 Ultra Ubuntu\"\n")
    os.replace(RELEASE + ".new", RELEASE)
    shutil.rmtree(stage, ignore_errors=True)
    for fn in os.listdir(CACHE):
        if fn.endswith((".tar.xz", ".part")):
            os.unlink(os.path.join(CACHE, fn))
    try:
        os.unlink(os.path.join(STATE, "status.json"))
    except OSError:
        pass
    os.sync()


def apt_upgrade(log=print):
    """Ubuntu security/bug-fix updates from Ubuntu's servers (kernel stays held)."""
    env = dict(os.environ, DEBIAN_FRONTEND="noninteractive")
    for cmd in (["apt-get", "update"],
                ["apt-get", "-y", "-o", "Dpkg::Options::=--force-confold", "upgrade"],
                ["apt-get", "-y", "autoremove"], ["apt-get", "clean"]):
        log("$ " + " ".join(cmd))
        p = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        for line in p.stdout:
            log(line.rstrip())
        if p.wait() != 0:
            raise UpdateError(f"{cmd[1]} failed")


def main(argv=None):
    argv = argv or sys.argv[1:]
    cmd = argv[0] if argv else "status"
    try:
        if cmd == "status":
            print(f"version {current_version()}  source {base_url()}")
        elif cmd == "check":
            r = check()
            m = r["manifest"]
            print(f"current {r['current']}  latest {m['version']}  "
                  + ("UPDATE AVAILABLE" if r["available"] else "up to date"))
            return 10 if r["available"] else 0
        elif cmd == "install":
            r = check()
            if not r["available"]:
                print("already up to date")
                return 0
            path = download(r["manifest"])
            install(r["manifest"], path)
            print(f"installed {r['manifest']['version']} - restart to finish")
        elif cmd == "apt":
            apt_upgrade()
        else:
            print(__doc__)
            return 2
    except UpdateError as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
