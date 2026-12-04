#!/usr/bin/env bash
# Copy the touch and Wi-Fi firmware from the user's own iOS onto the Arch APFS
# volume. Nothing proprietary is downloaded or redistributed.
set -euo pipefail
cd "$(dirname "$0")/.."
. ./config.env 2>/dev/null || true

APFS_VOLUME="${APFS_VOLUME:-Arch}"
APFS_MOUNT="${APFS_MOUNT:-/var/mnt/arch}"
IOS_SSH_PORT="${IOS_SSH_PORT:-22}"
IOS_SSH_USER="${IOS_SSH_USER:-mobile}"
IOS_SSH_OPTS="${IOS_SSH_OPTS:--o StrictHostKeyChecking=accept-new -o PubkeyAuthentication=no -o LogLevel=ERROR}"
[ -n "${IOS_IP:-}" ] || { echo "gen-firmware: set IOS_IP in config.env" >&2; exit 1; }

SSH_CMD=(ssh -p "$IOS_SSH_PORT" $IOS_SSH_OPTS "$IOS_SSH_USER@$IOS_IP")
if [ -n "${IOS_SSH_PASS:-}" ]; then
  command -v sshpass >/dev/null || { echo "gen-firmware: sshpass missing" >&2; exit 1; }
  SSH_CMD=(sshpass -p "$IOS_SSH_PASS" "${SSH_CMD[@]}")
fi
SUDO=()
[ "$IOS_SSH_USER" != "root" ] && SUDO=(sudo -n)
root_sh() { "${SSH_CMD[@]}" "${SUDO[@]}" sh -s; }

echo "==> mounting APFS volume '$APFS_VOLUME' on the phone"
root_sh <<EOF
export PATH="/var/jb/usr/sbin:/var/jb/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin:\$PATH"
VOL="$APFS_VOLUME"; MNT="$APFS_MOUNT"
mkdir -p "\$MNT"
if ! mount | grep -q " \$MNT "; then
  DEV=""
  for d in /dev/disk0s1s*; do
    [ -b "\$d" ] || continue
    [ "\$(/System/Library/Filesystems/apfs.fs/apfs.util -p "\$d" 2>/dev/null)" = "\$VOL" ] && { DEV="\$d"; break; }
  done
  [ -n "\$DEV" ] || { echo "APFS volume \$VOL not found; run ./install.sh first" >&2; exit 1; }
  mount -t apfs "\$DEV" "\$MNT"
fi
EOF

echo "==> copying touch + Wi-Fi firmware from this device's iOS"
root_sh <<EOF
export PATH="/var/jb/usr/sbin:/var/jb/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin:\$PATH"
SRC=/usr/share/firmware
DST="$APFS_MOUNT/usr/share/firmware"
[ -d "\$SRC" ] || { echo "iOS firmware dir \$SRC not found on this iOS build" >&2; exit 2; }
copied=0
for sub in multitouch wifi; do
  if [ -d "\$SRC/\$sub" ]; then
    mkdir -p "\$DST/\$sub"
    cp -a "\$SRC/\$sub/." "\$DST/\$sub/" && copied=1
    echo "  copied \$sub"
  else
    echo "  (no \$SRC/\$sub on this iOS; skipping)"
  fi
done
sync
[ "\$copied" = 1 ] || { echo "nothing copied; no firmware found on iOS" >&2; exit 3; }
echo "  firmware files on the APFS volume: \$(find "\$DST" -type f | wc -l)"
EOF
echo "Firmware generated on-device from the user's own iOS. Nothing was downloaded."
