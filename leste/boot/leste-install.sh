#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Derived from PassDroid parts/08-launcher/android-install.sh and Passport Linux launcher/bb10-scripts/install.sh
# (upstream commit 015cc4b4), GPL-3.0-or-later.
#
# leste-install.sh (runs ON BB10 as root, once per Leste boot kit): add the Maemo Leste staged set beside Debian's
# and Android's. Run it from the unpacked kit folder (the files mk-leste-boot.sh writes, plus this script and
# leste-go.sh), e.g. copied to the card:
#   u_root
#   /proc/boot/pathtrust !/accounts/1000/removable/sdcard/leste-kit/leste-install.sh
#   sh /accounts/1000/removable/sdcard/leste-kit/leste-install.sh
# It needs Passport Linux's launcher installed first (qload, tzpatch, hcalc, fwcpio, get-firmware.sh in
# /var/rootdata/linux): those are shared and only read.
#
# What it does, in order (it stops at the first step that fails, and says which):
#   1. checks the kit's files against SUMS.txt, and that Passport Linux's launcher is installed
#   2. stages Leste in /var/rootdata/linux/leste: zImage, leste.dtb, and initrd.xz with this phone's Wi-Fi and
#      Bluetooth firmware archive in front (get-firmware.sh + fwcpio, exactly as Debian's install does)
#   3. writes leste/sums.txt, the list leste-go.sh checks before every launch
#   4. installs leste-go.sh as /var/rootdata/linux/leste-go.sh
# Nothing of Debian's or Android's staged sets, no shared tool, no helper and no app is written. Running it again
# is safe: it replaces the same files. To remove: rm -r /var/rootdata/linux/leste /var/rootdata/linux/leste-go.sh
#
# Host test only: PASSPORT_TEST_ROOT prefixes every absolute path.
R=${PASSPORT_TEST_ROOT:-}
K=$(cd "$(dirname "$0")" && pwd)	# this script's folder: the kit
L=$R/var/rootdata/linux
LD=$L/leste
KIT_FILES="zImage initrd.xz leste.dtb leste-go.sh"
SHARED="qload tzpatch hcalc fwcpio get-firmware.sh"	# from Passport Linux's install, read only
N=4

say()  { echo "leste-install: $*"; }
fail() { echo "leste-install: FAILED: $*"; exit 1; }
trust() { $R/proc/boot/pathtrust !$1 > /dev/null 2>&1; }

for f in get-firmware.sh fwcpio; do [ -f $L/$f ] && trust $L/$f; done
mkdir -p $L 2>/dev/null && [ -w $L ] || fail "cannot write $L: run this as root"
cd "$K" || fail "kit folder $K"

say "1/$N checking the kit"
[ -f SUMS.txt ] || fail "SUMS.txt is missing from $K"
while read -r sum size name; do
  set -- $(cksum "$name" 2>/dev/null)
  [ "$1 $2" = "$sum $size" ] || fail "$name is missing or damaged: copy the kit again"
done < SUMS.txt
for f in $KIT_FILES; do [ -s "$f" ] || fail "$f is missing from the kit"; done
for f in $SHARED; do
  [ -s $L/$f ] || fail "Passport Linux is not installed ($L/$f missing): set it up first"
done
pidin -F "%A" 2>/dev/null | grep -q -e '[l]inux-go.sh' -e '[a]ndroid-go.sh' -e '[l]este-go.sh' &&
  fail "a launch is running: try again later"

say "2/$N staging Maemo Leste in $LD (with this phone's Wi-Fi and Bluetooth firmware)"
mkdir -p $LD && chmod 700 $LD || fail "create $LD"
rm -rf $LD/fw $LD/fw.cpio
sh $L/get-firmware.sh $LD/fw > /dev/null || fail "get-firmware.sh (firmware files not found under /base/lib/firmware)"
$L/fwcpio $LD/fw $LD/fw.cpio || fail "fwcpio"
cat $LD/fw.cpio "$K/initrd.xz" > $LD/initrd.new && mv $LD/initrd.new $LD/initrd.xz || fail "write initrd"
rm -rf $LD/fw $LD/fw.cpio
for f in zImage leste.dtb; do cp "$f" $LD/$f.new && mv $LD/$f.new $LD/$f || fail "copy $f"; done

say "3/$N writing the launch check list"
(cd $LD && cksum zImage initrd.xz leste.dtb > sums.txt) || fail "sums.txt"

say "4/$N installing the launch script"
cp leste-go.sh $L/leste-go.sh.new && mv $L/leste-go.sh.new $L/leste-go.sh || fail "copy leste-go.sh"
trust $L/leste-go.sh
say "done. Launch with: sh $L/leste-go.sh --dry   (then without --dry)"
