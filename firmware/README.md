# Original A10 GPU firmware

`apple/gfx-t8010.bin` is this project's **own firmware**, compiled from its own
source code. It is **not** an Apple binary and is not extracted from iOS.

The `apple/` directory name only identifies the hardware target (Apple A10 /
T8010). `scripts/build-kernel.sh` builds the file into the kernel with
`CONFIG_EXTRA_FIRMWARE`, so a normal boot does not need a separate firmware
file in the root filesystem.

Touch and Wi-Fi firmware are different: they are Apple/Broadcom firmware and
are copied on-device from the user's own iOS install, never committed here.
See `docs/FIRMWARE-AND-LEGAL.md`.
