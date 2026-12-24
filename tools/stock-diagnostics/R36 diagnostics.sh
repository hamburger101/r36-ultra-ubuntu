#!/bin/bash
# R36 Ultra diagnostics (v2) for the ORIGINAL (stock EmuELEC) system, run from Ports.
# It only READS system state (no settings are changed) and writes one file,
# r36-diagnostics.txt, next to this script. About 35 seconds; follow the
# on-screen prompts. Used to make the left stick work in R36 Ultra Ubuntu.
D="$(cd "$(dirname "$0")" && pwd)"
O="$D/r36-diagnostics.txt"
T=/dev/tty0
IIO=$(ls -d /sys/bus/iio/devices/iio:device* 2>/dev/null | head -1)
EV=$(awk '/^N: Name="gamepad"/{g=1} g&&/^H:/{for(i=1;i<=NF;i++) if($i~/^event/){print $i; exit}}' /proc/bus/input/devices)
say() { printf '\033c\n\n\n   %s\n\n   %s\n' "$1" "$2" > $T 2>/dev/null; }
sample() {   # $1 = phase label, $2 = seconds
  local n=$(( $2 * 20 ))
  for i in $(seq $n); do
    line="$1 $i"
    for c in 0 1 2 3 4 5; do line="$line $(cat "$IIO/in_voltage${c}_raw" 2>/dev/null)"; done
    echo "$line"
    sleep 0.05
  done
}
{
  echo "== v2 $(date)"; uname -a
  echo "== filesystems"; grep -E "debugfs" /proc/filesystems
  echo "== gamepad event device: $EV"
  echo "== input"; cat /proc/bus/input/devices
  [ -n "$EV" ] && { cat /dev/input/$EV > "$D/ev.bin" & CATPID=$!; }
  say "R36 DIAGNOSTICS" "Get ready - do not touch the sticks"; sleep 3
  say "Move ONLY the LEFT stick" "in big circles (10 seconds)"
  echo "== phase LEFT"; sample LEFT 10
  say "Let go. Now move ONLY the RIGHT stick" "in big circles (10 seconds)"
  echo "== phase RIGHT"; sample RIGHT 10
  say "Let go of both sticks" "(5 seconds)"
  echo "== phase IDLE"; sample IDLE 5
  [ -n "$CATPID" ] && kill $CATPID
  echo "== gamepad events (24-byte input_event per line, hex)"
  od -An -tx1 -v -w24 "$D/ev.bin" 2>&1 | head -3000
  rm -f "$D/ev.bin"
  echo "== done"
} > "$O" 2>&1
say "Done - thank you!" "Returning to the menu"; sleep 2
sync
