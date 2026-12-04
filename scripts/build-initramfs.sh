#!/usr/bin/env bash
# Build a minimal busybox initramfs that mounts APFS and the Arch images.
set -euo pipefail
cd "$(dirname "$0")/.."
. ./config.env 2>/dev/null || true

OUT="${OUT:-$PWD/out}"
BUSYBOX="${BUSYBOX:-$(command -v busybox || true)}"
[ -n "$BUSYBOX" ] && [ -x "$BUSYBOX" ] || {
  echo "busybox not found; install a static busybox or set BUSYBOX=" >&2
  exit 1
}

ROOT="$OUT/initramfs-root"
rm -rf "$ROOT"
mkdir -p "$ROOT"/{bin,sbin,proc,sys,dev,run,newroot,mnt/apfs}
cp "$BUSYBOX" "$ROOT/bin/busybox"
for a in sh mount umount losetup switch_root mkdir cat tr sed tail sleep \
         echo dmesg poweroff reboot; do
  ln -sf busybox "$ROOT/bin/$a"
done
for a in sh mount umount switch_root; do
  ln -sf ../bin/busybox "$ROOT/sbin/$a"
done
cp initramfs/init "$ROOT/init"
chmod 0755 "$ROOT/init"

mkdir -p "$OUT"
( cd "$ROOT" && find . -print0 | cpio --null -o -H newc ) | gzip -9 > "$OUT/initramfs.cpio.gz"
echo "initrd: $OUT/initramfs.cpio.gz"
