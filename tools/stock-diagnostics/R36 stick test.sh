#!/bin/bash
# Original (stock) system, from Ports: records how it reads both sticks, about 27 seconds.
# Changes no settings; writes one file, r36-sticks.txt, next to this script.
D="$(cd "$(dirname "$0")" && pwd)"
cp "$D/r36-stick-probe.bin" /tmp/r36-stick-probe && chmod +x /tmp/r36-stick-probe
{ date; uname -a; /tmp/r36-stick-probe; echo "exit=$?"; } > "$D/r36-sticks.txt" 2>&1
rm -f /tmp/r36-stick-probe
sync
sleep 1
