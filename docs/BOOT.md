# Boot

Booting is **tethered**. The phone cannot start Arch by itself; it must be
connected to a Linux host and started through checkm8 and a custom
Linux-capable PongoOS every time.

```
host ── palera1n -p -k Pongo-...-linux.bin ──> checkm8 ──> PongoOS (USB)
host ── loader/pongo-linux Image.lzma dtbpack initrd ──> bootx
PongoOS ──> Linux 5.4 kernel + initrd
initrd ──> mount APFS read-only ──> loop-mount nand.img, usr.img, userdata.img
```

## Requirements

- The phone is **not** booted into iOS; it must be in DFU/Recovery so checkm8
  can run.
- A **custom PongoOS with Linux support** (`Pongo-2.6.1-linux.bin` or the
  release artifact). The stock PongoOS shipped with palera1n does not boot
  this kernel; it overwrites the DTB bootargs and hangs.
- The `loader/pongo-linux` helper (built from source, see
  `scripts/build-loader.sh`). It announces the upload size so PongoOS grows
  its USB buffer, sets `linux_cmdline` explicitly, uploads the kernel and
  DTB, and sends `bootx`.

## Run

```bash
./boot.sh
```

`boot.sh`:

1. Runs `palera1n -p -k "$PONGO"` and walks you through the DFU button
   sequence. `palera1n` performs checkm8 and starts the custom PongoOS.
2. Waits for the `PongoOS USB Device` (VID:PID `05ac:4141`).
3. Uploads `$KERNEL` (`Image.lzma`), `$DTB` (`dtbpack`), and `$INITRD`
   (`initramfs.cpio.gz`) with `loader/pongo-linux`.
4. PongoOS jumps to the kernel. The initrd prints to `ttyHX0` (UART) and
   `tty0` (screen).

The default command line is:

```
earlycon=hx_uart,0x20a0c0000 console=tty0 console=ttyHX0 loglevel=7
arch.apfs_volume=Arch arch.mount=/mnt/apfs
```

The init script reads `arch.apfs_volume`, mounts the APFS volume read-only,
and loop-mounts the three images. `nand.img` becomes `/`, `usr.img` becomes
`/usr`, and `userdata.img` becomes `/home`.

## Options

| Variable | Effect |
|---|---|
| `PONGO=...` | custom Linux-capable PongoOS image |
| `KERNEL=...` | kernel image (LZMA) |
| `DTB=...` | packed DTB (`dtbpack`) |
| `INITRD=...` | initramfs |
| `NOREBOOT=1` | on a fatal error, freeze with the log on screen |
| `QUIET=1` | only warnings/errors on the console |
| `EXTRA_CMDLINE="..."` | extra kernel arguments |
| `FORCE_PONGO=1` | re-run palera1n even if a PongoOS is already enumerated |

## Returning to iOS

```bash
palera1n -n
```

Or power-cycle the phone and let iOS boot normally. **Never** use "Restore"
in Finder/iTunes; that erases the device.

## Debugging

- The kernel log is on `ttyHX0` (UART, `earlycon=hx_uart,0x20a0c0000`) and
  `tty0` (screen).
- `NOREBOOT=1` keeps a failed boot's log visible instead of rebooting.
- If PongoOS is enumerated but the upload fails, unplug/replug the cable and
  re-run `FORCE_PONGO=1 ./boot.sh`.
- On AMD Ryzen hosts, checkm8 can fail with USB error `-75`. Use a USB 2.0
  hub, or run palera1n from a different host/`palen1x`.
