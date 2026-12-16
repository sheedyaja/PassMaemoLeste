# leste-config-passport

Maemo Leste device configuration package for the BlackBerry Passport (MSM8974 Pro, Adreno 330).

Follows the `leste-config` `config-package-dev` convention (`.leste` suffix files and `debian/gen_displace`).

## Contents (L0)

- **Watchdog keep-alive (`passport-alive`)**: OpenRC service in `boot` runlevel running `/usr/sbin/passport-alive`, which writes `1` to `/sys/module/passport_handoff/parameters/alive` every 15 s and exits cleanly on `SIGTERM`/`SIGINT` when shutdown begins.
- **Shutdown hand-off exit (`passport-mb-end`, `halt`, `reboot`)**: Port of upstream Passport Linux `50-passport-mb-end` and PassDroid `mb-end-android`. Syncs, triggers emergency read-only remount (`/proc/sysrq-trigger` `u`), sets `deadman=1`, unbinds `passport-handoff`, and holds init (`sleep 120`) so the PMIC watchdog cleanly returns the phone to BB10. Hooked into OpenRC's `shutdown` and `reboot` runlevels (which Devuan Excalibur `/etc/init.d/rc` runs after `openrc off` / `umountroot`) and also displaces `/etc/init.d/halt` and `/etc/init.d/reboot`.
- **Key-only SSH & first-boot key import (`10-passport.conf`, `10-passport`, `passport-import-ssh-key`)**:
  - Ships `/etc/ssh/sshd_config.d/10-passport.conf` with `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, and `PermitRootLogin no`.
  - Ships `/etc/sudoers.d/10-passport` (`user ALL=(ALL) NOPASSWD: ALL`, mode `0440`) because both `root` and `user` passwords are locked in the rootfs build (Hildon auto-starts as `user` via `osso-af-startup`'s `runuser`/`su` from root without a password).
  - **No `authorized_keys` file or SSH host keys are included in the package or rootfs image.** To enable SSH login, place your SSH public key file named `authorized_keys` at the root of the microSD card's FAT32 partition 1 (`p1`, readable from BB10). On boot (before `ssh` starts), the `passport-import-ssh-key` OpenRC service generates missing SSH host keys (`ssh-keygen -A`), mounts the SD card's `p1` read-only at `/boot-fat` (strictly checking `device/type == SD`, never internal eMMC; or uses `/boot-fat/authorized_keys` if already mounted), copies `authorized_keys` into `/home/user/.ssh/authorized_keys` with ownership `user:user` and modes `0700`/`0600`, and unmounts `/boot-fat`.
- **Freedreno environment (`FD_MESA_DEBUG=inorder`)**: Set in `/etc/profile.d/passport-mesa.sh`, `/etc/hildon-desktop.env`, and `/etc/X11/Xsession.d/85-passport-mesa`.
- **GPU power management (`passport-gpu-pm` + udev rule)**: Keeps Adreno 330 (`fdb00000.gpu`) powered (`power/control=on`) with `power/autosuspend_delay_ms=3000` (port of upstream `passport-gpu-on.conf` and `passport-gpu-autosuspend.conf` without `systemd-tmpfiles`).

## Updating displace/install lists

```sh
cd debian && ./gen_displace
```

## Building the `.deb`

Inside a Debian Trixie / Devuan Excalibur container with `debhelper` and `config-package-dev`:

```sh
dpkg-buildpackage -us -uc -b
```
