#!/usr/bin/env bash
# Publish the built artifacts to a GitHub release. Requires an authenticated gh.
set -euo pipefail
cd "$(dirname "$0")/.."
. ./config.env 2>/dev/null || true

OUT="${OUT:-$PWD/out}"
TAG="${TAG:-v0.1}"
ASSETS=(
  Image.lzma dtbpack initramfs.cpio.gz powervr.ko hx-touchd
  kernel-5.4.tar.zst Pongo-2.6.1-linux.bin pongo-linux
)

command -v gh >/dev/null || { echo "publish-release: gh not installed" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "publish-release: run 'gh auth login'" >&2; exit 1; }

for a in "${ASSETS[@]}"; do
  [ -f "$OUT/$a" ] || { echo "publish-release: missing $OUT/$a" >&2; exit 1; }
done

( cd "$OUT" && sha256sum "${ASSETS[@]}" > SHA256SUMS )

if gh release view "$TAG" >/dev/null 2>&1; then
  gh release upload "$TAG" "$OUT/SHA256SUMS" "${ASSETS[@]/#/$OUT/}" --clobber
else
  gh release create "$TAG" "$OUT/SHA256SUMS" "${ASSETS[@]/#/$OUT/}" \
    --title "Arch on Apple $TAG" \
    --notes "Arch Linux ARM64 on iPhone 7 (D10AP/D101AP). Tethered; rootless palera1n install. See README.md."
fi
echo "published $TAG"
