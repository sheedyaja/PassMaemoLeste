# L0b brief: finish L0

Continue the L0 work in `/Users/sheedy/PassMarketOs/leste/`. Every hard rule in `L0-BRIEF.md` still applies
(no phone, no disk devices, PassDroid read-only, big data on `/Volumes/leste-build/`, one Colima VM at a
time, nothing committed). Your previous run ended before step 6 and wrote no report. A review found the gaps
below. Do them in order.

Important: in print mode your session ends when you stop answering. **Do not leave a build running in the
background and end your turn.** Run long builds in the foreground (or poll them until they finish) so you
see the result before you write the report.

## 1. Kernel: add the Passport Linux v0.3 patches

`/Users/sheedy/Documents/PassDroid/passport-android/parts/09-v03/01-*.patch` … `07-*.patch` are the seven
upstream v0.3 commits after `e82b94ab` (read that folder's README). Copy them into `leste/kernel/patches/`
so they apply **before** the four PassDroid patches (rename to keep order, e.g. `0001-…` to `0007-…` then the
existing four). Rebuild with `mk-deb.sh`. Bump the package revision. Record in the report which patches
applied and the new `.deb` name and size. If one does not apply, stop this step and say which.

Also make the kernel release string not end in `-dirty` if that is easy (e.g. apply patches with `git am` or
commit them in the throwaway clone); if not easy, leave it and say so.

## 2. SSH and passwords

Match upstream Passport Linux: **key-only SSH, no default passwords.**
- In `debos/passport.yaml`: no `root:toor`; root password locked. The user account (`user`) gets no password
  by default (locked, or empty with sudo only from the console: pick what Leste's own images expect for the
  Hildon session to log in, and say which).
- Ship `/etc/ssh/sshd_config.d/10-passport.conf` in `leste-config-passport` with
  `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, `PermitRootLogin no`.
- An `authorized_keys` file is NOT added by the build. Document in `leste-config-passport/README.md` that the
  user puts their public key on the card's FAT partition as `authorized_keys`, and add a small first-boot
  OpenRC service that copies `/boot-fat/authorized_keys` (or wherever p1 is mounted; add an fstab line for
  `LABEL` of p1 if needed, read-only is fine) to `~user/.ssh/authorized_keys` with correct modes.

## 3. Shutdown path: prove the ordering from source

The package displaces `/etc/init.d/halt` and `/etc/init.d/reboot` and adds `passport-mb-end` to the
`shutdown` and `reboot` runlevels. Check this against the actual Devuan Excalibur packages, not memory:
download (in a container) the `openrc`, `sysvinit-core`/`sysv-rc` and `initscripts` packages for
excalibur armhf, read how runlevel 0/6 is executed under OpenRC on Devuan (`/etc/init.d/rc`, `/etc/inittab`,
`openrc shutdown`), and write down in the report the exact order of what runs at `poweroff` and `reboot`, with
file and line references. Fix the package if the order is not what it assumes. Also confirm that
`hildon`/`mce` power-off paths (Leste's own power menu) end in the same runlevels.

## 4. Step 6: build the rootfs tarball

Follow L0-BRIEF step 6 and the VM rules: copy what you need out of `default`, `colima stop default`,
`colima start android`, build in a `leste-*` container/volume with debos (use debos-leste's own container
setup if it has one), with `local_debs` pointing at both Passport debs. Put the tarball in
`/Volumes/leste-build/out/`. Then `colima stop android` and `colima start default` so both VMs are as they
were. List the tarball size and check inside it: `/sbin/init`, `/lib/modules/<KREL>`, the Passport OpenRC
services in their runlevels, sshd config, no `toor`, no authorized_keys.

If the build fails, record the exact error and what you tried; do not fake an output.

## 5. Report

Write `leste/L0-REPORT.md` (headings: Summary, Deliverables, What was run, Not verified, Open questions,
Blocked steps). Cover both runs (L0 and L0b). Everything is "not verified on the phone".
