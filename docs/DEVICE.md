# Device data

## iPhone 7 (A10 Fusion)

| Field | iPhone9,1 | iPhone9,3 |
|---|---|---|
| Apple board | D10AP | D101AP |
| SoC | Apple T8010 (A10 Fusion) | Apple T8010 (A10 Fusion) |
| CPU | 2x Hurricane + 2x Zephyr, arm64 | same |
| GPU | PowerVR GT7600 Plus, Rogue, 6 clusters | same |
| RAM | 2 GB LPDDR4 | 2 GB LPDDR4 |
| Display | 4.7" 1334x750, 326 ppi | same |
| Storage | 32 / 128 / 256 GB | 32 / 128 / 256 GB |
| Camera | 12 MP rear, 7 MP front | same |
| Connector | Lightning | Lightning |
| Bootrom | checkm8-vulnerable (A5-A11) | same |

Model strings used in the kernel DTS:

| File | `model` | `hardware-model` | `compatible` |
|---|---|---|---|
| `arch/arm64/boot/dts/hx/hx-h9p-d10.dts` | `Apple iPhone 7 (D10AP, iPhone9,1)` | `D10AP` | `apple,iphone9,1`, `apple,t8010`, `hx,h9p` |
| `arch/arm64/boot/dts/hx/hx-h9p-d101.dts` | `Apple iPhone 7 (D101AP, iPhone9,3)` | `D101AP` | `apple,iphone9,3`, `apple,t8010`, `hx,h9p` |

`hx,h9p` is kept last so the existing Sandcastle machine match keeps working.
`apple,t8010` lets the Apple GPU and other T8010 drivers bind by SoC.

## What the kernel exposes

- `earlycon=hx_uart,0x20a0c0000` and `console=ttyHX0` for the debug UART.
- The APFS volume is mounted read-only by the initrd; the OS images are files
  on it and are loop-mounted.
- The PowerVR driver binds `apple,t8010-gpu` (see `docs/GPU.md`).

## Storage layout

```
APFS container (shared with iOS)
├── iOS volumes (untouched)
└── APFS volume "Arch"
    ├── nand.img      ext4, mounted at /
    ├── usr.img       ext4, mounted at /usr
    └── userdata.img  ext4, mounted at /home   (size chosen at install)
```

The APFS driver in the kernel is **read-only on purpose**. That is why `/`,
`/usr`, and `/home` are loop-mounted files rather than APFS subvolumes.
