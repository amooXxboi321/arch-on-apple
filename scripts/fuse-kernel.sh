#!/usr/bin/env bash
# Materialize the fused Sandcastle 5.4 kernel tree in kernel-5.4/.
# The tree is large, so it is a release artifact, not a git-tracked directory.
set -euo pipefail
cd "$(dirname "$0")/.."
. ./config.env 2>/dev/null || true

KDIR="${KDIR:-$PWD/kernel-5.4}"
OUT="${OUT:-$PWD/out}"
BASE="${RELEASE_BASE_URL:?set RELEASE_BASE_URL in config.env}"
mkdir -p "$KDIR" "$OUT"

if [ -f "$KDIR/Makefile" ] && [ -d "$KDIR/drivers/gpu/drm/imagination" ]; then
  echo "kernel tree already present: $KDIR"
  exit 0
fi

fetch_archive() {
  for name in kernel-5.4.tar.zst kernel-5.4.tar.gz; do
    if [ -f "$OUT/$name" ]; then echo "$OUT/$name"; return; fi
  done
  curl -fsSL "$BASE/SHA256SUMS" -o "$OUT/SHA256SUMS" || true
  for name in kernel-5.4.tar.zst kernel-5.4.tar.gz; do
    if curl -fL --retry 3 "$BASE/$name" -o "$OUT/$name.part" 2>/dev/null; then
      mv -f "$OUT/$name.part" "$OUT/$name"
      if [ -f "$OUT/SHA256SUMS" ] && grep -q "  $name\$" "$OUT/SHA256SUMS"; then
        ( cd "$OUT" && grep -E "  $name\$" SHA256SUMS | sha256sum -c - )
      fi
      echo "$OUT/$name"; return
    fi
    rm -f "$OUT/$name.part"
  done
  return 1
}

ARCHIVE="$(fetch_archive)" || {
  echo "no kernel archive in $OUT and none on the release page" >&2
  echo "put kernel-5.4.tar.zst in $OUT or upload it to Releases" >&2
  exit 1
}

echo "extracting $ARCHIVE"
case "$ARCHIVE" in
  *.zst) tar --zstd -xf "$ARCHIVE" -C "$KDIR" --strip-components=1 ;;
  *.gz)  tar -xzf "$ARCHIVE" -C "$KDIR" --strip-components=1 ;;
esac
echo "kernel tree: $KDIR"
