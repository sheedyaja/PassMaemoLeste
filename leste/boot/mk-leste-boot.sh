#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Derived from Passport Linux launcher/initrd/mk-initrd.sh and launcher/mk-kit.sh (upstream commit 015cc4b4) and
# PassDroid parts/02-boot-glue/mk-dtb-android.sh, GPL-3.0-or-later (dts parts GPL-2.0).
#
# mk-leste-boot.sh: build the Maemo Leste boot set for the Passport hand-off, on the Mac (in Docker):
#   OUT/zImage      the kernel, taken from the linux-image-7.3-passport .deb
#   OUT/initrd.xz   busybox initrd with leste/initrd/init, the kernel's modules, GPU microcode, regulatory db.
#                   Built like a release kit (PHONE_FW=1): the Broadcom Wi-Fi/BT firmware is NOT in it; on the
#                   phone leste-install.sh puts this phone's own firmware archive (fwcpio, exactly 1 MiB) in front.
#   OUT/leste.dtb   upstream's dts (015cc4b4) + PassDroid's tested dts patches (fused CPU voltages, protected modem
#                   clocks, GPU 578 MHz point) + the boot flag kx.os=leste, with linux,initrd-end set for
#                   "1 MiB firmware archive + this initrd.xz", which is exactly what the phone will load.
#   OUT/SUMS.txt    cksum lines of the three files (the kit check leste-install.sh does)
# Nothing here touches a phone or a card.
#
# Usage: KDEB=/Volumes/leste-build/debs/linux-image-7.3-passport_..._armhf.deb sh mk-leste-boot.sh [OUT]
#   KDEB      the kernel package (mk-deb.sh output)                      default: newest in /Volumes/leste-build/debs
#   BASE      an unpacked earlier Passport initrd holding the armhf bin/busybox, bin/psf-load, lib/console-font.psf
#             and lib/firmware/{qcom/a330_pfp.fw,qcom/a330_pm4.fw,regulatory.db,regulatory.db.p7s}
#                                                                        default: ~/passport-root/m1/kit-initrd
#   UPSTREAM  Passport Linux checkout at 015cc4b4 (read-only)            default: PassDroid's upstream/ clone
#   KSRC      kernel source tree for the SoC dtsi files (read-only)      default: PassDroid's upstream/passport-kernel
#   DTS_PATCHES  folder of dts patches applied in name order             default: PassDroid parts/02-boot-glue/dts-patches
#   BOOTARGS_EXTRA  more boot flags for development boots (e.g. kx.test=1, kx.deadman=600)
#   IMAGE     Docker image with cpp, cpio, xz, depmod, patch             default: passport-kbuild:trixie
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
LESTE=$(cd "$HERE/.." && pwd)
PD=/Users/sheedy/Documents/PassDroid/passport-android
OUT=${1:-/Volumes/leste-build/boot}
KDEB=${KDEB:-$(ls -t /Volumes/leste-build/debs/linux-image-7.3-passport_*_armhf.deb 2>/dev/null | head -1)}
BASE=${BASE:-$HOME/passport-root/m1/kit-initrd}
UPSTREAM=${UPSTREAM:-$PD/upstream/Blackberry-10-Linux-Passport}
KSRC=${KSRC:-$PD/upstream/passport-kernel}
DTS_PATCHES=${DTS_PATCHES:-$PD/parts/02-boot-glue/dts-patches}
IMAGE=${IMAGE:-passport-kbuild:trixie}
EXTRA=${BOOTARGS_EXTRA:-}

[ -f "$KDEB" ] || { echo "mk-leste-boot: no kernel .deb (KDEB)"; exit 1; }
for f in bin/busybox bin/psf-load lib/console-font.psf lib/firmware/qcom/a330_pfp.fw lib/firmware/qcom/a330_pm4.fw \
         lib/firmware/regulatory.db lib/firmware/regulatory.db.p7s; do
  [ -s "$BASE/$f" ] || { echo "mk-leste-boot: $BASE/$f missing"; exit 1; }
done
[ ! -e "$BASE/lib/firmware/brcm" ] || { echo "mk-leste-boot: BASE holds brcm firmware; this build must not ship it"; exit 1; }
for f in "$LESTE/initrd/init" "$UPSTREAM/launcher/initrd/mb-end" "$UPSTREAM/launcher/initrd/install-card" \
         "$UPSTREAM/launcher/dts/mk-dtb.sh" "$UPSTREAM/launcher/loader/qload_layout.h" "$UPSTREAM/launcher/fwcpio/fwcpio.c"; do
  [ -f "$f" ] || { echo "mk-leste-boot: $f missing"; exit 1; }
done
[ -d "$KSRC/arch/arm/boot/dts/qcom" ] || { echo "mk-leste-boot: KSRC $KSRC has no arch/arm/boot/dts/qcom"; exit 1; }
case "$EXTRA" in *'"'*|*'&'*|*'\'*|*/*) echo "mk-leste-boot: BOOTARGS_EXTRA must not hold \" & \\ or /"; exit 1;; esac
case "$EXTRA" in *kx.tzc*|*kx.tzp*|*kx.spin*|*kx.os*) echo "mk-leste-boot: never set kx.tzc, kx.tzp, kx.spin or kx.os here"; exit 1;; esac
# The size of the firmware archive the phone puts in front of the initrd has one source: TOTAL in fwcpio.c.
FW_SIZE=$(sed -n 's/^#define TOTAL \([0-9]*\)L.*/\1/p' "$UPSTREAM/launcher/fwcpio/fwcpio.c")
[ -n "$FW_SIZE" ] || { echo "mk-leste-boot: TOTAL not found in fwcpio.c"; exit 1; }

mkdir -p "$OUT"
# Everything runs in one throwaway container; inputs are mounted read-only, only OUT is writable.
docker run --rm -i \
  -v "$KDEB":/in/kernel.deb:ro -v "$BASE":/in/base:ro -v "$LESTE/initrd":/in/leste-initrd:ro \
  -v "$UPSTREAM/launcher":/in/launcher:ro -v "$KSRC":/in/ksrc:ro -v "$DTS_PATCHES":/in/dts-patches:ro \
  -v "$OUT":/out -e FW_SIZE="$FW_SIZE" -e EXTRA="$EXTRA" "$IMAGE" sh -eu <<'EOF'
W=$(mktemp -d)
# Tools: a plain Debian image gets them from apt; the kernel build image has them except dtc, which is then built
# from the read-only kernel source.
if ! command -v cpio > /dev/null || ! command -v depmod > /dev/null || ! command -v cpp > /dev/null; then
  apt-get -qq update > /dev/null && DEBIAN_FRONTEND=noninteractive apt-get -qq install -y \
    cpp cpio xz-utils kmod patch binutils device-tree-compiler > /dev/null
fi
if command -v dtc > /dev/null; then
  DTC=$(command -v dtc)
else
  make -s -C /in/ksrc O=$W/kb ARCH=arm LLVM=1 passport_defconfig > /dev/null
  make -s -C /in/ksrc O=$W/kb ARCH=arm LLVM=1 scripts_dtc > /dev/null
  DTC=$W/kb/scripts/dtc/dtc
fi

# 1. Kernel package: zImage and the module tree.
mkdir -p $W/deb && cd $W/deb && ar x /in/kernel.deb && tar xf data.tar.* && cd /
REL=$(ls $W/deb/lib/modules)
[ "$(echo "$REL" | wc -l)" = 1 ] || { echo "the .deb must hold exactly one kernel release"; exit 1; }
cp $W/deb/boot/vmlinuz-$REL /out/zImage.new

# 2. initrd (mk-initrd.sh's layout, PHONE_FW=1).
T=$W/initrd
mkdir -p $T/bin $T/sbin $T/usr/bin $T/usr/sbin $T/proc $T/sys $T/dev $T/tmp $T/lib/firmware
install -m 755 /in/base/bin/busybox $T/bin/busybox
install -m 755 /in/base/bin/psf-load $T/bin/psf-load
install -m 644 /in/base/lib/console-font.psf $T/lib/console-font.psf
install -m 755 /in/leste-initrd/init $T/init
install -m 755 /in/launcher/initrd/mb-end $T/sbin/mb-end
install -m 755 /in/launcher/initrd/install-card $T/sbin/install-card
cp -a /in/base/lib/firmware/qcom /in/base/lib/firmware/regulatory.db /in/base/lib/firmware/regulatory.db.p7s $T/lib/firmware/
cp -a $W/deb/lib/modules $T/lib/
depmod -b $T $REL
# Modules the init loads by name must be there (built-in is fine too: modprobe then succeeds with no file).
for m in bb10_spf2 sdhci-msm brcmfmac; do
  grep -q "/$m.ko\|/$(echo $m | tr - _).ko" $T/lib/modules/$REL/modules.dep ||
    grep -q "/$m.ko\|/$(echo $m | tr - _).ko" $T/lib/modules/$REL/modules.builtin ||
    { echo "initrd: module $m is neither a module nor built in"; exit 1; }
done
# The kernel's xz decoder only accepts CRC32 (or no) integrity checks.
(cd $T && find . | sort | cpio -o -H newc -R 0:0 --quiet) | xz -9 --check=crc32 > /out/initrd.xz.new

# 3. dtb: upstream dts + PassDroid's dts patches + kx.os=leste, sized for fw archive + initrd.
mkdir -p $W/up/launcher/loader
cp -R /in/launcher/dts $W/up/launcher/dts
cp /in/launcher/loader/qload_layout.h $W/up/launcher/loader/
for p in /in/dts-patches/*.patch; do
  [ -f "$p" ] || continue
  patch -p1 -s -f -d $W/up < "$p" || { echo "dts patch $(basename $p) does not apply"; exit 1; }
done
! ls $W/up/launcher/dts/*.rej $W/up/launcher/dts/*.orig > /dev/null 2>&1 || { echo "dts patches left .rej/.orig"; exit 1; }
head -c "$FW_SIZE" /dev/zero | cat - /out/initrd.xz.new > $W/initrd-as-loaded
ARGS="kx.os=leste${EXTRA:+ $EXTRA}"
KSRC=/in/ksrc DTC=$DTC BOOTARGS_EXTRA="$ARGS" sh $W/up/launcher/dts/mk-dtb.sh $W/initrd-as-loaded /out/leste.dtb.new
"$DTC" -q -I dtb -O dts /out/leste.dtb.new 2>/dev/null | grep -q 'kx.os=leste' || { echo "dtb lacks kx.os=leste"; exit 1; }

cd /out
for f in zImage initrd.xz leste.dtb; do mv $f.new $f; done
cksum zImage initrd.xz leste.dtb > SUMS.txt
echo "kernel $REL"
echo "initrd.xz $(stat -c %s initrd.xz) bytes (+ $FW_SIZE firmware archive on the phone)"
"$DTC" -q -I dtb -O dts leste.dtb | grep -e 'linux,initrd-end' -e 'bootargs' | sed 's/kx.tz[cp]=[^ "]*/&(placeholder)/g'
rm -rf $W
EOF
echo "mk-leste-boot: wrote $OUT/{zImage,initrd.xz,leste.dtb,SUMS.txt}"
