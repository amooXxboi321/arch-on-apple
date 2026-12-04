#!/usr/bin/env bash
# Build the fused Sandcastle 5.4 kernel, modules, DTBs, and LZMA image.
set -euo pipefail
cd "$(dirname "$0")/.."
. ./config.env 2>/dev/null || true

KDIR="${KDIR:-$PWD/kernel-5.4}"
OUT="${OUT:-$PWD/out}"
CROSS="${CROSS_COMPILE:-aarch64-linux-gnu-}"
JOBS="${JOBS:-$(nproc)}"
DEFCONFIG="${DEFCONFIG:-hx_h9p_defconfig}"
FRAGMENT="${FRAGMENT:-$PWD/configs/hx_h9p_gpu.config}"

[ -d "$KDIR" ] || { echo "kernel tree missing: $KDIR" >&2; exit 1; }
command -v "${CROSS}gcc" >/dev/null || {
  echo "toolchain not found: ${CROSS}gcc (set CROSS_COMPILE or PATH)" >&2
  exit 1
}

mkdir -p "$OUT/kbuild"
export ARCH=arm64
export HOSTCFLAGS="${HOSTCFLAGS:--fcommon}"

make -C "$KDIR" O="$OUT/kbuild" ARCH=arm64 CROSS_COMPILE="$CROSS" \
  "$DEFCONFIG"

if [ -f "$FRAGMENT" ]; then
  "$KDIR/scripts/kconfig/merge_config.sh" -m -O "$OUT/kbuild" \
    "$OUT/kbuild/.config" "$FRAGMENT"
fi
make -C "$KDIR" O="$OUT/kbuild" ARCH=arm64 CROSS_COMPILE="$CROSS" \
  olddefconfig

# The initrd is loaded by PongoOS, not built into the kernel image.
"$KDIR/scripts/config" --file "$OUT/kbuild/.config" \
  --set-str INITRAMFS_SOURCE ""

# The GPU firmware is original code compiled from our own source, not Apple
# firmware. Build it in when the local copy exists; otherwise the driver
# requests apple/gfx-t8010.bin at runtime.
if [ -f "$PWD/firmware/apple/gfx-t8010.bin" ]; then
  "$KDIR/scripts/config" --file "$OUT/kbuild/.config" \
    -e FW_LOADER \
    --set-str EXTRA_FIRMWARE "apple/gfx-t8010.bin" \
    --set-str EXTRA_FIRMWARE_DIR "$PWD/firmware"
else
  echo "warning: firmware/apple/gfx-t8010.bin missing; firmware will be loaded at runtime" >&2
  "$KDIR/scripts/config" --file "$OUT/kbuild/.config" \
    --set-str EXTRA_FIRMWARE ""
fi
make -C "$KDIR" O="$OUT/kbuild" ARCH=arm64 CROSS_COMPILE="$CROSS" \
  olddefconfig

make -C "$KDIR" O="$OUT/kbuild" ARCH=arm64 CROSS_COMPILE="$CROSS" \
  HOSTCFLAGS="$HOSTCFLAGS" -j"$JOBS" Image modules dtbs

cp -f "$OUT/kbuild/arch/arm64/boot/Image" "$OUT/Image"
lzma -9 -f -k "$OUT/Image"
cp -f "$OUT/Image.lzma" "$OUT/Image.lzma.tmp"
mv -f "$OUT/Image.lzma.tmp" "$OUT/Image.lzma"

if [ -f "$KDIR/dtbpack" ]; then
  cp -f "$KDIR/dtbpack" "$OUT/dtbpack"
fi

find "$OUT/kbuild" -name 'powervr.ko' -exec cp -f {} "$OUT/" \;
[ -f "$OUT/powervr.ko" ] && echo "module: $OUT/powervr.ko"

echo "kernel: $OUT/Image.lzma"
echo "dtb:    $OUT/dtbpack"
