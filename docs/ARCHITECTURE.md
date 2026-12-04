# Architecture

## Two different boots

The project uses the phone in two distinct modes:

1. **Install mode — rootless palera1n booted to iOS.**
   iOS runs normally, jailbroken rootless. The host SSHes in, creates an APFS
   volume, and writes the OS images into it. iOS is never replaced.

2. **Run mode — checkm8 + custom PongoOS.**
   The phone is put into DFU/Recovery. `palera1n -p -k Pongo-...-linux.bin`
   runs checkm8 and starts a **custom PongoOS with Linux support**. The
   `loader/pongo-linux` helper uploads the modified Linux 5.4 kernel, the
   packed DTB, and the initramfs, then sends `bootx`.

Stock palera1n PongoOS cannot boot this kernel: it overwrites the DTB
bootargs with an empty `gLinuxCmdLine` and the kernel hangs. The custom
PongoOS and `pongo-linux` set `linux_cmdline` explicitly.

## Disk layout

iOS and Arch share one APFS container. The install **adds** a volume named
`Arch`; it does not resize or erase iOS.

```
APFS container
├── iOS system/data volumes        (untouched)
└── Arch volume
    ├── nand.img      ext4  -> /
    ├── usr.img       ext4  -> /usr
    └── userdata.img  ext4  -> /home   (persistent; never deleted by install)
```

The kernel's APFS driver is read-only on purpose. The initrd mounts the APFS
volume read-only, then loop-mounts the three ext4 images. That keeps iOS safe
from an experimental APFS write path and still gives Arch a writable root,
`/usr`, and `/home`.

## Boot sequence in detail

```
host                         phone
────────────────────────────────────────────────────────────
palera1n -p -k PongoOS  ───> DFU -> checkm8 -> PongoOS (USB)
pongo-linux Image.lzma  ───> PongoOS USB bulk upload
          dtbpack
          initramfs
pongo-linux "bootx"     ───> jump to kernel
                             kernel + initrd
                             init: mount APFS (vol=Arch, ro)
                             loop-mount nand.img, usr.img, userdata.img
                             switch_root /nand
                             systemd -> display manager -> desktop
```

## Kernel tree

`kernel-5.4/` is a fused Sandcastle 5.4 tree:

- the Sandcastle base (`hx` platform, APFS, touch, Wi-Fi),
- the Apple PowerVR driver (`pvr_apple*.c`) and the Rogue core,
- the real iPhone 7 DTS changes (D10AP / D101AP, T8010),
- the GPU kernel config and the firmware-loading fragment.

It is fetched as a release archive (`scripts/fuse-kernel.sh`) so the main
clone stays small. Large build products are released separately.

## Repository split

The Codeberg repository contains only:

- `install.sh`, `boot.sh`, and `scripts/`,
- `configs/` and `initramfs/`,
- `docs/`, `README.md`, `DISCLOSURE.md`, `LICENSE`,
- the `scripts/fuse-kernel.sh` fetch step for `kernel-5.4/`.

The kernel image, initrd, DTB pack, PongoOS, prebuilt images, and other large
artifacts are attached to **Releases** and fetched by `install.sh` with SHA256
verification.

## Why the images are files

Sandcastle's Linux cannot safely write the APFS container, and creating
subvolumes on iOS from Linux is fragile. Ext4 image files on the APFS volume
are simple, portable, and can be rebuilt on the host. The trade-off is the
loop-mount layer in the initrd.
