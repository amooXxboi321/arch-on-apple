#!/usr/bin/env bash
# Tethered boot: checkm8 -> custom Linux PongoOS -> kernel + initrd.
set -euo pipefail
cd "$(dirname "$0")"
. ./config.env 2>/dev/null || true

PALERA1N="${PALERA1N:-$HOME/.local/bin/palera1n}"
PONGO="${PONGO:-out/Pongo-2.6.1-linux.bin}"
KERNEL="${KERNEL:-out/Image.lzma}"
DTB="${DTB:-out/dtbpack}"
INITRD="${INITRD:-out/initramfs.cpio.gz}"
LOADER="${LOADER:-out/pongo-linux}"

for f in "$PONGO" "$KERNEL" "$DTB" "$INITRD" "$LOADER"; do
  [ -e "$f" ] || { echo "missing: $f (run ./install.sh or scripts/build-kernel.sh)" >&2; exit 1; }
done

cmdline="earlycon=hx_uart,0x20a0c0000 console=tty0 console=ttyHX0 loglevel=7"
cmdline="$cmdline arch.apfs_volume=${APFS_VOLUME:-Arch} arch.mount=${APFS_MOUNT:-/mnt/apfs}"
[ "${QUIET:-0}" = 1 ] && cmdline="$cmdline loglevel=5"
[ "${NOREBOOT:-0}" = 1 ] && cmdline="$cmdline hx_reboot.noreboot=1"
[ -n "${EXTRA_CMDLINE:-}" ] && cmdline="$cmdline $EXTRA_CMDLINE"

pongo_present() {
  cat /sys/bus/usb/devices/*/product 2>/dev/null | grep -qx "PongoOS USB Device"
}

if pongo_present && [ "${FORCE_PONGO:-0}" != 1 ]; then
  echo "PongoOS already running"
else
  echo "checkm8 via palera1n; follow the DFU prompts"
  while true; do
    "$PALERA1N" -p -k "$PONGO" && break
    echo "palera1n failed; replug the cable and press Enter to retry" >&2
    read -r
  done
fi

echo "uploading kernel + dtb + initrd"
INITRD="$INITRD" "$LOADER" "$KERNEL" "$DTB" "$cmdline"
echo "boot command sent; the kernel log is on ttyHX0 and tty0"
