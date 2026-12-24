#!/usr/bin/env bash
# Stage 2 — assemble the flashable bring-up image FILE (no disks touched).
#
# Card layout (512-byte sectors):
#   sector 0            MBR partition table, disk signature 0x36ab1e01
#   sector 64    (32K)  idbloader.img  (Rockchip DDR init + miniloader)
#   sector 2048  (1M)   32 KiB U-Boot environment area — left EMPTY
#   sector 16384 (8M)   uboot.img      (U-Boot 2017.09 R36 Ultra build)
#   sector 24576 (12M)  trust.img      (ARM Trusted Firmware + OP-TEE)
#   p1 at 16 MiB        BOOT   FAT32 256 MiB: boot.ini, Image, DTB, r36-logs/
#   p2 after BOOT       ROOTFS ext4 (grown to fill the card at first boot)
set -euo pipefail
PROJ="${PROJ:-/mnt/c/Users/ADMIN/Documents/R36-Ubuntu}"
WORK="${WORK:-$HOME/r36-build}"
if [[ ${DESKTOP:-0} == 1 ]]; then RF="$WORK/rootfs-desktop"; KIND=desktop; else RF="$WORK/rootfs-bringup"; KIND=bringup; fi
UB="$WORK/sources/arkos4clone/uboot"
IMG="$WORK/image"
NAME="r36ultra-$KIND-$(date +%Y%m%d)"
source "$PROJ/build/lib-space.sh"
check_space $([[ $KIND == desktop ]] && echo 9 || echo 5)

# bootloader files must be exactly the pinned, checksummed ones
declare -A SUM=(
  [idbloader.img]=44300348
  [uboot.img]=fefd7387
  [trust.img]=6377ae2f
)
for f in "${!SUM[@]}"; do
  s=$(sha256sum "$UB/$f" | cut -c1-8)
  [[ $s == "${SUM[$f]}" ]] || { echo "ERROR: $f checksum $s != pinned ${SUM[$f]}"; exit 1; }
done
echo "== bootloader files match pinned checksums"

rm -rf "$IMG" && mkdir -p "$IMG/in" "$IMG/out" "$IMG/tmp"
cp "$UB/idbloader.img" "$UB/uboot.img" "$UB/trust.img" "$IMG/in/"

# BOOT partition content = rootfs /boot/firmware (kernel hook put Image + DTB there)
install -m 644 "$PROJ/rootfs/boot.ini" "$RF/boot/firmware/boot.ini"
mkdir -p "$RF/boot/firmware/r36-logs"
printf 'Test reports from the R36 Ultra appear in this folder.\r\n' > "$RF/boot/firmware/r36-logs/README.txt"
for f in Image rk3326-r36ultra.dtb boot.ini; do
  test -s "$RF/boot/firmware/$f" || { echo "ERROR: missing BOOT file $f"; exit 1; }
done

ROOT_MB=$(( $(du -sm --exclude=./boot/firmware "$RF" | cut -f1) * 125 / 100 + 300 ))
echo "== root filesystem partition: ${ROOT_MB} MiB (grows to fill the card at first boot)"

cat > "$IMG/genimage.cfg" <<EOF
image boot.vfat {
  vfat {
    label = "BOOT"
    extraargs = "-F 32"
  }
  mountpoint = "/boot/firmware"
  size = 256M
}

image rootfs.ext4 {
  ext4 {
    label = "ROOTFS"
    use-mke2fs = true
    extraargs = "-m 1"
  }
  size = ${ROOT_MB}M
}

image ${NAME}.img {
  hdimage {
    partition-table-type = "mbr"
    disk-signature = 0x36ab1e01
  }
  partition idbloader {
    image = "idbloader.img"
    offset = 32K
    in-partition-table = false
  }
  partition uboot {
    image = "uboot.img"
    offset = 8M
    in-partition-table = false
  }
  partition trust {
    image = "trust.img"
    offset = 12M
    in-partition-table = false
  }
  partition boot {
    partition-type = 0x0c
    bootable = true
    image = "boot.vfat"
    offset = 16M
  }
  partition rootfs {
    partition-type = 0x83
    image = "rootfs.ext4"
  }
}
EOF
cp "$IMG/genimage.cfg" "$PROJ/build/genimage-$KIND.generated.cfg"

echo "== genimage"
genimage --config "$IMG/genimage.cfg" --rootpath "$RF" --tmppath "$IMG/tmp" \
         --inputpath "$IMG/in" --outputpath "$IMG/out" > "$IMG/genimage.log" 2>&1 || { tail -30 "$IMG/genimage.log"; exit 1; }
I="$IMG/out/$NAME.img"

echo "== verify the image file"
fail=0
check() { if eval "$2"; then echo "   ok: $1"; else echo "   FAIL: $1"; fail=1; fi; }
sfdisk -d "$I" > "$IMG/ptable.txt"
cat "$IMG/ptable.txt" | sed 's/^/   | /'
check "disk signature 0x36ab1e01" "grep -q 'label-id: 0x36ab1e01' '$IMG/ptable.txt'"
check "p1 BOOT at sector 32768, FAT32 LBA, bootable" "grep -E '\.img1 : start= +32768, size= +524288, type=c, bootable' -q '$IMG/ptable.txt'"
check "p2 ROOTFS Linux after BOOT" "grep -E '\.img2 : start= +557056, .*type=83' -q '$IMG/ptable.txt'"
check "idbloader at sector 64"  "cmp -s -n $(stat -c%s "$UB/idbloader.img") -i 32768:0 '$I' '$UB/idbloader.img'"
check "uboot at sector 16384"   "cmp -s -n $(stat -c%s "$UB/uboot.img") -i 8388608:0 '$I' '$UB/uboot.img'"
check "trust at sector 24576"   "cmp -s -n $(stat -c%s "$UB/trust.img") -i 12582912:0 '$I' '$UB/trust.img'"
check "U-Boot env area (1 MiB, 32 KiB) empty" "[ \$(dd if='$I' bs=1024 skip=1024 count=32 status=none | tr -d '\0' | wc -c) -eq 0 ]"
check "idbloader ends before env area" "[ \$((32768 + $(stat -c%s "$UB/idbloader.img"))) -le 1048576 ]"
mdir -i "$I@@16M" -b :: > "$IMG/bootfiles.txt"
sed 's/^/   | /' "$IMG/bootfiles.txt"
for f in IMAGE RK3326-R36ULTRA.DTB BOOT.INI; do
  check "BOOT has $f" "grep -qi '::/$f\$' '$IMG/bootfiles.txt'"
done
check "BOOT Image identical to kernel build" "mtype -i '$I@@16M' ::Image | cmp -s - '$WORK/kernel/out/Image'"
check "BOOT DTB identical to kernel build" "mtype -i '$I@@16M' ::rk3326-r36ultra.dtb | cmp -s - '$WORK/kernel/out/rk3326-r36ultra.dtb'"
check "boot.ini has no write commands" "! mtype -i '$I@@16M' ::boot.ini | grep -Eiq 'saveenv|mmc +(write|erase)|ums|fastboot|gpt|erase|fatwrite|rockusb|ext4write'"
check "ROOTFS ext4 is clean (e2fsck)" "e2fsck -fn '$IMG/out/rootfs.ext4' > '$IMG/e2fsck.txt' 2>&1"
check "ROOTFS fstab uses PARTUUID 36ab1e01" "debugfs -R 'cat /etc/fstab' '$IMG/out/rootfs.ext4' 2>/dev/null | grep -q '^PARTUUID=36ab1e01-02'"
(( fail == 0 )) || { echo "ERROR: image verification failed"; exit 1; }

echo "== copy to project out/ folder"
mkdir -p "$PROJ/out"
cp "$I" "$PROJ/out/$NAME.img"
( cd "$PROJ/out" && sha256sum "$NAME.img" > "$NAME.img.sha256" && cat "$NAME.img.sha256" )
# per-file checksums of the BOOT partition: Windows adds its own folder to a
# FAT partition as soon as it sees it, so the card writer verifies BOOT by file
mf="$PROJ/out/$NAME.img.bootfiles"
: > "$mf"
for f in $(mdir -i "$I@@16M" -/ -b :: | grep -v '/$' | sed 's#^::/##'); do
  printf '%s  %s\n' "$(mtype -i "$I@@16M" "::/$f" | sha256sum | cut -d' ' -f1)" "$f" >> "$mf"
done
cat "$mf"
# exactly which Ubuntu packages are in this image
chroot "$RF" dpkg-query -W > "$PROJ/out/$NAME.img.packages"
ls -la "$PROJ/out/$NAME.img"
echo "$NAME.img" > "$WORK/image/latest"
echo DONE
