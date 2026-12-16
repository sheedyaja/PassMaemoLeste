# PassMarketOS: plan for postmarketOS on the BlackBerry Passport

Date: 2026-12-15. Inputs: PassDroid (`~/Documents/PassDroid/passport-android`, state of 2026-12-15) and
Passport Linux (gitlab.com/blackberry-10-linux/Blackberry-10-Linux-Passport, now **v0.3**; the clone in
PassDroid's `upstream/` is the older commit `015cc4b`, before v0.3).

Nothing in this plan has run on a phone. Paths and options marked **(check)** come from memory of how
postmarketOS works and must be checked against current pmaports and pmbootstrap before they are used.

## 1. The idea in one paragraph

Use the same boot path as Debian and PassDroid. BB10 starts from the eMMC as usual. The rooted BB10 helper
runs `qload`, which stops QNX and enters the Passport kernel (Linux 7.3.8). That kernel then mounts a
**postmarketOS** root from the microSD card in place of Debian or Android. When Linux reboots or powers
off, the `passport-handoff` driver stops feeding the PMIC watchdog, and BB10 comes back. Nothing is
flashed and the eMMC is never registered.

postmarketOS fits this phone better than Android in one big way. It uses the mainline stack that
PassDroid had to put under Android piece by piece: Mesa freedreno with no gralloc or hwcomposer, ALSA UCM
in place of an audio HAL, libcamera directly in place of a HAL3 shim, and ModemManager in place of a RIL.
The Android 12 radio limit that blocks the mainline telephony stack in PassDroid (`docs/harvest`, a4)
does not exist here.

## 2. What we reuse, what we replace

| Layer | Source | In PassMarketOS |
|---|---|---|
| `qload`, `tzpatch`, watchdog key (`P`), BB10 app | Passport Linux `launcher/` | Reuse unchanged |
| BB10 chooser app | PassDroid `parts/11-boot-helper` | Add a third choice: "Boot to postmarketOS" |
| Kernel 7.3.8 + 21 Passport commits | `Blackberry-10-Linux-Passport-Kernel` | Package as `linux-blackberry-passport` (armv7), plus PassDroid's fixes (below) |
| Device tree | `launcher/dts` + PassDroid dtb work | Same dts; pmOS cmdline; `linux,initrd-end` rewritten for every new initramfs |
| Out-of-tree modules | `bb10_spf2`, `kpwr-poll`, `passport-usbin`; PassDroid `modemlink`, `qmux`, `bamdmux`, sound | One `passport-modules` package, or moved into the kernel tree |
| Initrd duties | `launcher/initrd/init` | A pmOS initramfs hook (target), and a copy of the upstream initrd for the first boots |
| Root file system | Debian forky image | pmOS edge, armv7, built by `pmbootstrap` |
| Input daemons, key bar, Passport Keys | `image/src/{touchpadd,wvkbd,passport-keys}` | Alpine packages (APKBUILDs); check they build on musl |
| Mesa a3xx fixes | `image/src/mesa/patches` | Patched Mesa in the device package first; send upstream to Mesa |
| Modem, audio, camera, heat research | PassDroid parts 08, 12, 13, 15, 16 | Same kernel work; userspace swaps to MM, UCM, libcamera |

### Kernel patches from PassDroid that pmOS needs from day one

- `sched-pelt-removed-32bit.patch`: fixes the 32-bit PELT sum, which held all four cores at 2.19 GHz.
  Without it the phone runs hot on any 32-bit userspace.
- `spin-table-highmem.patch`: without it a boot can come up on 1 core.
- `max17042-present.patch`: without it the battery reads as absent.
- `nl80211-sta-info-noflag.patch`: without it Wi-Fi RSSI reads -127.
- `cgroup-sys-nice.patch`: needed if the UI session uses cgroups the same way.
- GPU: always on, plus the autosuspend values (upstream `passport-gpu-on.conf`, `passport-gpu-autosuspend.conf`).
  PassDroid's GPU pm patches go in only after they are proven.

Do not take: anything Android-only (binder, the `BR_TRANSACTION_PENDING_FROZEN` workaround, Android config fragments).

## 3. Boot design

### 3.1 Card layout

| Part | Type | Label | Holds |
|---|---|---|---|
| p1 | FAT32, 256 MiB to 1 GiB | `pmOS_boot` | zImage, initramfs, dtb, `sums.txt`; firmware drop folder; `INSTALL-LOG.txt` / boot logs |
| p2 | ext4 | `pmOS_root` | postmarketOS root |

p1 must be FAT so BB10 can read it. That makes it the hand-off folder between pmOS and BB10. pmbootstrap
can make the boot partition FAT32 (`deviceinfo_boot_filesystem="fat32"`) **(check)**. Check that it writes
an MBR table, not GPT, and that BB10 mounts it.
Use a **separate card** from Debian and Android at first, as PassDroid part 03 recommends.

### 3.2 From pmOS to BB10's staging folder

`qload` reads zImage, initrd and dtb from BB10 storage (`/var/rootdata/linux/...`), and the dtb's
`linux,initrd-end` must match the exact initrd size. On pmOS the initramfs is rebuilt on every kernel or
hook update, so:

1. pmOS side: a post-install trigger in the device package, run after mkinitfs/boot-deploy **(check hook
   name)**. It copies zImage and the initramfs to p1, writes a dtb with `initrd-end` set (the
   `mk-dtb.sh` logic with `fdtput`) and writes `sums.txt`.
2. BB10 side: a new `pmos-go.sh`, modelled on `linux-go.sh` and PassDroid's `android-go.sh`. It does the
   heat gate (40 °C), copies from p1 to `/var/rootdata/linux/pmos/`, checks the sums, does a loader dry
   run, runs `tzpatch`, stops USB and starts the hand-off. It keeps the last good set as `.orig` for
   rollback.
3. Command line: upstream's `kx.*` arguments plus pmOS's own **(check: `pmos_boot_uuid` / `pmos_root_uuid`
   or label lookup)**. The `kx.tzc`/`kx.tzp` placeholders must keep their exact length.

### 3.3 Initramfs: two stages

- **Stage A (first boots, quickest path):** a copy of the upstream `launcher/initrd/init` with
  `ROOT_LABEL=pmOS_root` (v0.3 already reads it from `/etc/device.conf`). It hands over with
  `switch_root /sd /sbin/init` and skips pmOS's initramfs. This proves the rootfs and kernel before the
  pmOS boot code is involved.
- **Stage B (the real port):** pmOS's own initramfs with a device hook that keeps every hardware duty, in
  this order (AGENTS.md rule 3):
  1. Hand-off parameters: **deadman 180 s, always armed** (the power button is dead), maxrun 0, plus `alive` pings.
  2. `modprobe bb10_spf2` first.
  3. Wait until uptime is 15 s, then `sdhci-msm`, then sleep 5. Only then may pmOS look for its partitions.
  4. Any failure calls `mb-end` (back to BB10) in place of pmOS's debug shell: the shell is useless with no USB.
  5. Wi-Fi (`brcmfmac`) after the root is mounted, with its firmware in the rootfs. This avoids putting
     firmware in the initramfs.

### 3.4 Watchdog, power-off and reboot

- `passport-alive.service`: writes `alive` every 15 s, and stops when shutdown starts (PassDroid
  `parts/02-boot-glue/DESIGN.md`).
- `50-passport-mb-end` systemd-shutdown hook (from upstream): deadman=1, unbind, wait. Both reboot and
  power-off return to BB10.
- Use **systemd** pmOS (the default for Phosh/Plasma on edge), so the upstream units carry over directly.
  An OpenRC build would need the same three things written as OpenRC scripts.

### 3.5 Debugging with no USB

pmOS's usual debug path (USB networking at 172.16.42.1, the initramfs telnet shell) **does not work**:
USB is switched off before the hand-off. Instead:
- Stage A/B init appends its log to p1 (as upstream's `INSTALL-LOG.txt`) and syncs it.
- SSH over Wi-Fi from first boot. A `wifi.txt` on p1, read once by a first-boot unit, sets up the network.
- Keep PassDroid's live kmsg streaming idea and `panic_on_oops=0`. Look at pstore/ramoops: no reset log
  survives today, and silent resets (PMIC `0x88110200`) are still open. Boot 55 showed BB10 alone resetting
  with the same code, so suspect the hardware too.

## 4. Firmware

BB10 firmware cannot go in pmaports. Do as upstream does: a BB10-side `get-firmware.sh` (root) copies the
files from the user's own BB10 to p1/`firmware/`, and a first-boot unit installs them to
`/lib/firmware/postmarketos/` **(check path)**.

| Firmware | BB10 source | Needed for |
|---|---|---|
| brcmfmac Wi-Fi + nvram, BT patch | upstream `get-firmware.sh` | Wi-Fi, Bluetooth |
| A330 `a330_pm4/pfp` | Linux firmware (free) | GPU |
| ADSP `dsp2.mbn` | `/radio/lib/firmware` (PassDroid 08) | Sound |
| Modem | not needed while the modem is **adopted** (BB10 leaves it running) | — |

## 5. Phases

Each phase ends with a test on the phone and a rollback file, as in PassDroid. Every phone step needs
the user's OK first.

### P0. Workspace (on the Mac)
- `pmbootstrap init` with a new device `blackberry-passport`, armv7. Use a case-sensitive volume or a
  Linux VM (Colima), as the kernel build already does.
- Make `device-blackberry-passport` (deviceinfo, `flash_method=none`, modules list, hooks) and
  `linux-blackberry-passport` (APKBUILD building the 7.3.8 tree with clang/LLVM, `passport_defconfig` plus
  a pmOS fragment).
- Run `pmbootstrap kconfig check` and fix what it reports. Expect cgroup/BPF items for systemd. Check
  each fix against PassDroid's `android.config` before turning it on.
- **Done when:** `pmbootstrap build` gives a kernel and `pmbootstrap install --sdcard` (or `--split`
  images) gives a p1/p2 image. Nothing touches the phone.

### P1. First boot, console only (Stage A initrd)
- pmOS `console` UI, systemd, sshd, NetworkManager, `passport-alive`, shutdown hook.
- Write the card from the Mac. Add a "postmarketOS" button to the Boot Helper, or launch by hand with
  `pmos-go.sh`.
- **Done when:** SSH over Wi-Fi works, `reboot` returns to BB10, a broken root returns to BB10 by the deadman.

### P2. Real pmOS initramfs (Stage B) and kernel updates
- Device hook as in 3.3. Run `apk upgrade` with a new kernel, the trigger restages, BB10 verifies, and
  the next boot runs the new kernel. Keep `.orig` for rollback.
- **Done when:** a kernel update over Wi-Fi boots with no Mac steps.

### P3. Debian parity, Phosh
- Phosh (proven on this phone by upstream), Mesa with the a3xx patches, `FD_MESA_DEBUG=inorder`,
  `WLR_NO_HARDWARE_CURSORS=1`.
- Package `passport-touchpadd`, `wvkbd-bar`, Passport Keys and keyd config as APKBUILDs. Fix any glibc-only code for musl.
- Battery (max17042), charger (`passport-usbin`), thermal (`bb10_spf2`, 80 °C trip), s2idle from v0.3,
  backlight, Bluetooth.
- **Done when:** the upstream "What works" table is matched, and a 2 h use test passes with no reset.

### P4. Modem: data and SMS through ModemManager
- Kernel: PassDroid's adoption path. `passport-modemlink` registers the SMD edge without restarting the
  modem, and `passport-bamdmux` gives `rmnet0`. Then bind **`rpmsg_wwan_ctrl`** to the `DATA*_CNTL`
  channels so they appear as `/dev/wwan0qmi0`, the port ModemManager's `qcom-soc` plugin expects. This
  takes the place of PassDroid's own `qmux` char device.
- Userspace: ModemManager, libqmi, `msm-modem` udev rules **(check package names)**. No rmtfs/remoteproc
  while the modem is adopted.
- Rules: never write EFS or NV; BB10 Mobile Network OFF before launch (boot 33).
- **Done when:** `mmcli -m any` shows signal, a data connection browses, and SMS sends and receives.

### P5. Sound and calls
- Kernel: PassDroid part 08 (ADSP, SLIMbus, WCD9320). Load the ADSP node **after** boot (it was the suspect
  in boots 22-24), and keep BB10's speaker gain as the ceiling.
- Userspace: ALSA UCM profile for the Passport (speaker, handset mic, then earpiece and headset).
- Calls: q6voice from msm8916-mainline `wip/msm8916/7.3` with the Z2 msm8974 changes, plus `q6voiced`.
  `callaudiod` and Phosh Calls handle the rest. VoLTE depends on BB10's modem IMS (PassDroid gate 1). Try
  81voltd only after that answer.
- **Done when:** a voice call works in both directions.

### P6. Camera
- PassDroid `parts/13-camera` (CAMSS 8974, IMX135 driver). libcamera soft-ISP works on pmOS as it is;
  apps are GNOME Snapshot / Megapixels.
- Autofocus: the AF/OIS chip at 0x24 needs the power rail BB10 turns on. That is the same open problem as in PassDroid.
- **Done when:** Snapshot takes a photo.

### P7. Sensors, power, polish
- Sensors (LSM303D, L3GD20, VL6180 wiring from BBAndroids) then `iio-sensor-proxy`. Vibrator, LED and
  keyboard backlight go only through the PMIC write gate.
- Deep sleep (vmin / XO shutdown) is the shared open problem with PassDroid (`parts/13-heat`). Work on it
  once, in the kernel, for both projects.

### P8. Install and upstream
- Install with no computer: a BB10-side `pmos-get.sh` downloads a signed image to p1, and the Stage B hook
  writes p2 on a marked install boot. This follows upstream's `install_from_card` and `kx.prepare` flow.
- pmaports merge request for `device/testing/device-blackberry-passport` and the kernel package. Firmware
  stays out; the boot method needs a wiki page.
- Long term: rebase the Passport commits onto the msm8974-mainline tree that pmOS's
  `linux-postmarketos-qcom-msm8974` uses, so heat, camera and modem fixes are shared with other 8974 phones.

## 6. Hard rules (carried over from PassDroid AGENTS.md)

1. Never write the eMMC, BB10 boot areas, or modem EFS/NV. The kernel never registers the eMMC. Keep the PMIC write gate.
2. Keep every upstream initrd duty (thermal first, 15 s before SD host, watchdog, `mb-end` on failure).
3. Deadman armed in every boot (the power button is dead). The battery pull is the manual reset.
4. No firmware, keys, `P`, IMEI, serials or MACs in the repo.
5. Ask the user before any phone step: staging, restarting, writing the card or BB10.

## 7. Decisions for the user

| Question | Recommendation |
|---|---|
| UI | Phosh (proven on this phone). Console for P1 |
| Init system | systemd (upstream units carry over) |
| Kernel base | Passport 7.3.8 now; msm8974-mainline rebase in P8 |
| Card | A separate card for pmOS at first |
| Where this repo lives | `~/PassMarketOs`, with `upstream/` read-only clones as in PassDroid |

## 8. Risks

- **Silent resets** (`0x88110200`) happen on Android, and once in BB10 alone. pmOS will likely see them
  too. Get a log that survives the reset early (P1).
- **Heat / no deep sleep**: idle is about 500 mA. pmOS has less background load than Android with Google
  apps, but battery life stays short until vmin works.
- **musl**: touchpadd, the key bar or the PassDroid tools may assume glibc.
- **pmOS initramfs assumptions** (USB debug, root found at once, firmware in the initramfs) all need device overrides.
- **Kernel updates** must never leave BB10 with a dtb whose `initrd-end` does not match. The BB10 sum
  check plus the `.orig` rollback is the safety net.
