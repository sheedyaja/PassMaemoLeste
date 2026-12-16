# Maemo Leste on the BlackBerry Passport: port plan

Date: 2026-12-15. A companion to `PLAN.md` (postmarketOS). Built on the same facts: Passport Linux v0.3
(Debian + Phosh) and PassDroid (`~/Documents/PassDroid/passport-android`).

Nothing here has run on a phone. Items marked **(check)** come from pages that did not load or from
memory. Look them up in the Maemo Leste sources, wiki or IRC (#maemo-leste) before relying on them.

## 1. Why Leste, in short

- **Same base as the Linux that already works.** Leste Excalibur is Devuan Excalibur, which is Debian Trixie
  without systemd. It still builds armhf. Passport Linux is Debian armhf with glibc, so the kernel, modules,
  firmware, touchpad daemon and keyd carry over unchanged. There is no musl port and no new initramfs.
- **Made for keyboard phones** (Nokia N900, Motorola Droid 4).
- **Other Qualcomm phones are already supported** (OnePlus 6, Pixel 3a). They are on newer 64-bit SoCs,
  but Leste already has Qualcomm kernel packaging and Qualcomm userspace (`qcom-openrc-init`).

What Leste does not bring: a working Passport desktop. Hildon was designed for 800×480 landscape, and
the Passport has a 1440×1440 square screen.

## 2. What we know about Leste (2026)

| Fact | Source |
|---|---|
| Release "Excalibur", Devuan Excalibur (Debian Trixie) base; CI builds amd64, armhf, arm64 | Release post 2026-08-14, wiki main page |
| armhf devices: N900, Droid 3/4, A20-OLinuXino-LIME2; N950 community build | Release post, wiki, github.com/smatkovi |
| Qualcomm: OnePlus 6/6T (`linux-image-6.12-sdm845`), Pixel 3a (`linux-image-6.12-sdm670`) + `qcom-openrc-init`; calls work, "modem support is in the works" | Release post |
| Init: OpenRC **(check)**: only hint is the name `qcom-openrc-init`; no systemd anywhere | Release post |
| UI: Hildon on **X11**. hildon-desktop is a compositing window manager that draws everything "through the Clutter canvas library and OpenGL ES v2.0" and uses X Composite | hildon-desktop README |
| Audio: PipeWire (moved from PulseAudio) | Release post |
| Telephony: **ofono** + telepathy-ring, with sphone (calls) and Conversations (SMS). Works on the Droid 4 | Droid 4 wiki, Status page |
| Images: **debos-leste** (YAML recipes, based on Mobian's mobian-recipes), replacing the old image-builder. The GitHub URL 404s; it probably lives on their Forgejo **(check)** | Release post |
| Device config: one Debian config package per device, `leste-config-<device>` (e.g. `leste-config-droid4`, `-n900`, `-pixel3a`, `-oneplus6`), plus `leste-config-common`; files with a `.leste` suffix, `gen_displace` makes the displace/install lists | github.com/maemo-leste/leste-config README |
| Device bring-up wiki page: 404, not read | — |

## 3. How it fits the Passport

| Piece | In Leste | Work |
|---|---|---|
| `qload`, `tzpatch`, BB10 app, Boot Helper | Unchanged; add a "Maemo Leste" choice to PassDroid's Boot Helper | Small |
| Kernel 7.3.8 + Passport commits + PassDroid fixes | Package as `linux-image-7.3-passport` (Debian kernel package) | Small (already builds) |
| Upstream initrd | Unchanged. It mounts the root by label and runs init. Change `switch_root` target from `/lib/systemd/systemd` to `/sbin/init`, and set the root label | Very small |
| Watchdog ping, return to BB10 on shutdown | Rewrite 3 systemd pieces as OpenRC services / a final halt hook | Small |
| Firmware (Wi-Fi, BT, ADSP) | As upstream: copied from the user's own BB10, never shipped | Small |
| `passport-touchpadd`, keyd | Same binaries (glibc armhf, evdev/uinput: no X11/Wayland dependency) | Small |
| Key bar `wvkbd-bar` | Wayland only: **drop**; use Leste's own on-screen keyboard or an X11 bar | Medium |
| Passport Keys app (GTK4) | Runs on X11; may look out of place in Hildon | Optional |
| GPU | Mesa freedreno A330 → X.org modesetting + glamor; hildon-desktop needs GLES 2.0 (A330 has 3.0). Upstream's a3xx Mesa patches and `FD_MESA_DEBUG=inorder` probably still needed | Medium, the first real unknown |
| 1440×1440 screen | Hildon theme, DPI and layout scaling; square = neither landscape nor portrait | **Large, the main unknown** |
| Modem | PassDroid kernel path (adopt BB10's running modem, BAM-DMUX `rmnet0`, QMUX channels) + **ofono** instead of ModemManager | Large (see 5.5) |
| Sound | PassDroid part 08 kernel work + ALSA UCM, through PipeWire | Same as any Linux |
| Camera | PassDroid part 13 kernel work + libcamera; needs a Hildon/X11 camera app | Large |

## 4. Boot design

Identical to Passport Linux. Only the root file system changes.

1. BB10 runs the helper, which runs `linux-go.sh` (or a `leste-go.sh` copy with its own staging folder),
   then `qload`, then the kernel. All upstream checks stay: heat gate, checksums, `tzpatch`, USB stopped.
2. The upstream initrd does its duties in order: hand-off parameters, `bb10_spf2` first, a 15 s wait
   before `sdhci-msm`, Wi-Fi, and `mb-end` on any failure. Then it mounts the card root (label, e.g.
   `leste-root`) and runs `switch_root /sd /sbin/init`.
3. **The deadman stays armed in every boot** (180 s), because the power button is dead (PassDroid
   decision). The upstream initrd turns it off in normal boots, so it needs a small change: keep
   `deadman=180` and write `alive` until the service below starts.
4. A Leste service, `passport-alive`, writes `alive` every 15 s and stops when shutdown begins.
5. Shutdown and reboot end in the hand-off exit: deadman=1, unbind `passport-handoff`, wait. Under
   OpenRC this goes as late as possible in the halt/reboot path **(check where: a `local.d` stop script
   is too early; Devuan's final halt script or an OpenRC `shutdown` runlevel hook)**. Before that,
   remount everything read-only, as PassDroid's `mb-end-android` does.
6. Card: p1 FAT32 (BB10 reads it; logs, firmware drop, `wifi.txt`), p2 ext4 root. Use a separate card
   from Debian and Android at first.

No USB under Linux: all debugging is SSH over Wi-Fi plus logs written to p1.

## 5. Phases

Each phase ends with a test on the phone, a rollback, and a note of what was not proven. Every phone
step needs the user's OK first (PassDroid AGENTS.md rules).

### L0. Build setup (Mac only)
- Get debos-leste and leste-config **(check repo location)**. Build an armhf rootfs for an existing
  device (Droid 4 or the generic armhf target) in a Linux VM (Colima), to learn the recipe format.
- Add a `passport` recipe that outputs a **rootfs tarball**, not a bootable image (`qload` loads the
  kernel; no u-boot, no boot partition).
- Make `leste-config-passport` (empty at first) and the kernel package `linux-image-7.3-passport` from
  the existing kernel build, including the PassDroid fixes listed in `PLAN.md` §2: PELT 32-bit,
  spin-table highmem, max17042 present, nl80211.
- **Done when:** a tarball exists with our kernel modules in `/lib/modules/7.3.8-*` and the card image
  script (`mk-sd-root.sh`, adapted) makes a p2 image.

### L1. First boot to a console
- Devuan base, OpenRC, sshd, Wi-Fi from `wifi.txt` on p1, `passport-alive`, shutdown hook,
  `bb10_spf2` thermal, battery, the PassDroid kernel fixes.
- **Done when:** SSH over Wi-Fi works; `reboot` and `poweroff` return to BB10; a root with no init
  returns to BB10 by the deadman; a 1 h idle test passes.

### L2. Hildon on screen
- X.org modesetting on the msm DRM device with glamor, then hildon-desktop (GLES 2.0 via Mesa freedreno).
  Set the Passport environment for X too (`FD_MESA_DEBUG=inorder`); use upstream's patched Mesa if GTK or
  Clutter lock up the GPU.
- GPU kept powered as upstream does (`passport-gpu-on`, autosuspend 3000 ms).
- Touchscreen through libinput (the N900 just moved to libinput too).
- **Done when:** the Hildon desktop and task switcher run at a usable frame rate with no GPU hang in 30 min.

### L3. Square screen and keyboard
- Screen: try (in this order) Hildon's portrait mode at full size, then DPI/theme scaling in
  `leste-config-passport`. Look at how the Pixel 3a and OnePlus 6 configs handle a large, tall screen. The
  square panel may need a Hildon change (layout picks portrait or landscape by width vs height).
- Keyboard: keyd keeps the tap/hold symbol layout; add an `xkb`/hwdb mapping in the way the Droid 4 page
  does, so Hildon's input method sees the right keys. `passport-touchpadd` gives scroll and the cursor.
- On-screen keys: Leste's own virtual keyboard for Esc, Tab, Ctrl and arrows, or a small X11 key bar.
- **Done when:** the user can type, scroll and use the main apps (browser, terminal, settings) without a computer.

### L4. Daily basics
- Battery/charger (`passport-usbin`), backlight, s2idle from Passport Linux v0.3, screen blank and wake
  through MCE (Leste's power/display daemon) **(check MCE config keys for a device with no power button:
  wake by keyboard)**, Bluetooth.
- **Done when:** the upstream Debian "What works" table is matched, with a 2 h use test and no reset.

### L5. Modem: data and SMS
- Kernel: PassDroid's adoption path (`passport-modemlink`, `passport-bamdmux` giving `rmnet0`; QMI on the
  `DATA*_CNTL` SMD channels, exposed by `rpmsg_wwan_ctrl` as `/dev/wwan0qmi0`). No modem restart, no
  rmtfs, never any EFS/NV write.
- Userspace, two options:
  - **A (preferred if it works): ofono with its `qmimodem` driver.** Upstream ofono has a QMI driver; Leste's
    GitHub fork looked old and showed no QMI code **(check the active Leste ofono and whether qmimodem
    accepts a `/dev/wwan0qmi0` port, as it does for USB `cdc-wdm`)**. This keeps Leste's own call and SMS apps.
  - **B: ModemManager** (works without systemd) with a small bridge, or MM-based apps. Fall back to this
    only if A fails, because Leste's UI expects ofono.
- First ask: how does Leste's Pixel 3a / OnePlus 6 modem work go? It is the same problem on another Qualcomm SoC.
- **Done when:** data browses, and SMS sends and receives in Conversations. BB10 Mobile Network is off before each launch.

### L6. Sound and calls
- PassDroid part 08 kernel work (ADSP added after boot, SLIMbus, WCD9320), ALSA UCM profile through PipeWire,
  BB10's speaker gain as the ceiling.
- Calls: q6voice port (msm8916-mainline `wip/msm8916/7.3`, with the Xperia Z2 msm8974 changes), wired to
  sphone the way the Droid 4 is. VoLTE only after PassDroid gate 1 (does BB10's modem have the IMS engine).
- **Done when:** a call works in both directions.

### L7. Camera, sensors, power
- Camera: PassDroid part 13 (CAMSS 8974, IMX135) + libcamera; pick a Leste camera app or port a simple one.
- Sensors (LSM303D, L3GD20, VL6180) for rotation and proximity through MCE.
- Deep sleep: the shared open kernel problem (`parts/13-heat`). Fix it once in the kernel for all three projects.

### L8. Install and upstream
- Installer as Passport Linux v0.3 does it (download on BB10, `install_from_card` on a marked boot).
- Offer `leste-config-passport`, the kernel package and the debos recipe to Maemo Leste. Firmware stays out.

## 6. Rules (from PassDroid AGENTS.md)

1. Never write the eMMC, BB10 boot areas, or modem EFS/NV. Keep the PMIC write gate.
2. Keep every upstream initrd duty.
3. Deadman armed in every boot; battery pull is the hand reset.
4. No firmware, keys, `P`, IMEI, serials or MACs in the repo.
5. Ask the user before any phone step.

## 7. Risks and open questions

| Risk | Why it matters | First check |
|---|---|---|
| Hildon on a 1440×1440 square screen | Could need Hildon code changes, not only config | L3; ask on #maemo-leste |
| X11 + Clutter on Adreno 330 | Upstream needed Mesa fixes for GTK4; GPU hangs were a reset suspect in PassDroid | L2, 30 min run |
| ofono on an adopted Qualcomm modem | Leste's UI is built on ofono; the Passport modem's QMI is on SMD channels | L5; ask Leste about the sdm845 modem work |
| OpenRC shutdown ordering | The hand-off exit must be the last thing, after read-only remount | L1 |
| Silent resets (PMIC `0x88110200`) | Also seen in BB10 alone; not Leste-specific | Keep PassDroid's log streaming |
| No deep sleep | Battery life of a few hours | Shared kernel work |
| Debos recipe and bring-up docs not read | 404s during research | L0 |

## 8. Compared with the other two

| | Debian + Phosh (have) | Maemo Leste | postmarketOS |
|---|---|---|---|
| Base | Debian forky, glibc, systemd | Devuan Trixie, glibc, OpenRC | Alpine, musl, systemd or OpenRC |
| Reuse of upstream boot | Full | Near full (init target, shutdown hook) | Partial (new initramfs hook) |
| UI | Phosh, Wayland, works | Hildon, X11, unproven on a square screen | Phosh/Plasma/Sxmo |
| Telephony | ModemManager | ofono | ModemManager |
| Effort to a desktop | 0 | L0-L3: weeks, most in L3 | P0-P3: weeks |
