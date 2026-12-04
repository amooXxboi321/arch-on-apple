#!/usr/bin/env bash
# Build the GPL-2.0-or-later hx-touchd daemon for Arch ARM64 (glibc).
set -euo pipefail
cd "$(dirname "$0")/.."
. ./config.env 2>/dev/null || true

OUT="${OUT:-$PWD/out}"
CC="${CC:-}"
if [ -z "$CC" ]; then
  if [ -n "${CROSS_COMPILE:-}" ]; then
    CC="${CROSS_COMPILE}gcc"
  elif command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
    CC=aarch64-linux-gnu-gcc
  else
    CC="$PWD/toolchains/gcc-linaro-7.5.0-2019.12-x86_64_aarch64-linux-gnu/bin/aarch64-linux-gnu-gcc"
  fi
fi
[ -x "$CC" ] || command -v "$CC" >/dev/null 2>&1 || {
  echo "build-touchd: aarch64 gcc not found; set CC=" >&2
  exit 1
}

mkdir -p "$OUT"
"$CC" -O2 -Wall -Wextra \
  -Dinit_get_control_socket=hxt_local_init_get_control_socket \
  -Imultitouch/mtfw -Imultitouch/mxml-3.1 \
  multitouch/hx-touchd-debug.c \
  multitouch/mtfw/eplist.c multitouch/mtfw/mtfw.c \
  multitouch/mtfw/qdict.c multitouch/mtfw/syscfg.c \
  multitouch/mxml-3.1/*.c multitouch/linux_compat.c \
  -pthread -o "$OUT/hx-touchd"
echo "touchd: $OUT/hx-touchd"
