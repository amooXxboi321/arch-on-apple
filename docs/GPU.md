# GPU

The iPhone 7's GPU is a **PowerVR GT7600 Plus** (Rogue, 6 clusters), driven by
this project's original firmware for the A10 GPU (not Apple firmware). The
kernel side lives in
`kernel-5.4/drivers/gpu/drm/imagination/` as the Apple `pvr_apple` backend on
top of the upstream PowerVR driver.

It is **experimental**. Rendering has known issues; software rendering is the
safe default until the driver is verified on your device.

## Components

| Piece | Location |
|---|---|
| Apple GPU backend | `drivers/gpu/drm/imagination/pvr_apple*.c` |
| Rogue core driver | `drivers/gpu/drm/imagination/pvr_*.c` |
| Firmware | `firmware/apple/gfx-t8010.bin` (original, built from source) |
| Userspace | Mesa `imagination`/G9P Vulkan, or software rendering |
| DT node | `gpu@201000000`, `compatible = "apple,t8010-gpu"` |

## Fixes in this tree

These are real bugs that were fixed during the port:

1. **Double free in `pvr_gem.c`.** `pvr_gem_object_free()` and the
   `err_shmem_object_free` path called `kfree(shmem_obj)` after
   `drm_gem_shmem_free_object()`, which already frees the shmem object. The
   extra `kfree` corrupted the slab and could crash or corrupt GPU memory.
2. **GEM mmap.** `pvr_gem_mmap()` now delegates imported objects to
   `drm_gem_shmem_mmap()`, rejects private writable (COW) mappings the same
   way the shmem helper does, and only applies write-combining when
   `map_wc` is set. The old path forced WC on every mapping and rejected
   shared writable mappings, which broke userspace buffer maps.
3. **CPU vmap pointer test.** The 5.4 port checked
   `(long)vmap_result <= 0`. A valid kernel virtual address is negative when
   read as a signed `long` on arm64, so every successful vmap was treated as
   an error. That made CPU mappings of cached BOs fail, which shows up as
   broken rendering and failed uploads. It now uses `IS_ERR()`.
4. **Fragment/geometry ordering.** The Apple path makes each fragment job
   depend on the last geometry job (and vice versa), matching the firmware's
   parameter-manager ordering. Without it a fragment job can overtake its
   geometry job.
5. **VA 0 zero page.** The fragment job writes to GPU VA 0 on some paths
   (a masked end-of-tile store). Each GPU VM reserves a zero page at VA 0 so
   the write is harmless instead of faulting.

## Known rendering issues

- **Partial renders are not implemented.** The kernel rejects
  `ROGUE_FWIF_CCB_CMD_TYPE_FRAG_PR` with `-EOPNOTSUPP`. The G9P Mesa path
  leaves the partial-render stream empty; a render that needs a true partial
  load/store may show stale or uninitialised tiles.
- **Tiles without geometry.** Empty tiles are only cleared when `ISP_CTL`
  bit 17 (`PROCESS_EMPTY_TILES`) is set. Mesa's G9P sets it for clears; a
  job that does not set it clears only tiles a primitive touched.
- **`ISP_RGN` is size-dependent.** A fixed value hangs renders larger than
  about 512 pixels on a side. The value must be computed from the macrotile
  size.
- **38-bit data addresses.** The firmware's data addresses must stay below
  2^38. Larger heap/BO addresses can stall the geometry job without an MMU
  fault.
- **Free-list / PM slot reuse.** Batches cut short by a VM or free-list
  change can leave the registration open. This is a known firmware-race
  area; do not stress it while testing.
- **No hardware video decode, no display scanout integration yet** beyond the
  simple framebuffer path.

## Testing

1. Boot with `drm.debug=0x1f powervr.apple_fw_debug=1` in
   `EXTRA_CMDLINE`.
2. Check `dmesg` for `powervr`, `pvr`, firmware boot, and MMU faults.
3. Run the Mesa G9P Vulkan path (`vulkaninfo`, a simple triangle) or the
   software fallback.
4. If a job hangs, `NOREBOOT=1` keeps the log on screen; the firmware trace
   ring is dumped by `pvr_apple_t8010_report_hang()` when
   `apple_fw_debug` is set.

## Firmware

`firmware/apple/gfx-t8010.bin` is **original firmware** compiled from this
project's own source code, not an Apple binary. It is tracked in the repository
and built into the kernel image. The `apple/` path is only the hardware target.
See [`FIRMWARE-AND-LEGAL.md`](FIRMWARE-AND-LEGAL.md).
