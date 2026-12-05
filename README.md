# Arch on Apple

Arch Linux ARM64 (aarch64) on the **iPhone 7**, using the Project Sandcastle
Linux 5.4 kernel and a custom Apple PowerVR GPU driver.

This is an experimental, **tethered** port. iOS remains installed and must
always keep booting. Nothing here restores, erases, or repartitions the
device; the install only **adds** an APFS volume and files inside it.

## Supported device

| | |
|---|---|
| Models | iPhone9,1 (**D10AP**) and iPhone9,3 (**D101AP**) |
| SoC | Apple A10 Fusion (**T8010**) |
| CPU | 4x Apple Hurricane (2 performance + 2 efficiency), arm64 |
| RAM | 2 GB |
| Display | 4.7", 1334x750 (326 ppi) |
| GPU | PowerVR GT7600 Plus (Rogue, 6 clusters) |
| iOS | 15.x, checkm8-capable, rootless palera1n |

The two DTS files in the kernel tree are `hx-h9p-d10.dts` (iPhone9,1) and
`hx-h9p-d101.dts` (iPhone9,3). Both carry the real Apple model strings,
`hardware-model = "D10AP"` / `"D101AP"`, and
`compatible = "apple,iphone9,1|3", "apple,t8010", "hx,h9p"`.

## Status

- Boots a mainline-style Arch Linux ARM64 userland from an APFS volume.
- GNOME Touch is the default desktop. `DESKTOP=` can select another session.
- NetworkManager is installed and enabled by the first-boot setup.
- Touch and Wi-Fi firmware is copied from the user's own iOS onto the APFS
  volume at install time and bind-mounted at `/usr/share/firmware`.
- The custom PowerVR kernel driver (`pvr_apple`) probes and submits jobs. It is
  **still under bring-up**: rendering has known issues (see
  [`docs/GPU.md`](docs/GPU.md)). Software rendering is the safe fallback.
  The GPU firmware is original, built from this project's own source.
- No audio, camera, cellular, Bluetooth, or hardware video decode yet.
- Booting is tethered: the phone must be plugged into a Linux host and started
  through checkm8/PongoOS every time.

## How it works

```
iOS 15 (rootless palera1n)  ── install only: SSH, create APFS volume, write images
        │
        ▼
checkm8 (palera1n) ──> custom Linux-capable PongoOS
        │
        ▼
PongoOS loads sandcastle Linux 5.4 kernel + initrd over USB
        │
        ▼
initrd mounts the APFS volume read-only and loop-mounts:
  nand.img      -> /          (Arch Linux ARM64 root)
  usr.img       -> /usr
  userdata.img  -> /home      (size chosen at install time)
  usr/share/firmware -> /usr/share/firmware (from your iOS, bind mount)
```

Installation needs **rootless palera1n booted to iOS** so the script can SSH
in, create the APFS volume, and write the images. Booting needs the custom
PongoOS with Linux support; palera1n's stock PongoOS cannot load this kernel.

See [`docs/INSTALL.md`](docs/INSTALL.md) and [`docs/BOOT.md`](docs/BOOT.md).

## Quick start (host is Linux x86_64)

```bash
git clone https://github.com/amooXxboi321/arch-on-apple.git
cd arch-on-apple
cp config.env.example config.env     # set IOS_IP, SSH port, password, sizes
./install.sh                         # fetch release artifacts, verify SHA256,
                                     # build images, push them, copy touch/Wi-Fi
                                     # firmware from your own iOS
./boot.sh                            # checkm8 -> PongoOS -> kernel + initrd
```

`install.sh` is idempotent. It never deletes `userdata.img`; if one already
exists it is adopted as-is so `/home` survives reinstalls.

## Repository layout

| Path | Contents |
|---|---|
| `install.sh` | one-command installer (host) |
| `boot.sh` | tethered boot (checkm8/PongoOS) |
| `config.env.example` | machine/device settings; copy to `config.env` |
| `scripts/` | build, image, initramfs, release helpers |
| `configs/` | kernel config fragment and desktop presets |
| `initramfs/` | init script that mounts APFS and the loop images |
| `multitouch/` | GPL-2.0-or-later `hx-touchd` source + `mtfw`/mxml |
| `docs/` | install, boot, device, GPU, architecture, legal |
| `kernel-5.4/` | fused Sandcastle 5.4 kernel tree, fetched locally (GPL-2.0) |

Large files (kernel image, initrd, prebuilt images) are **not** in git. The
GitHub repository is deliberately small;
`install.sh` downloads and SHA256-verifies everything from the **Releases**
page. `scripts/fuse-kernel.sh` fetches and verifies the fused `kernel-5.4/`
source tree from Releases, so the main clone stays small.

## Safety

Read [`DISCLOSURE.md`](DISCLOSURE.md) before you start. Short version:

- This can brick or bootloop the phone. Use a spare iPhone 7.
- **Never restore or erase the phone.** `palera1n -n` returns to iOS.
- Touch/Wi-Fi firmware is copied on the device from your own iOS install. The
  GPU firmware (`firmware/apple/gfx-t8010.bin`) is original code compiled from
  this project's own source, not Apple firmware.
- The install is additive: it creates a new APFS volume next to iOS.
- This project is Ai assisted but still guided and inspected by me.

## Credits

- [Corellium Project Sandcastle](https://github.com/corellium/projectsandcastle)
  for the 5.4 kernel and the original Linux-on-iPhone work.
- [palera1n](https://palera.in) and checkm8 for the boot path.
- [OrchardLinux](https://github.com/OrchardLinux) for the Apple PowerVR/G9P
  research and the kernel driver this port builds on.
- Corellium's `hx-touchd`/`mtfw` for touch firmware loading (GPL-2.0-or-later);
  Mini-XML is Apache-2.0 with exceptions.
- The original A10 GPU firmware in `firmware/apple/gfx-t8010.bin` is this
  project's own work, not an Apple binary.
- The Arch Linux ARM project for the userland.

Project scripts and documentation are MIT. `kernel-5.4/` is GPL-2.0.
`multitouch/` is GPL-2.0-or-later (see `multitouch/README.md`).
