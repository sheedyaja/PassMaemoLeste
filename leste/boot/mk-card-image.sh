#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Derived from Passport Linux image/mk-sd-root.sh (upstream commit 015cc4b4), GPL-3.0-or-later.
#
# mk-card-image.sh: build a raw microSD image FILE for Maemo Leste on the Passport. It writes only that file;
# putting it on a card is a separate step that needs the user's OK (see README.md, "Writing the card").
#
# Layout (MBR, the same shape as Passport Linux's card, so BB10 mounts partition 1):
#   p1  FAT32, 256 MiB, label LESTE    leste-installed (the stamp leste-go.sh checks), leste-kit/ (the boot kit
#                                       for leste-install.sh on BB10), authorized_keys if given, README.txt
#   p2  ext4, label leste-root          the Leste root from the debos tarball (the initrd mounts it by label)
# p2 is sized to the root plus HEADROOM; it can be grown to the whole card later (resize2fs works online on ext4).
#
# Usage: sh mk-card-image.sh ROOTFS.tar.xz KITDIR OUT.img [AUTHORIZED_KEYS]
#   ROOTFS.tar.xz   debos output (debos/passport.yaml)
#   KITDIR          mk-leste-boot.sh output plus leste-install.sh and leste-go.sh (this script copies those two in)
#   AUTHORIZED_KEYS optional public key file, copied to p1 as authorized_keys (the first-boot service of
#                   leste-config-passport installs it for the user; no private key ever goes on the card)
#   WIFI            optional file with lines SSID=..., PSK=... and optionally COUNTRY=XX (two letters). The image then
#                   brings wlan0 up at boot with ifupdown + wpa_supplicant (root-only file, mode 600), so SSH answers
#                   on the first boot without the on-screen connection manager. Never kept in this repository.
#   OUTMOUNT        Docker volume name to write OUT into instead of OUT's folder (e.g. when the Mac disk is full)
#   HEADROOM_MIB    free space left in the root (default 1024)
#   IMAGE           Docker image with mformat, mcopy, sfdisk, mkfs.ext4, tar, xz (default passport-kit:mtools)
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
[ $# -ge 3 ] || { echo "usage: mk-card-image.sh ROOTFS.tar.xz KITDIR OUT.img [AUTHORIZED_KEYS]" >&2; exit 2; }
TAR=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
KIT=$(cd "$2" && pwd)
OUTDIR=$(cd "$(dirname "$3")" && pwd); OUTNAME=$(basename "$3")
KEYS=${4:-}
IMAGE=${IMAGE:-passport-kit:mtools}
HEADROOM_MIB=${HEADROOM_MIB:-1024}
[ -f "$TAR" ] || { echo "mk-card-image: no $TAR"; exit 1; }
for f in zImage initrd.xz leste.dtb SUMS.txt; do [ -s "$KIT/$f" ] || { echo "mk-card-image: $KIT/$f missing (run mk-leste-boot.sh)"; exit 1; }; done
if [ -n "$KEYS" ]; then
  [ -s "$KEYS" ] || { echo "mk-card-image: $KEYS is empty or missing"; exit 1; }
  grep -q 'PRIVATE KEY' "$KEYS" && { echo "mk-card-image: $KEYS holds a PRIVATE key: refusing"; exit 1; }
  KEYS=$(cd "$(dirname "$KEYS")" && pwd)/$(basename "$KEYS")
fi
WIFI=${WIFI:-}
if [ -n "$WIFI" ]; then
  grep -q '^SSID=.' "$WIFI" && grep -q '^PSK=.' "$WIFI" || { echo "mk-card-image: $WIFI needs SSID= and PSK= lines"; exit 1; }
  WIFI=$(cd "$(dirname "$WIFI")" && pwd)/$(basename "$WIFI")
fi
case "$OUTDIR" in /dev/*) echo "mk-card-image: OUT must be a file, not a device"; exit 1;; esac

docker run --rm -i -v "$TAR":/in/rootfs.tar.xz:ro -v "$KIT":/in/kit:ro -v "$HERE":/in/boot:ro -v "$HERE/../overlay":/in/overlay:ro \
  ${KEYS:+-v "$KEYS":/in/authorized_keys:ro} ${WIFI:+-v "$WIFI":/in/wifi.txt:ro} -v "${OUTMOUNT:-$OUTDIR}":/out \
  -e OUTNAME="$OUTNAME" -e HEADROOM_MIB="$HEADROOM_MIB" "$IMAGE" sh -eu <<'EOF'
# A plain Debian image gets the tools from apt.
if ! command -v mformat > /dev/null || ! command -v sfdisk > /dev/null; then
  apt-get -qq update > /dev/null && DEBIAN_FRONTEND=noninteractive apt-get -qq install -y mtools fdisk e2fsprogs xz-utils python3 > /dev/null 2>&1
fi
MIB=1048576
W=$(mktemp -d)
S=$W/root
mkdir -p $S
# Root: extract as root in the container so owners and modes survive into mkfs.ext4 -d.
tar --numeric-owner --exclude='./dev/*' -xpJf /in/rootfs.tar.xz -C $S
[ -x $S/sbin/init ] || { echo "rootfs has no /sbin/init"; exit 1; }
ls $S/lib/modules/*/modules.dep > /dev/null 2>&1 || ls $S/usr/lib/modules/*/modules.dep > /dev/null 2>&1 ||
  { echo "rootfs has no kernel modules (install linux-image-7.3-passport in the recipe)"; exit 1; }
grep -q 'toor' $S/etc/shadow 2>/dev/null && { echo "rootfs still carries a default root password"; exit 1; }
# fstab: root by label; the FAT partition read-only at /boot-fat (nofail: a boot never stops on it).
mkdir -p $S/boot-fat
printf '%s\n' \
  'LABEL=leste-root / ext4 noatime,errors=remount-ro 0 1' \
  'LABEL=LESTE /boot-fat vfat ro,nofail,umask=022 0 0' \
  'tmpfs /tmp tmpfs defaults 0 0' > $S/etc/fstab

# Passport services from leste/overlay (boot logs on the FAT, Wi-Fi join), copied over the root.
cp -a /in/overlay/. $S/
# Theme from the overlay (marina) needs hildon-theme-marina in the rootfs; else keep the stock alpha theme.
[ -d $S/usr/share/themes/marina ] || ln -sfn /usr/share/themes/alpha $S/usr/share/themes/default
# OpenRC runlevels. Devuan's OpenRC runs sysinit and default but not boot: passport-alive must be in sysinit, or
# the deadman fires 180 s after the hand-off (first Leste boot, 2026-12-15).
rl() { mkdir -p $S/etc/runlevels/$1; ln -sf /etc/init.d/$2 $S/etc/runlevels/$1/$2; }
rm -f $S/etc/runlevels/boot/passport-alive $S/etc/runlevels/boot/passport-gpu-pm
rl sysinit passport-alive
rl sysinit passport-boot-log
rl default passport-gpu-pm
for f in passport-alive passport-boot-log passport-gpu-pm; do [ -x $S/etc/init.d/$f ] || { echo "no /etc/init.d/$f"; exit 1; }; done

# Wi-Fi at boot (optional): passport-wifi runs wpa_supplicant + dhclient on wlan0 (brcmfmac is loaded by the
# initrd). Not ifupdown: Leste's /etc/network/interfaces is a link to its own file with wlan0 left to icd2.
if [ -f /in/wifi.txt ]; then
  SSID=$(sed -n 's/^SSID=//p' /in/wifi.txt | head -1); PSK=$(sed -n 's/^PSK=//p' /in/wifi.txt | head -1)
  CC=$(sed -n 's/^COUNTRY=\([A-Za-z][A-Za-z]\)$/\1/p' /in/wifi.txt | head -1)
  mkdir -p $S/etc/wpa_supplicant
  WC=$S/etc/wpa_supplicant/passport-wlan0.conf
  umask 077
  { echo 'ctrl_interface=DIR=/run/passport-wpa GROUP=netdev'
    [ -n "$CC" ] && echo "country=$CC"
    echo 'network={'
    printf '\tssid="%s"\n' "$SSID"
    if [ ${#PSK} -eq 64 ]; then printf '\tpsk=%s\n' "$PSK"; else printf '\tpsk="%s"\n' "$PSK"; fi
    echo '}'; } > $WC
  umask 022
  chmod 600 $WC
  rl default passport-wifi
  echo "wifi: passport-wifi joins the given network at boot${CC:+ (country $CC)}"
fi
echo "runlevels: sysinit $(ls $S/etc/runlevels/sysinit | grep passport | xargs) / default $(ls $S/etc/runlevels/default | grep passport | xargs)"

USED=$(du -s --apparent-size -B1 $S | cut -f1)
P2=$(( (USED + HEADROOM_MIB * MIB + 64 * MIB - 1) / (64 * MIB) * (64 * MIB) ))
P1=$((256 * MIB))
START=$MIB
mkfs.ext4 -q -L leste-root -b 4096 -d $S $W/p2.ext4 "$((P2 / MIB))M"

# FAT32 partition contents, written with mtools (no mount).
mformat -i $W/p1.fat -C -T $((P1 / 512)) -h 64 -s 32 -F -v LESTE ::
echo "Maemo Leste for the BlackBerry Passport. Partition 2 (leste-root) holds the system." > $W/README.txt
date -u +%Y-%m-%dT%H:%MZ > $W/leste-installed
mcopy -i $W/p1.fat $W/README.txt $W/leste-installed ::
mmd -i $W/p1.fat ::leste-kit
mcopy -i $W/p1.fat /in/kit/zImage /in/kit/initrd.xz /in/kit/leste.dtb /in/kit/SUMS.txt \
      /in/boot/leste-install.sh /in/boot/leste-go.sh ::leste-kit/
[ -f /in/authorized_keys ] && mcopy -i $W/p1.fat /in/authorized_keys ::authorized_keys

# Whole image: 1 MiB gap, p1, p2, MBR.
OUT=/out/$OUTNAME
rm -f $OUT
truncate -s $((START + P1 + P2)) $OUT
printf 'label: dos\nstart=%s, size=%s, type=c\nstart=%s, size=%s, type=83\n' \
  $((START / 512)) $((P1 / 512)) $(((START + P1) / 512)) $((P2 / 512)) | sfdisk -q $OUT
dd if=$W/p1.fat of=$OUT bs=1M seek=$((START / MIB)) conv=notrunc status=none
dd if=$W/p2.ext4 of=$OUT bs=1M seek=$(((START + P1) / MIB)) conv=notrunc status=none
sfdisk -l $OUT | tail -3
echo "$OUTNAME: $(( (START + P1 + P2) / MIB )) MiB (root used $((USED / MIB)) MiB)"
rm -rf $W
EOF
