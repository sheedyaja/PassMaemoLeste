# PassMaemoLeste

**Maemo Leste on the BlackBerry Passport (SQW100, MSM8974 Pro, Adreno 330).**

No flashing and no eMMC swap. A rooted BB10 hands the phone over to a Linux kernel, the root file system
lives on a microSD card, and every reboot or power-off returns the phone to BB10.

> Status: **experimental bring-up.** Maemo Leste boots to the Hildon desktop with Wi-Fi, SSH, touch,
> keyboard and GPU acceleration. Modem, sound and camera do not work yet. See [ROADMAP.md](ROADMAP.md).

## How it boots

1. BB10 (rooted) runs `leste-go.sh`. It checks the staged files and the battery temperature, patches the
   watchdog, stops USB and runs `qload`.
2. `qload` stops QNX and starts the Passport kernel (Linux 7.3.8 plus Passport and PassDroid patches) with
   our initrd.
3. The initrd does the hardware duties in order (thermal driver first, a 15 s wait before the SD host,
   the hand-off watchdog), mounts the card root `leste-root` and runs `switch_root` to OpenRC.
4. `passport-alive` keeps the hand-off watchdog fed. On shutdown, `passport-mb-end` remounts read-only
   and lets the PMIC watchdog bring BB10 back. The power key is dead on the test phone, so the deadman is
   armed on every boot.

Nothing writes the eMMC, BB10's boot areas, or the modem's EFS/NV.

## Repository layout

| Path | What |
|---|---|
| [`MAEMO-LESTE-PLAN.md`](MAEMO-LESTE-PLAN.md) | The port plan: phases L0–L8, boot design, risks |
| [`PLAN.md`](PLAN.md) | The earlier postmarketOS plan (same boot path), kept for reference |
| [`ROADMAP.md`](ROADMAP.md) | Current status by phase |
| `leste/debos/` | debos recipe `passport.yaml`: builds the armhf rootfs tarball |
| `leste/boot/` | BB10-side launcher (`leste-go.sh`), installer, boot-set and card-image scripts |
| `leste/initrd/` | The initrd `init` |
| `leste/kernel/` | Kernel patches (PELT 32-bit, spin-table highmem, max17042, nl80211…) and `mk-deb.sh` |
| `leste/leste-config-passport/` | Device config package (`config-package-dev`, `.leste` displace files) |
| `leste/overlay/` | Rootfs overlay: display, MCE, Wi-Fi and boot-log services, GTK settings |
| `leste/src/passport-tap/` | GTK2 module that makes a tap activate icon views (Hildon wants a double-click) |
| `leste/NOTES.md`, `leste/SOURCES.md` | Notes on how Leste recipes and packages work; upstream sources used |

## Building

You need Docker. On Apple Silicon this works through Colima with `qemu-arm` binfmt.

1. **Kernel package:** build the Passport 7.3.8 tree with `leste/kernel/patches/`, then package it with
   `leste/kernel/mk-deb.sh`, which makes `linux-image-7.3-passport_*_armhf.deb`.
2. **Config package:** `cd leste/leste-config-passport && dpkg-buildpackage -us -uc -b` inside a
   Devuan Excalibur / Debian Trixie container.
3. **Rootfs:** run debos on `leste/debos/passport.yaml` with `-t local_debs:<dir>` pointing at both debs.
   See [`leste/debos/README.md`](leste/debos/README.md).
4. **Boot set and card:** `leste/boot/mk-leste-boot.sh` makes zImage, initrd and dtb.
   `leste/boot/mk-card-image.sh` makes the card image (FAT p1 `LESTE`, ext4 p2 `leste-root`).
   Optional inputs are your SSH `authorized_keys` and a Wi-Fi file.
5. **On the phone (BB10, root):** `leste-install.sh` stages the boot set and `leste-go.sh` launches it.

Firmware (Wi-Fi, Bluetooth, ADSP) comes from **your own phone's BB10** and is never shipped here.

## Logging in

- SSH is key-only. Put your public key as `authorized_keys` on the card's FAT partition. The root and
  `user` passwords are locked.
- Under Linux there is no USB, so debugging is SSH over Wi-Fi. Per-boot logs are written to
  `leste-logs/` on the FAT partition, which BB10 can read.
- If no SSH login happens within 10 minutes, the phone returns to BB10 by itself. Create
  `leste-dev/stay` on the FAT partition to stop that.

## Safety rules

1. Never write the eMMC, BB10 boot areas, or modem EFS/NV.
2. Keep every upstream initrd duty (thermal first, SD host delay, watchdog, return to BB10 on failure).
3. Keep the deadman armed on every boot. A battery pull is the manual reset.
4. No firmware, keys, watchdog value, IMEI, serials or MAC addresses in this repo. See [SECURITY.md](SECURITY.md).

## Credits

Built on [Passport Linux](https://gitlab.com/blackberry-10-linux/Blackberry-10-Linux-Passport) (the `qload`
hand-off, kernel and initrd), PassDroid (kernel fixes, launcher and boot glue) and
[Maemo Leste](https://maemo-leste.github.io/) (`debos-leste`, `leste-config`, Hildon).

## License

Files carry `SPDX-License-Identifier` headers, mostly GPL-3.0-or-later, as do the upstream works they
derive from. Kernel patches follow the kernel's GPL-2.0.
