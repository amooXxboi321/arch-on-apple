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
ARCH_ROOTFS_URL="${ARCH_ROOTFS_URL:-https://archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz}"

die() { echo "make-images: $*" >&2; exit 1; }
command -v mkfs.ext4 >/dev/null || die "mkfs.ext4 missing (e2fsprogs)"

mkdir -p "$OUT" "$OUT/userdata-root"
if [ ! -s "$ROOTFS/etc/os-release" ]; then
  [ -f "$TARBALL" ] || {
    echo "downloading Arch Linux ARM64 rootfs"
    curl -fL "$ARCH_ROOTFS_URL" -o "$TARBALL.part"
    mv -f "$TARBALL.part" "$TARBALL"
  }
  rm -rf "$ROOTFS"
  mkdir -p "$ROOTFS"
  echo "extracting rootfs"
  # GNU tar as a normal user can create a read-only directory before
  # populating it; bsdtar handles this correctly. Fall back to GNU tar.
  if command -v bsdtar >/dev/null 2>&1; then
    bsdtar -xf "$TARBALL" -C "$ROOTFS"
  else
    tar -xf "$TARBALL" -C "$ROOTFS" --no-same-owner
  fi
  chmod -R u+rwX "$ROOTFS" 2>/dev/null || true
  [ -s "$ROOTFS/usr/lib/systemd/systemd" ] || die "rootfs extraction failed"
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

# /usr is a separate image, so everything under /usr goes into USRROOT.
mkdir -p "$USRROOT/usr/local/sbin" "$USRROOT/usr/local/bin" \
  "$USRROOT/usr/share/firmware" "$ROOTFS/etc/systemd/system"
cat > "$USRROOT/usr/local/sbin/arch-first-boot" <<EOF
#!/bin/sh
set -e
DESKTOP="$DESKTOP"
pacman-key --init || true
pacman-key --populate archlinuxarm || true
pacman -Sy --noconfirm || true
pacman -S --noconfirm networkmanager wpa_supplicant || true
systemctl enable NetworkManager || true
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
chmod 0755 "$USRROOT/usr/local/sbin/arch-first-boot"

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

# The GPL touch daemon loads D10.mtprops from the iOS firmware copy at boot.
if [ -x "$OUT/hx-touchd" ]; then
  install -Dm0755 "$OUT/hx-touchd" "$USRROOT/usr/local/bin/hx-touchd"
  cat > "$ROOTFS/etc/systemd/system/hx-touchd.service" <<'EOF'
[Unit]
Description=Apple HX touch firmware loader
After=local-fs.target
ConditionPathExists=/usr/share/firmware/multitouch/D10.mtprops
ConditionPathExists=/dev/nvme0n3

[Service]
Type=simple
ExecStart=/usr/local/bin/hx-touchd --firmware-irq-timeout-ms 500 C1F5D,2 /usr/share/firmware/multitouch/D10.mtprops /dev/nvme0n3
Restart=no

[Install]
WantedBy=multi-user.target
EOF
  ln -sf ../hx-touchd.service \
    "$ROOTFS/etc/systemd/system/multi-user.target.wants/hx-touchd.service"
fi

# A serial getty on the debug UART, and the touch console.
mkdir -p "$ROOTFS/etc/systemd/system/getty.target.wants"
ln -sf /usr/lib/systemd/system/serial-getty@.service \
  "$ROOTFS/etc/systemd/system/getty.target.wants/serial-getty@ttyHX0.service"

# The GPU driver is modular. Install it and its DRM dependencies for the
# exact kernel release, then let depmod build the dependency map.
KREL="$(cat "$PWD/out/kbuild/include/config/kernel.release" 2>/dev/null || true)"
if [ -n "$KREL" ] && [ -f "$OUT/powervr.ko" ]; then
  MODDIR="$USRROOT/usr/lib/modules/$KREL/extra"
  install -Dm0644 "$OUT/powervr.ko" "$MODDIR/powervr.ko"
  for m in drm_exec drm_gpuvm gpu-sched; do
    f="$(find "$PWD/out/kbuild" -name "$m.ko" -print -quit 2>/dev/null || true)"
    [ -n "$f" ] && install -Dm0644 "$f" "$MODDIR/$m.ko"
  done
  for f in modules.builtin modules.builtin.modinfo modules.order; do
    [ -f "$PWD/out/kbuild/$f" ] && install -Dm0644 "$PWD/out/kbuild/$f" \
      "$USRROOT/usr/lib/modules/$KREL/$f"
  done
  depmod -b "$USRROOT" "$KREL" 2>/dev/null || true
  mkdir -p "$ROOTFS/etc/modules-load.d"
  echo powervr > "$ROOTFS/etc/modules-load.d/powervr.conf"
fi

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
