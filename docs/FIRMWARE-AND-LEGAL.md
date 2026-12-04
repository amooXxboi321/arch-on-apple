# Firmware and legal

## No Apple firmware in this repository

This project does **not** distribute:

- Apple Wi-Fi, touch, Bluetooth, or ISP firmware,
- iOS kernelcaches or device-tree dumps,
- iOS system binaries,
- Apple shader captures.

Those are Apple's. The touch/Wi-Fi firmware is copied on **your** device from
**your** iOS install, the way Project Sandcastle does it. If an artifact
contains Apple code, it must not be uploaded to the repository, to Releases,
or to any mirror.

The one firmware file in this repository, `firmware/apple/gfx-t8010.bin`, is
**not** Apple firmware. It is original firmware compiled from this project's
own source code and is redistributed under the project's terms.

## Kernel licence

`kernel-5.4/` is Linux 5.4 with Sandcastle and Apple GPU changes. It is
GPL-2.0; see `kernel-5.4/COPYING`. The Apple PowerVR driver files keep the
upstream PowerVR licence headers. If you redistribute a kernel image built
from this tree, you must provide the corresponding source.

The project's own scripts and documentation are MIT (see `LICENSE`).

## checkm8 and palera1n

checkm8 is a bootrom exploit. Using it may violate Apple's software licence,
your carrier agreement, and local law. It may void your warranty. This
repository only contains install/boot tooling; it does not contain the
exploit itself. You obtain palera1n and use it at your own risk.

Do not use this project to bypass activation locks, iCloud locks, carrier
locks, or DRM. Only use it on hardware you own.

## Safety rules

- **Never restore or erase the phone.** `palera1n -n` returns to iOS.
- The install only **adds** an APFS volume; it never touches the iOS volumes.
- Do not enable experimental APFS write support in the kernel.
- Keep at least `KEEP_IOS_FREE_GB` free in the APFS container.
- Keep a backup of anything important on the device.

## Touch and Wi-Fi firmware

The touch and Wi-Fi firmware is **not** in any image. `install.sh` calls
`scripts/gen-firmware.sh`, which SSHes to the user's rootless palera1n iOS and
copies from the phone's own iOS onto the new APFS volume:

| Component | Source | Destination on the APFS volume |
|---|---|---|
| Touch (D10) | `/usr/share/firmware/multitouch/D10.mtprops` | `usr/share/firmware/multitouch/` |
| Wi-Fi (BCM4355) | `/usr/share/firmware/wifi/C-4355__s-C0/*` | `usr/share/firmware/wifi/` |

Nothing is downloaded and nothing proprietary leaves the device. The
initramfs bind-mounts the directory at `/usr/share/firmware`. The GPL
`hx-touchd` daemon and `mtfw`/Mini-XML sources under `multitouch/` are
software, not firmware; their licences are noted in `multitouch/README.md`.

## GPU firmware (original)

The A10 GPU firmware (`firmware/apple/gfx-t8010.bin`) is **our own firmware**,
compiled from our own source code. It is not an Apple binary. It is tracked in
this repository, built into the kernel with `CONFIG_EXTRA_FIRMWARE`, and may be
redistributed with the project. The `apple/` path only names the hardware
target; it does not indicate Apple authorship.
