#!/bin/bash
# Original (stock) system, from Ports: vibrates three times, about 11 seconds.
# Changes no settings; writes one file, r36-rumble.txt, next to this script.
D="$(cd "$(dirname "$0")" && pwd)"
cp "$D/r36-rumble-test.bin" /tmp/r36-rumble-test && chmod +x /tmp/r36-rumble-test
{ date; uname -a; /tmp/r36-rumble-test; echo "exit=$?"; dmesg | tail -15; } > "$D/r36-rumble.txt" 2>&1
rm -f /tmp/r36-rumble-test
sync
sleep 1
