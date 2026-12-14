#!/usr/bin/env bash
# Stage 1 — install build tools inside WSL Ubuntu 26.04.
# Run as root:  wsl -d Ubuntu-26.04 -u root -- bash build/00-setup-host.sh
# This only installs packages inside the WSL distro. It touches no disks.
set -euo pipefail

need_gb=30
avail_gb=$(df -BG --output=avail / | tail -1 | tr -dc '0-9')
echo "WSL root free space: ${avail_gb} GB (need ${need_gb} GB)"
if (( avail_gb < need_gb )); then
  echo "ERROR: not enough space inside WSL. Stopping." >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  build-essential bc bison flex libssl-dev libelf-dev libncurses-dev dwarves \
  cpio kmod rsync python3 python3-pip python3-pytest python3-evdev \
  gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu \
  device-tree-compiler u-boot-tools \
  mmdebstrap qemu-user qemu-user-binfmt qemu-system-arm \
  genimage mtools dosfstools e2fsprogs fdisk \
  gnu-coreutils arch-test \
  git curl ca-certificates xz-utils zstd file binwalk dpkg-dev debhelper \
  debian-archive-keyring ubuntu-keyring

echo
echo "Tool versions:"
aarch64-linux-gnu-gcc --version | head -1
dtc --version
mmdebstrap --version
genimage --version 2>&1 | head -1 || true
echo "binfmt aarch64: $(cat /proc/sys/fs/binfmt_misc/qemu-aarch64 2>/dev/null | head -1 || echo 'not registered')"
