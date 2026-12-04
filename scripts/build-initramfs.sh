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
mkdir -p "$ROOT"/{bin,sbin,lib,proc,sys,dev,run,newroot,mnt/apfs}
cp "$BUSYBOX" "$ROOT/bin/busybox"

# Alpine's busybox is dynamically linked against musl. Copy the loader and
# libc when they are available (set MUSL_ROOT to a dir containing lib/).
if readelf -d "$BUSYBOX" 2>/dev/null | grep -q 'libc.musl-aarch64.so.1'; then
  MUSL_ROOT="${MUSL_ROOT:-$PWD/out/musl-aarch64}"
  if [ -f "$MUSL_ROOT/lib/ld-musl-aarch64.so.1" ]; then
    cp "$MUSL_ROOT/lib/ld-musl-aarch64.so.1" "$ROOT/lib/"
    cp "$MUSL_ROOT/lib/libc.musl-aarch64.so.1" "$ROOT/lib/"
  else
    echo "musl busybox needs MUSL_ROOT/lib/{ld-musl,libc.musl}-aarch64.so.1" >&2
    exit 1
  fi
fi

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
