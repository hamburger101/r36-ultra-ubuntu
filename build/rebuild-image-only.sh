#!/usr/bin/env bash
# Rebuild root filesystem + image + emulator test, reusing the built kernel.
set -euo pipefail
B="$(cd "$(dirname "$0")" && pwd)"
bash "$B/40-build-rootfs.sh"
bash "$B/50-assemble-image.sh"
bash "$B/60-qemu-smoke-test.sh"
