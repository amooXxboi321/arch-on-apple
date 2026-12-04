# Install

The install is **additive**. It creates an APFS volume called `Arch` next to
iOS and writes three image files into it. It never erases, restores, or
repartitions the device.

## Prerequisites

- A spare **iPhone 7** (iPhone9,1/D10AP or iPhone9,3/D101AP) on **iOS 15.x**.
- A Linux **x86_64** host with a USB cable (direct port, no hub).
- `palera1n`, `sshpass`, `libusb`, `usbmuxd`, `e2fsprogs`, `cpio`, `lzma`,
  `curl`, `sha256sum`, and root for loop-mounting while building images.
- About 12 GB free on the host and enough free space in the iPhone's APFS
  container for `nand.img` + `usr.img` + `userdata.img` + the
  `KEEP_IOS_FREE_GB` margin.

## 1. Boot iOS with rootless palera1n

Install [palera1n](https://palera.in) on the host and jailbreak the phone
**rootless**:

```bash
palera1n -l            # rootless, boot iOS
```

Rootless palera1n keeps the jailbreak in `/var/jb`. It does **not** create a
rootful fakefs. Enable **OpenSSH** from the palera1n app/Sileo, change the
default password, and confirm SSH works from the host:

```bash
ssh mobile@<iphone-ip>            # rootless default user
# or, if root login is enabled:
ssh root@<iphone-ip>
```

The install script needs root on iOS to run `newfs_apfs` and mount the new
volume. With the default rootless user, it uses `sudo`:

```bash
ssh mobile@<iphone-ip> 'sudo -n true'   # must succeed without a prompt
```

If `sudo` is not available, use `IOS_SSH_USER=root`.

## 2. Configure

```bash
cp config.env.example config.env
$EDITOR config.env
```

Set at least:

```ini
IOS_IP="192.168.1.50"
IOS_SSH_USER="mobile"
IOS_SSH_PASS="your-password"
USERDATA_GB="8"          # /home size; choose your own
DESKTOP="gnome-touch"
```

## 3. Run the installer

```bash
./install.sh
```

What it does:

1. Fetches the release artifacts (kernel, initrd, DTB pack, PongoOS, Arch
   rootfs) and verifies every SHA256. Nothing large is in git.
2. Builds the images on the host:
   - `nand.img` (ext4, Arch Linux ARM64 root, `NAND_GB`),
   - `usr.img` (ext4, `USR_GB`),
   - `userdata.img` (ext4, `USERDATA_GB`, only if it does not already exist).
   - the selected desktop and NetworkManager are installed at first boot.
3. Connects to iOS over SSH and:
   - finds the `Arch` APFS volume, or creates it with
     `newfs_apfs -A -v Arch -e /dev/disk0s1`,
   - mounts it at `APFS_MOUNT` (`/var/mnt/arch`),
   - checks free space, then writes the images in verified chunks,
   - leaves an existing `userdata.img` untouched and adopts it,
   - copies `/usr/share/firmware/{multitouch,wifi}` from **this phone's own
     iOS** onto the APFS volume (`SKIP_FIRMWARE=1` to skip),
   - syncs and unmounts.
4. Prints the boot command.

`install.sh` is safe to re-run. It replaces `nand.img`/`usr.img` only after a
successful verified upload, and never deletes `userdata.img`.

## 4. Boot

```bash
./boot.sh
```

See [`BOOT.md`](BOOT.md). Booting is tethered: the phone must be connected to
the host and started through checkm8/PongoOS each time.

## Choosing a desktop

`DESKTOP` selects the session installed into the root image:

| Value | Session |
|---|---|
| `gnome-touch` | GNOME with the Touch layout (default) |
| `phosh` | Phosh |
| `plasma-mobile` | Plasma Mobile |
| `sway` | Sway (touch config) |
| `xfce` | XFCE |
| `console` | no desktop, serial console only |

## Touch and Wi-Fi firmware

No Apple or Broadcom firmware is downloaded or shipped. At install time
`scripts/gen-firmware.sh` copies, on the phone, from the user's licensed iOS:

| Component | Source on iOS | Destination |
|---|---|---|
| Touch (iPhone 7 D10) | `/usr/share/firmware/multitouch/D10.mtprops` | APFS `/usr/share/firmware/multitouch/` |
| Wi-Fi (BCM4355) | `/usr/share/firmware/wifi/C-4355__s-C0/*` | APFS `/usr/share/firmware/wifi/` |

The initramfs bind-mounts that directory at `/usr/share/firmware` in the
running Arch system. The GPL `hx-touchd` daemon (built by
`scripts/build-touchd.sh`) loads `D10.mtprops` from there at boot. If the
firmware copy is skipped, touch and Wi-Fi will not initialise.

## NetworkManager

The first-boot setup installs `networkmanager` and `wpa_supplicant` and enables
`NetworkManager.service`. Use `nmcli` or `nmtui` over the serial console, or
the desktop's network panel, to join a Wi-Fi network.

## Free space and `userdata.img`

`userdata.img` is the persistent `/home`. Its size is yours to choose with
`USERDATA_GB`. The script refuses to create it if doing so would leave less
than `KEEP_IOS_FREE_GB` free in the APFS container. If the phone is too full,
skip persistence (`NO_PERSIST=1`) and `/home` will be a tmpfs for that boot.

## Rootless notes

- `newfs_apfs` may live at `/usr/sbin/newfs_apfs` (system) or
  `/var/jb/usr/sbin/newfs_apfs` (rootless bootstrap). The script checks both.
- `apfs.util -p <dev>` is used to find the volume by name, the same way the
  iOS side labels APFS volumes.
- Do not use a rootful fakefs for this install. Rootless is the supported
  path; a rootful setup can confuse the volume detection.

## Troubleshooting

- **SSH refused:** re-run `palera1n -l`, make sure OpenSSH is installed, and
  check the phone and host are on the same network.
- **`newfs_apfs: not found`:** use `IOS_SSH_USER=root`, or install the
  rootless `newfs_apfs` package and set `PATH` on the phone.
- **Not enough space:** lower `USERDATA_GB`, or delete an old test volume with
  `diskutil`/`newfs_apfs` tooling **only if you are sure it is not iOS**.
- **Upload interrupted:** re-run `./install.sh`; chunks are verified and the
  final rename only happens after the whole image matches.
- **Phone returns to iOS after boot:** the kernel or initrd failed. Boot with
  `NOREBOOT=1` to keep the log on screen.
