#!/usr/bin/env bash
# Fetch large artifacts from the release page and verify SHA256SUMS.
set -euo pipefail
cd "$(dirname "$0")/.."
. ./config.env 2>/dev/null || true

OUT="${OUT:-$PWD/out}"
BASE="${RELEASE_BASE_URL:?set RELEASE_BASE_URL in config.env}"
mkdir -p "$OUT"

curl -fsSL "$BASE/SHA256SUMS" -o "$OUT/SHA256SUMS"

fetch() {
  name="$1"
  if [ -f "$OUT/$name" ] && ( cd "$OUT" && sha256sum -c --ignore-missing SHA256SUMS >/dev/null 2>&1 ); then
    echo "ok: $name"
    return
  fi
  echo "fetching $name"
  curl -fL --retry 3 --continue-at - "$BASE/$name" -o "$OUT/$name.part"
  mv -f "$OUT/$name.part" "$OUT/$name"
  ( cd "$OUT" && grep -E "  $name\$" SHA256SUMS | sha256sum -c - ) \
    || { echo "checksum failed: $name" >&2; exit 1; }
}

fetch Image.lzma
fetch dtbpack
fetch initramfs.cpio.gz
fetch powervr.ko
fetch hx-touchd
fetch kernel-5.4.tar.zst
fetch pongo-linux
fetch "${PONGO:-Pongo-2.6.1-linux.bin}"
echo "artifacts in $OUT"
