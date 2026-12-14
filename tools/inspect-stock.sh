#!/bin/sh
# R36 Ultra — READ-ONLY inspection of the stock firmware (EmuELEC on eMMC).
#
# Runs on the handheld over SSH; everything is printed to stdout, which the
# PC-side wrapper (tools/Inspect-Stock.ps1) saves on the PC. This script
# creates, modifies and deletes NOTHING on the device:
#   * only cat / ls / dmesg / grep / od / base64 / amixer (listing) are used
#   * no dd, no mount/umount, no redirection into files, no rm/mv/cp
#   * the eMMC bootloader area is NOT read (published files answered that)
# Plain POSIX sh (busybox compatible).

sec() { echo; echo "######## $*"; }
show() { for f in "$@"; do [ -r "$f" ] && { echo "--- $f"; cat "$f" 2>/dev/null; echo; }; done; }
dt_str() { [ -r "$1" ] && tr '\0' ' ' < "$1"; echo; }

sec "IDENTITY"
date; uname -a
show /etc/os-release /proc/version
echo "model: $(dt_str /proc/device-tree/model)"
echo "compatible: $(dt_str /proc/device-tree/compatible)"

sec "BOOT"
show /proc/cmdline
dmesg 2>/dev/null | head -60

sec "CPU / MEMORY"
show /proc/cpuinfo /proc/meminfo
ls /sys/devices/system/cpu/cpu0/cpufreq/ 2>/dev/null && show /sys/devices/system/cpu/cpu0/cpufreq/scaling_available_frequencies /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor

sec "STORAGE (listing only)"
show /proc/partitions
ls -l /dev/mmcblk* 2>/dev/null
for h in /sys/class/mmc_host/*/mmc*; do
  [ -d "$h" ] || continue
  echo "--- $h"
  for a in type name manfid oemid date serial cid; do [ -r "$h/$a" ] && echo "$a=$(cat "$h/$a")"; done
done
readlink -f /sys/class/mmc_host/* 2>/dev/null
mount 2>/dev/null

sec "STOCK DTB FILES (base64)"
for d in /flash /boot /storage/.config; do
  for f in "$d"/*.dtb; do
    [ -r "$f" ] || continue
    echo "=== BEGIN-DTB $f $(wc -c < "$f")"
    base64 "$f" 2>/dev/null
    echo "=== END-DTB $f"
  done
done
ls -la /flash /boot 2>/dev/null
show /flash/boot.ini /flash/extlinux/extlinux.conf /boot/boot.ini
if [ -r /sys/firmware/fdt ]; then
  echo "=== BEGIN-DTB /sys/firmware/fdt (live)"
  base64 /sys/firmware/fdt
  echo "=== END-DTB /sys/firmware/fdt"
fi

sec "GPIO IN USE"
show /sys/kernel/debug/gpio
ls /sys/class/gpio 2>/dev/null

sec "INPUT DEVICES"
show /proc/bus/input/devices
ls -l /dev/input/ /dev/input/by-path 2>/dev/null

sec "DISPLAY"
for f in /sys/class/drm/*/modes /sys/class/drm/*/status /sys/class/graphics/fb0/modes /sys/class/graphics/fb0/virtual_size /sys/class/graphics/fb0/bits_per_pixel; do show "$f"; done
show /sys/class/backlight/*/max_brightness /sys/class/backlight/*/brightness

sec "AUDIO"
show /proc/asound/cards /proc/asound/pcm
command -v amixer >/dev/null && { amixer -c 0 scontrols; amixer -c 0 contents; }

sec "WIFI / SDIO"
for d in /sys/bus/sdio/devices/*; do
  [ -d "$d" ] || continue
  echo "--- $d"; for a in vendor device class uevent; do [ -r "$d/$a" ] && echo "$a: $(cat "$d/$a")"; done
done
show /proc/modules
ls /sys/class/net 2>/dev/null
ls /lib/firmware /usr/lib/firmware 2>/dev/null | grep -iE 'rk915|ssv|sv6|wifi|wlan'
dmesg 2>/dev/null | grep -iE 'rk915|sdio|wlan|wifi|mmc1' | head -40

sec "POWER / BATTERY / USB"
for p in /sys/class/power_supply/*; do show "$p/uevent"; done
show /sys/class/extcon/*/state
ls /sys/class/udc 2>/dev/null; dmesg 2>/dev/null | grep -iE 'otg|dwc2|usb' | head -20

sec "FULL DMESG"
dmesg 2>/dev/null

sec "INPUT EVENT CAPTURE"
# Find the gamepad event node and record raw events (read-only) while the
# user presses every button and moves both sticks. Ctrl-C is not needed: the
# capture stops by itself after CAPTURE_SECONDS.
CAPTURE_SECONDS=${CAPTURE_SECONDS:-60}
for ev in /sys/class/input/event*; do
  n=$(cat "$ev/device/name" 2>/dev/null)
  echo "$(basename "$ev"): $n"
done
pad=""
for ev in /sys/class/input/event*; do
  n=$(cat "$ev/device/name" 2>/dev/null)
  case "$n" in *[Gg]amepad*|*joypad*|*[Jj]oystick*) pad=$(basename "$ev"); break;; esac
done
keys=""
for ev in /sys/class/input/event*; do
  n=$(cat "$ev/device/name" 2>/dev/null)
  case "$n" in *adc-keys*|*rk8*pwrkey*|*gpio-keys*|*vol*) keys="$keys $(basename "$ev")";; esac
done
echo "gamepad=$pad other-keys=$keys"
if [ -n "$pad" ]; then
  echo ">>> NOW: press every button once (D-pad, A B X Y, L1 R1 L2 R2, L3 R3, Select Start FN, Vol+ Vol-),"
  echo ">>> then move each stick fully up, down, left, right and in a circle. You have $CAPTURE_SECONDS seconds."
  for e in $pad $keys; do
    ( timeout "$CAPTURE_SECONDS" od -An -v -tx1 -w24 "/dev/input/$e" 2>/dev/null | sed "s/^/EV $e /" ) &
  done
  wait
  echo ">>> capture finished"
fi
sec "END"
