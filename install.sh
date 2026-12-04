#!/usr/bin/env bash
# Install Arch on the iPhone 7 through a rootless palera1n iOS boot.
# Additive only: creates an APFS volume and writes images into it.
set -euo pipefail
cd "$(dirname "$0")"

[ -f config.env ] || { echo "copy config.env.example to config.env and edit it" >&2; exit 1; }
. ./config.env

OUT="${OUT:-$PWD/out}"
APFS_VOLUME="${APFS_VOLUME:-Arch}"
APFS_MOUNT="${APFS_MOUNT:-/var/mnt/arch}"
NAND_GB="${NAND_GB:-6}"
USR_GB="${USR_GB:-4}"
USERDATA_GB="${USERDATA_GB:-8}"
KEEP_IOS_FREE_GB="${KEEP_IOS_FREE_GB:-3}"
IOS_SSH_PORT="${IOS_SSH_PORT:-22}"
IOS_SSH_USER="${IOS_SSH_USER:-mobile}"
IOS_SSH_OPTS="${IOS_SSH_OPTS:--o StrictHostKeyChecking=accept-new -o PubkeyAuthentication=no -o LogLevel=ERROR}"

die() { echo "install: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing host tool: $1"; }

need ssh; need sha256sum; need dd; need stat; need df; need awk; need truncate
[ -n "${IOS_IP:-}" ] || die "set IOS_IP in config.env"

SSH_CMD=(ssh -p "$IOS_SSH_PORT" $IOS_SSH_OPTS "$IOS_SSH_USER@$IOS_IP")
if [ -n "${IOS_SSH_PASS:-}" ]; then
  need sshpass
  SSH_CMD=(sshpass -p "$IOS_SSH_PASS" "${SSH_CMD[@]}")
fi
SUDO=()
[ "$IOS_SSH_USER" != "root" ] && SUDO=(sudo -n)

root_sh() { "${SSH_CMD[@]}" "${SUDO[@]}" sh -s; }

echo "==> artifacts"
if [ "${FETCH_FROM_RELEASES:-1}" = 1 ]; then
  scripts/fetch-releases.sh
fi
[ -f "$OUT/Image.lzma" ] || scripts/build-kernel.sh
[ -f "$OUT/initramfs.cpio.gz" ] || scripts/build-initramfs.sh
[ -f "$OUT/hx-touchd" ] || scripts/build-touchd.sh
[ -x "$OUT/pongo-linux" ] || scripts/build-loader.sh
[ -f "$OUT/dtbpack" ] || die "missing $OUT/dtbpack"

echo "==> images"
if [ ! -f "$OUT/nand.img" ] || [ ! -f "$OUT/usr.img" ] || [ ! -f "$OUT/userdata.img" ]; then
  scripts/make-images.sh
fi
[ -f "$OUT/nand.img" ] || die "missing $OUT/nand.img"
[ -f "$OUT/usr.img" ] || die "missing $OUT/usr.img"

echo "==> connecting to rootless palera1n iOS at $IOS_IP"
"${SSH_CMD[@]}" true || die "cannot SSH to iOS (boot rootless palera1n, enable OpenSSH)"
root_sh <<'EOF' >/dev/null
export PATH="/var/jb/usr/sbin:/var/jb/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
command -v newfs_apfs >/dev/null 2>&1 || command -v mount >/dev/null 2>&1
EOF

echo "==> APFS volume '$APFS_VOLUME'"
find_vol() {
  root_sh <<EOF
for d in /dev/disk0s1s*; do
  [ -b "\$d" ] || continue
  if [ "\$(/System/Library/Filesystems/apfs.fs/apfs.util -p "\$d" 2>/dev/null)" = "$APFS_VOLUME" ]; then
    echo "\$d"; break
  fi
done
EOF
}
DEV="$(find_vol)"
if [ -z "$DEV" ]; then
  echo "creating APFS volume (additive; iOS is not touched)"
  root_sh <<EOF
export PATH="/var/jb/usr/sbin:/var/jb/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin:\$PATH"
newfs_apfs -A -v "$APFS_VOLUME" -e /dev/disk0s1
EOF
  DEV="$(find_vol)"
fi
[ -n "$DEV" ] || die "could not find or create APFS volume '$APFS_VOLUME'"
echo "volume: $DEV"

root_sh <<EOF
mkdir -p "$APFS_MOUNT"
mount | grep -q " $APFS_MOUNT " || mount -t apfs "$DEV" "$APFS_MOUNT"
EOF

REMOTE_UD=no
if root_sh <<EOF | grep -qx yes
[ -f "$APFS_MOUNT/userdata.img" ] && echo yes || echo no
EOF
then
  REMOTE_UD=yes
fi

AVAIL_KB="$(root_sh <<EOF
df -k "$APFS_MOUNT" | awk 'NR==2 {print \$4}'
EOF
)"
if [ "$REMOTE_UD" = yes ]; then NEED_UD=0; else NEED_UD=$USERDATA_GB; fi
NEED_KB=$(( (NAND_GB + USR_GB + NEED_UD) * 1024 * 1024 ))
KEEP_KB=$(( KEEP_IOS_FREE_GB * 1024 * 1024 ))
[ "$AVAIL_KB" -ge $((NEED_KB + KEEP_KB)) ] || \
  die "not enough space on the APFS volume: need $(( (NEED_KB + KEEP_KB) / 1024 / 1024 )) GB, have $(( AVAIL_KB / 1024 / 1024 )) GB"

push_verified() { # local_file remote_name
  local file=$1 name=$2 size n i tmp want got
  local chunk=$((64 * 1024 * 1024))
  size=$(stat -c %s "$file")
  n=$(( (size + chunk - 1) / chunk ))
  want=$(sha256sum "$file" | cut -d' ' -f1)
  root_sh <<EOF
rm -f "$APFS_MOUNT/$name.part" "$APFS_MOUNT/$name.chunk"
EOF
  for ((i = 0; i < n; i++)); do
    tmp=$(mktemp)
    dd if="$file" of="$tmp" bs=64M skip=$i count=1 status=none
    "${SSH_CMD[@]}" "${SUDO[@]}" "cat > '$APFS_MOUNT/$name.chunk'" < "$tmp" \
      || { rm -f "$tmp"; die "upload failed: $name chunk $i"; }
    got=$(root_sh <<EOF
sha256sum "$APFS_MOUNT/$name.chunk" | cut -d' ' -f1
EOF
)
    [ "$got" = "$(sha256sum "$tmp" | cut -d' ' -f1)" ] \
      || { rm -f "$tmp"; die "checksum failed: $name chunk $i"; }
    rm -f "$tmp"
    root_sh <<EOF
dd if="$APFS_MOUNT/$name.chunk" of="$APFS_MOUNT/$name.part" bs=64M seek=$i conv=notrunc 2>/dev/null
rm -f "$APFS_MOUNT/$name.chunk"
EOF
    printf '  %s: %d%%\n' "$name" $(( (i + 1) * 100 / n ))
  done
  root_sh <<EOF
got=\$(sha256sum "$APFS_MOUNT/$name.part" | cut -d' ' -f1)
[ "\$got" = "$want" ] || { echo "final checksum mismatch: \$got != $want" >&2; exit 1; }
mv -f "$APFS_MOUNT/$name.part" "$APFS_MOUNT/$name"
sync
EOF
}

echo "==> writing nand.img"
push_verified "$OUT/nand.img" nand.img
echo "==> writing usr.img"
push_verified "$OUT/usr.img" usr.img
if [ "$REMOTE_UD" = yes ]; then
  echo "==> keeping existing userdata.img (persistent /home)"
else
  echo "==> writing userdata.img (${USERDATA_GB}G)"
  push_verified "$OUT/userdata.img" userdata.img
fi

if [ "${SKIP_FIRMWARE:-0}" = 1 ]; then
  echo "==> skipping iOS firmware copy (SKIP_FIRMWARE=1)"
else
  echo "==> copying touch + Wi-Fi firmware from this device's iOS"
  scripts/gen-firmware.sh
fi

root_sh <<EOF
sync
cd /
umount "$APFS_MOUNT" 2>/dev/null || true
EOF

echo
echo "Installed. Boot with: ./boot.sh"
echo "Return to iOS with: palera1n -n   (never use Restore)"
