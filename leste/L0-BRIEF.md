# L0 brief: Maemo Leste build setup for the BlackBerry Passport

You are doing phase **L0** of `/Users/sheedy/PassMarketOs/MAEMO-LESTE-PLAN.md`. Read that file first, then
`/Users/sheedy/Documents/PassDroid/passport-android/AGENTS.md` (hard rules) and
`/Users/sheedy/Documents/PassDroid/passport-android/parts/01-kernel-config/build.md` (how the kernel is built).

## Goal

On this Mac only, set up everything needed to produce a Maemo Leste armhf root file system for the Passport:
a debos recipe, a `leste-config-passport` package, and a Debian kernel package from the existing Passport
kernel build. No phone, no card.

## Hard rules

1. **Never touch the phone or any disk device.** No `ssh`/`scp` to the phone, no `adb`, no `dd`, no
   `diskutil`, nothing under `/dev/`, no writing to an SD card. This phase is host-only.
2. Write sources, scripts and the report in `/Users/sheedy/PassMarketOs/leste/`. Put large things (upstream
   clones, downloads, build trees, rootfs tarballs, debs) in **`/Volumes/leste-build/`**: a 200 GB case-sensitive
   APFS volume on the external T7 SSD, already mounted. Treat `/Users/sheedy/Documents/PassDroid` as
   **read-only** (copy what you adapt). On the T7 itself (`/Volumes/T7 Shield/`) touch nothing except inside
   `/Volumes/leste-build/`: the T7 holds the user's other data.
3. **Disk and VMs:** the Mac's internal disk has only ~22 GB free; keep big data off it. The Mac has 16 GB RAM,
   so only **one** Colima VM may run at a time.
   - Colima `default` (running, 8 GiB RAM, 60 GiB disk on the internal drive) holds the existing kernel build
     (see build.md). Use it only for step 5 (kernel package), and copy the results out to `/Volumes/leste-build/`.
   - Colima `android` (stopped, 12 GiB RAM, 280 GiB disk on the T7) is the VM for the rootfs build (step 6). Its
     disk holds PassDroid's Android build: do not delete or modify anything already in it; use a new Docker
     volume or container named `leste-*`. To switch: `colima stop default`, then `colima start android`. When
     finished, leave `android` stopped and `default` running as they were. HANDOFF says android "needs its swap
     re-added before a build": check `parts/04-android-tree` notes if memory runs out.
   - Do not create new VMs or resize disks. Neither VM mounts `/Volumes`: move files in and out with
     `docker cp`, or through the Mac home folder (which Colima mounts) and then onto `/Volumes/leste-build/`.
4. No firmware, blobs, keys, serials or MAC addresses in any file you write.
5. Do not commit, push, or publish anything. Do not install software on the Mac itself with brew/pip unless
   it is unavoidable; prefer containers.
6. If an input is missing (a repo that will not clone, a tool that does not work), write that down and stop
   that step. Do not invent substitutes or fake outputs.

## Steps

1. **Find the sources.** debos-leste (github.com/maemo-leste/debos-leste returned 404; Leste's CI is on
   Forgejo, so look for their Forgejo instance from maemo-leste.github.io and leste.maemo.org), leste-config
   (github.com/maemo-leste/leste-config), and Leste's device bring-up docs. Clone shallow into
   `leste/upstream/` (read-only refs). Record URL and commit of each in `leste/SOURCES.md`.
2. **Learn the recipe format.** Read how an existing armhf device (Droid 4 or N900) and a Qualcomm device
   (pixel3a / oneplus6) are described: recipe files, device meta packages, kernel package names,
   `leste-config-<device>` contents. Summarise in `leste/NOTES.md`.
3. **Passport recipe.** Write `leste/debos/passport.yaml` (or whatever the format wants) for armhf that
   outputs a **rootfs tarball** (no bootloader, no boot partition: BB10's `qload` loads the kernel). Base it on
   the closest armhf device. Include: OpenRC, sshd, NetworkManager or Leste's network stack, hildon meta
   package, `leste-config-passport`.
4. **`leste-config-passport`.** Make the package skeleton in `leste/leste-config-passport/` following the
   leste-config README (`.leste` suffix files, `gen_displace`). First contents: OpenRC service
   `passport-alive` (writes `/sys/module/passport_handoff/parameters/alive` every 15 s, stops at shutdown),
   the shutdown hand-off exit (port of upstream `50-passport-mb-end` / PassDroid `mb-end-android`: sync,
   remount read-only, `deadman=1`, unbind `passport-handoff`, wait), `FD_MESA_DEBUG=inorder` environment,
   GPU always-on (upstream `passport-gpu-on.conf` / autosuspend 3000 ms as OpenRC/udev equivalents).
   Sources for these: `/Users/sheedy/Documents/PassDroid/passport-android/upstream/Blackberry-10-Linux-Passport/`
   (`image/files`, `launcher/initrd`) and `.../parts/02-boot-glue/`. Keep SPDX headers (GPL-3.0-or-later).
5. **Kernel package.** Find the existing Passport kernel build (Colima `default`, see build.md and
   `parts/01-kernel-config/m1/README.md`). Write `leste/kernel/mk-deb.sh` that packages zImage, modules,
   dtb and the out-of-tree modules into `linux-image-7.3-passport_*.deb` (armhf). Include the PassDroid kernel
   patches listed in MAEMO-LESTE-PLAN.md §5 L0 if the existing build lacks them (check which are applied; do
   not rebuild if they already are). Build it if the kernel outputs exist; if not, write the script and say so.
6. **Try a build** of the rootfs tarball in Docker in Colima `default`, if disk allows. Note every failure.
7. **Initrd change (script only, not built into anything for the phone):** a copy of upstream
   `launcher/initrd/init` in `leste/initrd/init` that mounts root label `leste-root`, runs
   `switch_root /sd /sbin/init`, and keeps `deadman=180` armed (writes `alive` during the initrd). Keep every
   other duty unchanged and in order.

## Report

Write `leste/L0-REPORT.md` with: Summary, Deliverables (paths), What was run (commands and results), Not
verified (everything that has not run on the phone — that is all of it), Open questions, and which steps
were blocked and why. Be exact; do not claim anything you did not see happen.
