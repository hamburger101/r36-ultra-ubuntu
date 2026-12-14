#!/usr/bin/env bash
# Build the whole Stage 2 bring-up image and test it in the emulator.
# Usage (inside WSL, as root):  bash build/build-bringup.sh     (REUSE=0 for a clean kernel tree)
set -euo pipefail
B="$(cd "$(dirname "$0")" && pwd)"
REUSE="${REUSE:-1}" bash "$B/30-build-kernel.sh"
bash "$B/40-build-rootfs.sh"
bash "$B/50-assemble-image.sh"
bash "$B/35-usb-wifi-report.sh"
bash "$B/60-qemu-smoke-test.sh"
