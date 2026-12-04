# Disclosure

Read this before installing or booting anything from this repository.

## This is not a supported Apple product

Arch on Apple is an independent, experimental research project. It is not
affiliated with, endorsed by, or supported by Apple, Corellium, palera1n, the
Arch Linux ARM project, or OrchardLinux. Running it may violate the Apple
software licence and your carrier contract, and may void your warranty.

## Risk of damage

- The boot chain uses the **checkm8** bootrom exploit through palera1n and a
  custom PongoOS. A mistake, an interrupted USB transfer, a bad kernel, or a
  dead battery during the process can leave the phone unable to boot.
- The install writes into the phone's **shared APFS container**. iOS and Arch
  share that container. Never restore, erase, or repartition the device, and
  never enable experimental APFS write support in the kernel. A restore wipes
  everything, including iOS.
- Use a spare iPhone 7. Do not use your only phone, and do not rely on this
  device for calls, emergency services, banking, or authentication.

## Data and privacy

- The install creates and writes `nand.img`, `usr.img`, and `userdata.img` on
  a new APFS volume. It does not touch the iOS data volume, but a bug or a
  full disk can still corrupt the container.
- `install.sh` talks to iOS over SSH. Rootless palera1n's default credentials
  are well known. Change the password and keep the phone off untrusted
  networks while jailbroken. `config.env` is git-ignored; never commit it.
- Arch runs with no security hardening guarantee. Do not sign into accounts
  you care about, and assume anything on the device is readable by anyone who
  has the phone.

## Firmware and Apple code

This repository does **not** distribute Apple firmware, kernelcaches, device
tree dumps, or iOS binaries. The touch/Wi-Fi firmware is copied on the device
from your own iOS install. The GPU firmware
(`firmware/apple/gfx-t8010.bin`) is
**original firmware compiled from our own source code**, not Apple firmware,
and is included with this project.

The kernel is GPL-2.0. The custom GPU driver, the original GPU firmware, and
the scripts here keep their own licences. Do not upload Apple firmware or
extracted iOS data to the repository or to Releases.

## Hardware limits

- **Tethered boot:** the phone must be connected to a Linux host and started
  through checkm8/PongoOS on every boot. It cannot boot Arch on its own.
- **No cellular, audio, camera, Bluetooth, or hardware video decode.** The
  modem is not usable from Arch. The device is not a phone while in Arch.
- **GPU is experimental.** The PowerVR driver has known rendering issues.
  Expect corruption, hangs, or a blank screen with hardware rendering; use
  software rendering unless you are testing the driver.
- Thermal and battery behaviour is not tuned. The phone may run hot or shut
  down under load.

## Legal

You are responsible for how you use this. Only run it on hardware you own.
Do not use it to bypass activation locks, DRM, or carrier locks, and do not
distribute Apple code or firmware. If you are not comfortable with these
risks, do not install it.
