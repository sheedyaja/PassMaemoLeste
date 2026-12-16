# Maemo Leste Recipe & Packaging Notes (L0 Step 2)

Summary of how `debos-leste`, `leste-config`, `hildon-meta-core`, and `qcom-openrc-init` structure armhf (`droid4`, `n900`) and Qualcomm (`pixel3a` / `sdm670`, `oneplus6` / `sdm845`) device targets in Maemo Leste Excalibur (Devuan Excalibur / Debian Trixie base).

---

## 1. `debos-leste` Recipe Architecture

`debos-leste` builds images in **two stages** (driven by `build.sh` locally or `.forgejo/workflows/build.yml` in CI):

1. **Generic rootfs tarball (`rootfs-maemo-leste.yaml`)**:
   - Runs `debootstrap` (`variant: minbase`, `suite: excalibur`, `mirror: https://pkgmaster.devuan.org/merged`) with the vendored Devuan keyring (`/recipes/keyrings/devuan-keyring/keyrings/devuan-archive-keyring.gpg`).
   - Diverts `/usr/sbin/invoke-rc.d` and installs `/usr/sbin/policy-rc.d` (`exit 101`) so services do not start in chroot.
   - Downloads and installs `maemo-keyring` (`maemo-keyring_2026.0+4m7_all.deb`) from `https://maedevu.maemo.org/leste/pool/main/m/maemo-keyring/`.
   - Adds Devuan `excalibur-updates`, `excalibur-security`, and Maemo Leste repo (`deb https://maedevu.maemo.org/leste excalibur main contrib non-free`).
   - Includes `include/packages-base.yaml` (core OS: `openrc`, `leste-config-common`, `hildon-meta-core`, `wpasupplicant`, `ifupdown`, `isc-dhcp-client`, `alsa-utils`, `rsyslog`, `fake-hwclock`, `ntpsec-ntpdate`, `busybox-static`, `sudo`, etc.) and `include/packages-hildon.yaml` (`hildon-meta`, `hildon-application-manager`, `hildon-meta-core`).
   - Creates default user `user:user` (`scripts/setup-user.sh`, groups `sudo`, `bluetooth`, `plugdev`, `feedbackd`), configures hostname, locales (`en_US.utf-8`), fake-hwclock, and adjusts OpenRC runlevels (`rc-update del` from `sysinit`, `rc-update add` to `default` for `alsa-utils`, `x11-common`, `networking`, `zzzremove-first-boot-flag`).
   - Undiverts `invoke-rc.d` / removes `policy-rc.d`, then runs `action: pack` to emit a `.tar.xz` rootfs tarball.

2. **Device image (`image.yaml`)**:
   - Unpacks the generic rootfs tarball (`action: unpack`).
   - Appends device-specific APT component(s) to the `maedevu.maemo.org` line in `/etc/apt/sources.list` (if `apt_component` is set), sets root password (`root:toor`).
   - Partitions and formats a disk image (`include/partition-mbr.yaml` or `include/partition-gpt.yaml`) and deploys the filesystem (`action: filesystem-deploy`).
   - Includes three device-family recipes under `devices/<family>/`:
     - `packages-base.yaml` — device packages, `leste-config-<device>`, kernel package (or via meta package).
     - `packages-hildon.yaml` — X.org input driver + `hildon-meta`.
     - `bootloader.yaml` — bootloader / Android boot.img packaging (a NOP `echo 1` on `mapphone` and `n900`).
   - Runs `scripts/rootfs-cleanup.sh` (autoremove, `apt-get clean`, clears `/etc/machine-id`), optionally installs `openssh-server` and disables auto screen lock.

**Passport takeaway:** Because BB10's `qload` loads the kernel/initrd/dtb directly from BB10 storage and the microSD root is a standalone ext4 partition (`leste-root`), the Passport recipe does **not** need `partition-*.yaml`, `filesystem-deploy`, `u-boot`, or `mkbootimg`. It can run as a single-stage or two-stage debos recipe ending in `action: pack` to output a complete **rootfs tarball**.

---

## 2. Existing Device Comparison

| Aspect | Droid 4 (`mapphone`) | Nokia N900 (`n900`) | Pixel 3a (`sdm670`) | OnePlus 6/6T (`sdm845`) |
|---|---|---|---|---|
| **Architecture** | `armhf` | `armhf` | `arm64` | `arm64` |
| **Family dir** | `devices/mapphone/` | `devices/n900/` | `devices/qcom/` | `devices/qcom/` |
| **APT component** | `droid4` | `n900` | *(none; main)* | *(none; main)* |
| **Device metapackage** | `hildon-meta-droid4` | `hildon-meta-n900` | *(none; packages listed directly in `devices/qcom/packages-base.yaml`)* | *(same)* |
| **Kernel package** | `linux-image-omap` (pulled by `hildon-meta-droid4`) | `linux-image-omap` (pulled by `hildon-meta-n900`) | `linux-image-6.12-sdm670` (+ headers) | `linux-image-6.12-sdm845` (+ headers) |
| **Config package(s)** | `leste-config-mapphone` + `leste-config-droid4` | `leste-config-n900` | `leste-config-pixel3a` | `leste-config-oneplus6` |
| **X.org input** | `xserver-xorg-input-libinput` (meta) + `evdev` (`packages-hildon.yaml`) | `xserver-xorg-input-evdev` (meta) | `xserver-xorg-input-evdev` | `xserver-xorg-input-evdev` |
| **GPU stack** | OMAP SGX (`sgx-ddk-um-ti443x`, `xserver-xorg-video-omap`, `libegl-mesa0`) | OMAP SGX (`sgx-ddk-um-ti343x`, `xserver-xorg-video-omap`, `libegl-mesa0`) | Freedreno (`libdrm-freedreno1`, Mesa) | Freedreno (`libdrm-freedreno1`, Mesa) |
| **Bootloader recipe** | NOP (`echo 1`); uses `droid4-kexecboot-config` | NOP (`echo 1`) | `mkbootimg` (`devices/qcom/bootloader.sh`) + `extract-parts.sh` | `mkbootimg` + `extract-parts.sh` |
| **Init / services** | OpenRC | OpenRC | OpenRC + `qcom-openrc-init` | OpenRC + `qcom-openrc-init` |
| **HiDPI scaling** | Native | Native | `Xsession.d/90-dpi` (`Xft.dpi: 96`) + `90-scale-dsi` (`xrandr --output DSI-1 --scale 0.6x0.6`) | Same as Pixel 3a |

### Important Qualcomm note for Passport
`devices/qcom/packages-base.yaml` installs `rmtfs`, `tqftpserv`, `protection-domain-mapper`, `hexagonrpcd`, `droid-juicer`, and `qcom-openrc-init`. **None of those should be installed on the Passport in L0/L1**: the Passport adopts BB10's already-running modem and must never run `rmtfs` or touch modem EFS/NV (PassDroid AGENTS.md rule 2). Only free/generic pieces like `libdrm-freedreno1`, `wireless-regdb`, `iw`, `e2fsprogs` apply to the Passport.

---

## 3. Network Stack in Maemo Leste

Maemo Leste does **not** install NetworkManager by default:
- `include/packages-base.yaml` installs `ifupdown`, `isc-dhcp-client`, `wpasupplicant`, `wireless-tools`, `net-tools`.
- `hildon-meta-core` installs `hildon-connectivity-base`, `hildon-connectivity-wlan`, `hildon-connectivity-mobile` (Maemo's `icd2` + `connui` stack).
- `leste-config-common` displaces `/etc/network/interfaces` (`auto lo`, `allow-hotplug eth0` DHCP, `allow-hotplug wlan0` manual) and `/etc/wpa_supplicant/wpa_supplicant.conf`.
- `leste-config-common` pins `Maemo Leste` Excalibur packages at priority 1001 (`/etc/apt/preferences.d/pin-leste`).

For L0/L1, keeping Leste's native network stack (`ifupdown` + `wpasupplicant` + `isc-dhcp-client` + `iw` + `hildon-connectivity-*`) avoids fighting `icd2` and works cleanly with OpenRC's `networking` service.

---

## 4. `leste-config-<device>` Packaging Convention

From `leste-config/README.md`, `debian/rules`, `debian/control`, and `debian/gen_displace`:
- Uses **`config-package-dev`** (`dh $@ --with=config-package`, `Build-Depends: debhelper (>= 10), config-package-dev (>= 5.0)`).
- Package control stanza includes `Architecture: all`, `Depends: ${misc:Depends}, leste-config-common`, `Provides: ${diverted-files}`, `Conflicts: ${diverted-files}`.
- Files placed under `leste-config-<device>/<target-path>` with a **`.leste` suffix** are automatically diverted/displaced over any existing package file at `<target-path>` via `dpkg-divert` when listed in `debian/leste-config-<device>.displace`.
- Files *without* a `.leste` suffix (such as brand-new files not owned by another package, e.g., `/etc/init.d/passport-alive` or `hwdb.d/*.hwdb` as in `leste-config-mapphone`) are installed directly via `debian/leste-config-<device>.install` (`leste-config-<device>/* /`) without needing diversion. Note: `leste-config` README recommends `.leste` suffix for config files added to the system; `gen_displace` scans `find . -type f -name "*.leste" | sort | cut -c2-` and writes both `<pkg>.install` and `<pkg>.displace`.
- Note on `config-package-dev` and executable scripts/OpenRC services: `dh_configpackage` creates symlinks `<target> -> <target>.leste` for every displaced file. That works for plain config files, udev rules, profile.d snippets, and `/etc/init.d/` scripts (if executable bit is set), OR non-displaced new files can omit `.leste` if a tool (like `run-parts` or `udev` or OpenRC) rejects symlinks or requires specific filenames. Specifically:
  - `leste-config-common/etc/init.d/gpsd.leste` uses `.leste` (displacing Debian's `/etc/init.d/gpsd`).
  - `leste-config-common/etc/profile.d/gtk-maemo.sh.leste` uses `.leste`.
  - `leste-config-droid4/lib/udev/rules.d/85-input-devices.rules.leste` and `leste-config-pixel3a/usr/lib/udev/rules.d/*.rules.leste` use `.leste`.
  - `leste-config-pinephone/etc/hildon-desktop.env.leste` uses `.leste` to export graphics environment variables for `hildon-desktop`.
  - `postinst` (see `qcom-openrc-init.postinst` and `leste-config-n900.postinst`) enables OpenRC services (via `rc-update add` or symlinks in `/etc/runlevels/<runlevel>/`) and updates udev if needed.

---

## 5. OpenRC Service & Shutdown Notes (Verified from Devuan Excalibur armhf + Maemo Leste Sources)

- OpenRC init scripts use `#!/sbin/openrc-run` (see `qcom-openrc-init/etc/init.d/*`).
- Inspected actual Devuan Excalibur `armhf` packages (`openrc_0.56-1_armhf.deb`, `sysvinit-core_3.14-4devuan1_armhf.deb`, `initscripts_3.14-4devuan1_all.deb`, `elogind_255.17-2_armhf.deb`) plus Maemo Leste `osso-systemui-powerkeymenu`, `mce`, and `dsme`:
  - **Hildon UI / MCE / DSME / elogind entry:**
    1. `osso-systemui-powerkeymenu` (`systemui.xml:38-41`, `osso-systemui-powerkeymenu.c:354-385`) returns `5` (poweroff) / `6` (reboot) to MCE.
    2. `mce` (`src/modules/power-dsme.c:302-311,428-437`) sends `DSM_MSGTYPE_SHUTDOWN_REQ` / `DSM_MSGTYPE_REBOOT_REQ` to `dsme` (or `src/modules/power-generic.c:37,42` runs `system("poweroff")` / `system("reboot")`).
    3. `dsme` (`modules/runlevel.c:87-132`) checks `access("/bin/loginctl", X_OK) == 0` and runs `/bin/loginctl poweroff` or `/bin/loginctl reboot` (falling back to `telinit -t 0 0|6` and then `/sbin/poweroff` / `/sbin/reboot`).
    4. `elogind` (`elogind_255.17-2_armhf.deb`, `/usr/libexec/elogind`) invokes `/sbin/poweroff` or `/sbin/reboot` (`sysvinit-core`), signalling PID 1 (`/sbin/init`) to enter runlevel `0` or `6`.
  - **PID 1 -> OpenRC shutdown sequence:**
    1. `sysvinit-core` `/usr/share/sysvinit/inittab` lines `22` & `28`: `l0:0:wait:/etc/init.d/rc 0`, `l6:6:wait:/etc/init.d/rc 6`.
    2. `openrc` `/etc/init.d/rc` lines `7-18`:
       - Runlevel `0`: `/usr/sbin/openrc off && /usr/sbin/openrc shutdown && /etc/init.d/halt stop`
       - Runlevel `6`: `/usr/sbin/openrc off && /usr/sbin/openrc reboot && /etc/init.d/reboot stop`
    3. `openrc` `DEBIAN/postinst` lines `46-64` populates `/etc/runlevels/off` from `initscripts` `rc6.d/K*` plus `savecache`: during `openrc off`, OpenRC stops normal services (stopping `passport-alive` so alive pings cease), then runs `sendsigs` -> `umountnfs.sh` -> `umountfs` -> `umountroot` (remounts `/` read-only) and `savecache`.
    4. Next, `openrc shutdown` (runlevel 0) or `openrc reboot` (runlevel 6) runs `passport-mb-end` (`sync`, SysRq `u`, `sleep 3`, `sync`, `deadman=1`, unbind `passport-handoff`, `sleep 120`), holding init until the PMIC watchdog resets the phone back into BB10.
    5. Displacing `/etc/init.d/halt` and `/etc/init.d/reboot` with `passport-mb-end` guarantees that even if `/etc/init.d/halt stop` or `/etc/init.d/reboot stop` is invoked directly, raw `halt -p`/`reboot` syscalls are never reached.

---

## 6. Known Host Build Caveat (`arm64` host -> `armhf` target)

`debos-leste/README.md` (lines 151–160) explicitly documents an issue on Apple Silicon / `arm64` Linux hosts when building `armhf`:
- `debos` inside `fakemachine` can fail during `Debootstrap (stage 2)` with `chroot: failed to run command '/debootstrap/debootstrap': Exec format error` (exit status 126), because Apple Silicon CPUs lack hardware AArch32/EL0 execution and `fakemachine` needs `qemu-arm-static` binfmt_misc support inside the VM/container.
- Furthermore, Colima on macOS runs an `aarch64` Linux VM without nested `/dev/kvm`, so `debos` must either use `--disable-fakemachine` (native container execution with `qemu-user-static` registered in Colima's kernel binfmt_misc) or `--fakemachine-backend=uml` / `qemu` (TCG). We will test this directly in Step 6 and document exact behavior.
