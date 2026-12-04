#!/usr/bin/env bash
# Build nand.img (/), usr.img (/usr), and userdata.img (/home) from an Arch
# Linux ARM64 rootfs tarball. Requires e2fsprogs with mkfs.ext4 -d support.
set -euo pipefail
cd "$(dirname "$0")/.."
. ./config.env 2>/dev/null || true

OUT="${OUT:-$PWD/out}"
ROOTFS="${ROOTFS:-$PWD/rootfs}"
TARBALL="${ARCH_TARBALL:-$OUT/archlinuxarm-aarch64.tar.gz}"
NAND_GB="${NAND_GB:-6}"
USR_GB="${USR_GB:-4}"
USERDATA_GB="${USERDATA_GB:-8}"
DESKTOP="${DESKTOP:-gnome-touch}"

die() { echo "make-images: $*" >&2; exit 1; }
command -v mkfs.ext4 >/dev/null || die "mkfs.ext4 missing (e2fsprogs)"

mkdir -p "$OUT" "$OUT/userdata-root"
if [ ! -d "$ROOTFS/usr" ]; then
  [ -f "$TARBALL" ] || {
    echo "downloading Arch Linux ARM64 rootfs"
    curl -fL "$ARCH_ROOTFS_URL" -o "$TARBALL.part"
    mv -f "$TARBALL.part" "$TARBALL"
  }
  mkdir -p "$ROOTFS"
  echo "extracting rootfs"
  tar -xpf "$TARBALL" -C "$ROOTFS" --numeric-owner 2>/dev/null || \
    tar -xpf "$TARBALL" -C "$ROOTFS" --no-same-owner
fi

# Basic system identity.
echo "iphone7" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1 localhost iphone7
::1       localhost
EOF

# /usr is a separate image; move its contents out and leave a mount point.
USRROOT="$OUT/usrroot"
rm -rf "$USRROOT"
mkdir -p "$USRROOT/usr"
if [ -d "$ROOTFS/usr" ] && [ -n "$(ls -A "$ROOTFS/usr" 2>/dev/null)" ]; then
  cp -a "$ROOTFS/usr/." "$USRROOT/usr/"
  find "$ROOTFS/usr" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
fi

# First-boot setup: install the selected desktop and create the login user.
mkdir -p "$ROOTFS/usr/local/sbin" "$ROOTFS/etc/systemd/system"
cat > "$ROOTFS/usr/local/sbin/arch-first-boot" <<EOF
#!/bin/sh
set -e
DESKTOP="$DESKTOP"
pacman-key --init || true
pacman-key --populate archlinuxarm || true
pacman -Sy --noconfirm || true
case "\$DESKTOP" in
  gnome-touch) pacman -S --noconfirm gnome gnome-tweaks gnome-shell-extensions || true
               systemctl enable gdm || true ;;
  phosh)       pacman -S --noconfirm phosh phoc squeekboard || true
               systemctl enable phosh || true ;;
  plasma-mobile) pacman -S --noconfirm plasma-mobile || true
               systemctl enable sddm || true ;;
  sway)        pacman -S --noconfirm sway waybar foot || true ;;
  xfce)        pacman -S --noconfirm xfce4 lightdm lightdm-gtk-greeter || true
               systemctl enable lightdm || true ;;
  console)     : ;;
esac
id arch >/dev/null 2>&1 || useradd -m -G wheel -s /bin/bash arch
echo 'arch:arch' | chpasswd
mkdir -p /var/lib/arch-on-apple
touch /var/lib/arch-on-apple/first-boot-done
EOF
chmod 0755 "$ROOTFS/usr/local/sbin/arch-first-boot"

cat > "$ROOTFS/etc/systemd/system/arch-first-boot.service" <<'EOF'
[Unit]
Description=Arch on Apple first boot
After=network-online.target
Wants=network-online.target
ConditionPathExists=!/var/lib/arch-on-apple/first-boot-done

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/arch-first-boot
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
mkdir -p "$ROOTFS/etc/systemd/system/multi-user.target.wants"
ln -sf ../arch-first-boot.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/arch-first-boot.service"

# A serial getty on the debug UART, and the touch console.
mkdir -p "$ROOTFS/etc/systemd/system/getty.target.wants"
ln -sf /usr/lib/systemd/system/serial-getty@.service \
  "$ROOTFS/etc/systemd/system/getty.target.wants/serial-getty@ttyHX0.service"

mkimg() { # path size_gb label source_dir
  local path=$1 gb=$2 label=$3 src=$4
  local bytes=$((gb * 1024 * 1024 * 1024))
  [ -f "$path" ] && { echo "keeping existing $path"; return; }
  echo "creating $path (${gb}G, $label)"
  truncate -s "$bytes" "$path"
  mkfs.ext4 -q -F -L "$label" -d "$src" "$path"
}

mkimg "$OUT/nand.img" "$NAND_GB" arch-root "$ROOTFS"
mkimg "$OUT/usr.img" "$USR_GB" arch-usr "$USRROOT"
[ -f "$OUT/userdata.img" ] || mkimg "$OUT/userdata.img" "$USERDATA_GB" arch-home "$OUT/userdata-root"
echo "images ready in $OUT"
