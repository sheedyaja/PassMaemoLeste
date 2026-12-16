# Maemo Leste L0 Upstream Sources

Recorded on 2026-12-15. All shallow clones live on the external case-sensitive APFS volume at `/Volumes/leste-build/upstream/` and are symlinked read-only from `leste/upstream/`.

Maemo Leste migrated its primary git hosting from GitHub (`github.com/maemo-leste`) to a self-hosted Forgejo instance at `https://git.maemo.org/`. `debos-leste` lives under the `leste-cicd` organization there (the old GitHub URL returns 404).

## Cloned repositories (shallow, `--depth 1`)

| Name | Local path | Remote URL | Branch | Commit | Commit date | Notes |
|---|---|---|---|---|---|---|
| `debos-leste` | `leste/upstream/debos-leste` | `https://git.maemo.org/leste-cicd/debos-leste.git` | `master` | `51514ef58d5af7f1dc5c62ba38f4298fb8b13a19` | `2026-11-06 18:29:02 +0200` | Declarative debos YAML recipes for Maemo Leste Excalibur (Devuan Excalibur / Debian Trixie). Includes `README.md` and `build_kernel.md`. |
| `leste-config` | `leste/upstream/leste-config` | `https://git.maemo.org/leste/leste-config.git` | `master` (same commit as `maemo/excalibur-devel`; GitHub mirror `github.com/maemo-leste/leste-config` also at this commit) | `2f37d409da6a53d3a43ff444977b0b06a869a749` | `2026-11-05 20:49:55 +0200` | Device config packages (`leste-config-common`, `-droid4`, `-n900`, `-pixel3a`, `-oneplus6`, etc.) and `debian/gen_displace`. |
| `qcom-openrc-init` | `leste/upstream/qcom-openrc-init` | `https://git.maemo.org/leste/qcom-openrc-init.git` | `master` | `2a954cb1264c0e3baaa494ef75de283f9b5265d7` | `2026-12-08 00:04:54 +0200` | Reference OpenRC init scripts for Qualcomm devices in Maemo Leste (`rmtfs`, `pd-mapper`, `tqftpserv`, `qrtr-ns`, etc.). |
| `hildon-meta-core` | `leste/upstream/hildon-meta-core` | `https://git.maemo.org/leste/hildon-meta-core.git` | `master` | `04d06fec65198b00f56523a3e854e464cffb37ac` | `2025-11-10 01:46:21 +0100` | Reference Hildon core metapackage (`debian/control`). |
| `dsme` | `leste/upstream/dsme` | `https://git.maemo.org/leste/dsme.git` | `master` | `de4350a37a77fd24bd601b2f480d45ec3076ed36` | `2025-11-24 15:09:41 +0100` | DSME runlevel/shutdown handling (`modules/runlevel.c`). |
| `mce` | `leste/upstream/mce` | `https://git.maemo.org/leste/mce.git` | `master` | `d3260521eaf15f95b184894315cb523963be7276` | `2026-09-12 12:17:09 +0300` | Mode Control Entity power-off/reboot forwarding to DSME (`src/modules/power-dsme.c`, `power-generic.c`). |
| `osso-af-startup` | `leste/upstream/osso-af-startup` | `https://git.maemo.org/leste/osso-af-startup.git` | `master` | `d5de8463fddfa2fc07366bbce8e63f1be4a3f487` | `2026-01-23 22:47:53 +0100` | Hildon user session startup (`debian/dbus-user.init`, `top-scripts/af-services`). |
| `osso-systemui-powerkeymenu` | `leste/upstream/osso-systemui-powerkeymenu` | `https://git.maemo.org/leste/osso-systemui-powerkeymenu.git` | `master` | `89f8583f7aef293f0f34051321bb0d4bd4df0dcf` | `2025-11-14 15:40:37 +0100` | Hildon power menu UI (`systemui.xml`, `osso-systemui-powerkeymenu.c`). |

## Documentation checked

| Resource | URL | Status | Notes |
|---|---|---|---|
| Wiki: Development | `https://leste.maemo.org/Development` | 200 OK | Links to `Development/Device Bringup`, `Development/Porting Packages`, `Development/Building Packages`, `Development/Daemons`. |
| Wiki: Device Bringup | `https://leste.maemo.org/Development/Device_Bringup` | **404 Not Found** | Red link on `Development`; confirmed absent via MediaWiki API `list=allpages&apprefix=Development`. |
| Wiki: Google Pixel 3a | `https://leste.maemo.org/Google_Pixel_3a` | 200 OK | Qualcomm Excalibur device page (kernel 6.18, calls/SMS/data via ModemManager noted). |
| `debos-leste` docs | `leste/upstream/debos-leste/README.md`, `build_kernel.md` | Cloned | Current build and kernel packaging reference. |

## Local read-only references (PassDroid)

- `/Users/sheedy/Documents/PassDroid/passport-android/upstream/Blackberry-10-Linux-Passport/` (read-only; Passport Linux `image/files`, `launcher/initrd`, `launcher/modules`, `launcher/dts`).
- `/Users/sheedy/Documents/PassDroid/passport-android/parts/01-kernel-config/` and `parts/02-boot-glue/` (read-only).
