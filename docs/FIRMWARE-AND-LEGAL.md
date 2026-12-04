# Firmware and legal

## No Apple firmware in this repository

This project does **not** distribute:

- Apple firmware (`apple/gfx-t8010.bin`, Wi-Fi, touch, Bluetooth, ISP),
- iOS kernelcaches or device-tree dumps,
- iOS system binaries,
- Apple shader captures.

Those are Apple's. The GPU firmware is extracted on **your** device from
**your** iOS install, the way Project Sandcastle does it. If an artifact
contains Apple code, it must not be uploaded to the repository, to Releases,
or to any mirror.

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

## Extracting firmware

The exact extraction commands depend on the iOS version and the Sandcastle
tooling. Put the resulting files under `firmware/` locally (git-ignored) and
point the kernel config at them. Do not commit them. The install script will
refuse to publish artifacts that contain `firmware/`.
