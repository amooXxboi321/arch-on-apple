# One-shot multitouch support

This directory preserves the locally modified diagnostic `hx-touchd` path used
on the tested iPhone 7. It is a derivative of Corellium Project Sandcastle commit
`03db9c6ae04141eb940f3b9f56d446f50d57fadf` and is licensed
GPL-2.0-or-later. It handles `MTFW_WAIT_IRQ` explicitly and exposes
`--firmware-irq-timeout-ms` for the controller-firmware transition.

## Build (Arch Linux ARM64 / glibc)

The `mtfw/` and `mxml-3.1/` sources are included here. From the project root:

```sh
./scripts/build-touchd.sh          # -> out/hx-touchd (aarch64 glibc)
```

`scripts/make-images.sh` installs the binary at `/usr/local/bin/hx-touchd` and
adds `hx-touchd.service`, which loads `/usr/share/firmware/multitouch/D10.mtprops`
from the APFS volume with `/dev/nvme0n3` as the syscfg device.

## Build (Android, original)

The pinned Android build used NDK 27.3.13750724, API 29, and 16 KiB
maximum/common page-size linker flags; `build-android-arm64.sh` is kept for
reference. The published `hx-touchd-debug-16k` is the exact locally proven
output.

## Required device metadata

No device metadata or Apple firmware is included. Extract the metadata from the
iPhone 7 you own by following `docs/d10-mtprops-extraction.md`. Before use it
must be exactly 116415 bytes with SHA-256:

`830e2404693ac52bd9b96fa34b2deb5b4626e4b5f2fde1e74b9ad43d44bed1ad`

Run once after Android reaches ADB:

```sh
./multitouch/enable-touch-safe.sh --android-serial SERIAL --d10-mtprops /path/to/your/file
```

The script stops at a battery-temperature reading of 350 (35.0°C), uploads the
daemon and metadata, uses `/dev/block/nvme0n3`, records one PID, and starts one
daemon. It deliberately does not install a watchdog or restart loop.

If `/dev/hx-touch` is absent, reboot through the verified Sandcastle flow. A
metadata size/hash mismatch means the file is not the proven D10 data and must
not be used. If the daemon exits, inspect the immediate terminal result, cool
the device, and retry once rather than adding an automatic restart service.
