#!/usr/bin/env bash
# Stage 2 — extra pinned sources needed for the kernel build.
set -euo pipefail
PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
SRC="$WORK/sources"
cd "$SRC"
# rocknix-joypad: same commit + sha256 as ROCKNIX packages/linux-drivers/rocknix-joypad/package.mk
JP_VER=ac1be0fa0c4e1f7feb9a900fc428d7ac6014029c
JP_SHA=fe66820546d4477a01c52363c11d2bd471eb36d036b8cc652f7ab8e123d294c9
f="rocknix-joypad-$JP_VER.tar.gz"
[[ -f $f ]] || curl -fL -o "$f" "https://github.com/ROCKNIX/rocknix-joypad/archive/$JP_VER.tar.gz"
echo "$JP_SHA  $f" | sha256sum -c -
rm -rf rocknix-joypad && mkdir rocknix-joypad && tar -xzf "$f" -C rocknix-joypad --strip-components=1
grep -q "^rocknix-joypad " PINNED.txt || echo "rocknix-joypad https://github.com/ROCKNIX/rocknix-joypad $JP_VER sha256=$JP_SHA" >> PINNED.txt
cp PINNED.txt "$PROJ/docs/PINNED-sources.txt"
ls rocknix-joypad
