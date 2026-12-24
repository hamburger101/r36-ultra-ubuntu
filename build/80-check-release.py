#!/usr/bin/env python3
"""After publishing: fetch the newest GitHub release the way the handheld does.
Checks signature, device, version (must be ../VERSION) and the package checksum."""
import os
import sys
import tempfile

P = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [P + "/tools/r36-menu", P + "/tools/r36-selftest"]
from r36menu import update  # noqa: E402

want = open(P + "/VERSION").read().strip()
etc = P + "/rootfs/bringup-overlay/etc/r36"
with tempfile.TemporaryDirectory() as t:
    update.CACHE, update.STATE, update.RELEASE = t + "/cache", t + "/run", t + "/rel"
    update.CONF = etc + "/update.conf"
    with open(update.RELEASE, "w") as f:
        f.write("VERSION=1.0\n")
    m = update.check(pubkey=etc + "/update-signing.pem")["manifest"]
    if m["version"] != want:
        sys.exit(f"ERROR: GitHub offers {m['version']}, expected {want}")
    p = update.download(m)
    print(f"ok: {want} is published, signature and checksum fit ({os.path.getsize(p)} bytes)")
