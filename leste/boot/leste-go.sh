#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Derived from Passport Linux launcher/bb10-scripts/linux-go.sh (upstream commit 015cc4b4) and PassDroid
# parts/08-launcher/android-go.sh, GPL-3.0-or-later.
#
# leste-go.sh (runs ON BB10 as root): start Maemo Leste. The same launch as linux-go.sh (staged-file check, dry
# run, watchdog patch, USB stop, go), on the Leste staged set in /var/rootdata/linux/leste (A below):
#   zImage, initrd.xz (this phone's firmware archive in front), leste.dtb (template with the kx.tzc/kx.tzp
#   placeholders), sums.txt. leste-install.sh writes them.
# The tools and the watchdog value are shared with Debian and stay in /var/rootdata/linux (L below):
#   qload, tzpatch, hcalc, P. They are read from there and never written, except P on a first launch (as upstream).
# For now it is started by hand over ssh (the helper does not know a Leste request yet):
#   /proc/boot/pathtrust !/var/rootdata/linux/leste-go.sh
#   sh /var/rootdata/linux/leste-go.sh [--dry]      (--dry stops after the qload dry run)
#
# Changed from android-go.sh, and why:
#   - Staged set in $L/leste; status texts say Maemo Leste.
#   - The dtb check asks for kx.os=leste (mk-leste-boot.sh sets it), so a Debian or Android dtb is never launched
#     with this initrd, and refuses kx.deadman=0 (the Leste initrd ignores values outside 60..3600 anyway).
#   - The card must carry the stamp leste-installed on its FAT partition (written when the card is made).
#   - As in android-go.sh, the recovery is always armed (QOPTS fixed, holds --fail-reset and --deadman): this
#     phone's power and volume keys are dead.
#
# Host test only: PASSPORT_TEST_ROOT prefixes every absolute path (test-leste-go.sh).
R=${PASSPORT_TEST_ROOT:-}
L=$R/var/rootdata/linux
A=$L/leste
ST=$R/accounts/1000/shared/misc/passport-linux/status
CARD=$R/accounts/1000/removable/sdcard
DRY=$1	# saved before check_staged's set -- reuses $1
QOPTS="--fail-reset --safe-park --deadman --tight-park"	# qload options; see the check below
ARGS="$QOPTS zImage initrd.xz run.dtb"
say() { echo "$(date +%T) $*" >> $ST; echo "leste-go: $*"; }
fail() { say "FAILED: $*"; exit 1; }
# Staged-file check: sums.txt holds the `cksum` lines of the staged files; any change fails the run.
check_staged() {
  [ -f sums.txt ] || fail "staged file changed: sums.txt"
  # Compare fields, not raw lines: cksum right-aligns the sum (leading spaces) and read strips them.
  while read -r sum size name; do
    set -- $(cksum "$name" 2>/dev/null)
    [ "$1 $2" = "$sum $size" ] || fail "staged file changed: $name"
  done < sums.txt
}
# Battery Temperature, digits only, in 0.01 C; empty if the field is absent. Shell builtins only.
temp_units() {
  BM=$(cat $R/pps/system/BattMgr/status 2>/dev/null)
  case "$BM" in *'"Temperature":'*) ;; *) return;; esac
  T=${BM#*'"Temperature":'}
  T=${T%%[!0-9]*}
  echo "$T"
}
# Heat gate: wait while above 40.0 C (4000), up to 30 re-reads a minute apart, then fail.
heat_gate() {
  n=0
  while :; do
    T=$(temp_units); T=${T:-9999}
    [ "$T" -le 4000 ] && return 0
    [ $n -ge 30 ] && fail "too warm"
    whole=$((T / 100)); tenth=$(((T / 10) % 10))
    say "Phone too warm ($whole.$tenth C), waiting"
    sleep 60; n=$((n + 1))
  done
}
# qload's park deadman needs --fail-reset; both must be in the go.
QBAD=
case " $QOPTS " in *" --fail-reset "*) ;; *) QBAD=1;; esac
case " $QOPTS " in *" --deadman "*) ;; *) QBAD=1;; esac
# The staged dtb must be Leste's. The boot arguments are one plain string in the binary dtb; BB10's grep finds
# nothing in a binary file and its python3.2 refuses -c as root, so Python reads a small script from a file.
if [ -n "$R" ]; then PY=python3; else PY="PYTHONHOME=/base/usr python3.2"; fi
dtb_ok() {
  DC=$A/dtb-check.py
  cat > $DC <<'PYEOF' || { echo "cannot write dtb-check.py"; return 1; }
import re, sys
d = open(sys.argv[1], "rb").read()
if b"kx.os=leste" not in d:
    sys.exit(3)
if re.search(b"kx[.]deadman=0*[^0-9]", d):
    sys.exit(4)
sys.stdout.write("dtb-ok")
PYEOF
  $R/proc/boot/pathtrust !$DC > /dev/null 2>&1
  DO=$(eval "$PY" '"$DC" "$1"' 2>/dev/null); DR=$?
  rm -f $DC
  [ $DR -eq 0 ] && [ "$DO" = dtb-ok ] && return 0
  if [ $DR -eq 4 ]; then echo "device tree turns the deadman off (kx.deadman=0)"; else echo "not the Maemo Leste device tree"; fi
  return 1
}
# The status dir is normally made by linux-helper.sh; an ssh run must make it too, because a failed redirect on
# the special builtin ':' exits the whole script.
mkdir -p ${ST%/*} && chmod 777 ${ST%/*}
: > $ST; chmod 666 $ST
[ -z "$QBAD" ] || fail "loader options lack the self-reset"
cd $A || fail "Maemo Leste is not set up: no $A (run leste-install.sh)"
# A restage during a long heat wait cancels this run.
S0=$(cksum < sums.txt 2>/dev/null)
heat_gate
[ "$(cksum < sums.txt 2>/dev/null)" = "$S0" ] || fail "restaged during heat wait"
check_staged
M=$(dtb_ok leste.dtb) || fail "$M"
# The card: without it the initrd can only return to BB10.
[ -d $CARD ] || fail "no memory card"
[ -f $CARD/leste-installed ] || fail "Maemo Leste is not on this card (no leste-installed)"
say "Preparing"
# A path can stay exec-EPERM after an abnormal reset even when trusted; a fresh name runs. Same for tzpatch.
Q=q$(date +%H%M%S); Z=z$(date +%H%M%S)
rm -f q[0-9][0-9][0-9][0-9][0-9][0-9] z[0-9][0-9][0-9][0-9][0-9][0-9]
cp $L/qload $Q && cp $L/tzpatch $Z && chmod 755 $Q $Z || fail "copy loader"
$R/proc/boot/pathtrust !$A/$Q > /dev/null 2>&1; $R/proc/boot/pathtrust !$A/$Z > /dev/null 2>&1
cp leste.dtb run.dtb || fail "copy dtb"
# The read-back verify fails now and then with "content mismatch" and passes on a repeat: 3 tries.
for t in 1 2 3; do
  ./$Q --dry-run $ARGS > dry.txt 2>&1; rc=$?
  grep -q 'content mismatch' dry.txt || break
  sleep 3	# gap before the repeat
done
[ $rc = 0 ] || fail "loader dry run rc=$rc"
say "Loader ready"
[ "$DRY" = --dry ] && { say "FAILED: dry run only, stopped"; exit 0; }
SETTLE=${SETTLE:-0}
[ "$SETTLE" -gt 0 ] && { say "Settling $SETTLE s"; sleep $SETTLE; }
# bide's pid and load address -> the watch address of its counter word: base + 0x18e74 + 0x100
# As functions: BB10's sh misparses a case pattern's ')' inside $( ).
bide_pid() { pidin -P bide-msm8x60 -F "%a" | while read x; do case "$x" in ""|*[!0-9]*) ;; *) echo $x; break;; esac; done; }
bide_base() { pidin -P bide-msm8x60 mem | while read a b rest; do [ "$a" = bide-msm8x60 ] && case "$b" in @*) echo ${b#@}; break;; esac; done; }
PID=$(bide_pid)
BASE=$(bide_base)
[ -n "$PID" ] && [ -n "$BASE" ] || fail "bide not found"
# No P yet: hcalc computes it from bide's live pages (as upstream); it is kept in L, shared with Debian.
if [ ! -s $L/P ]; then
  say "Computing the watchdog key"
  H=h$(date +%H%M%S)
  cp $L/hcalc $H && chmod 755 $H && $R/proc/boot/pathtrust !$A/$H > /dev/null 2>&1
  ./$H $PID $L/P.new > /dev/null && chmod 600 $L/P.new && mv $L/P.new $L/P
  rm -f $H $L/P.new
  [ -s $L/P ] || fail "watchdog key: hcalc failed (run get-p.sh by hand)"
fi
B=$((0x$BASE + 0x18e74 + 0x100))	# decimal; tzpatch reads it with strtoull base 0
# tzpatch.c header: exit 0 ok, 2 kick in flight and 3 counter moved (retry after 3 s, 5 tries); any other code fails now.
rc=1
for t in 1 2 3 4 5; do
  ./$Z $PID $B $L/P leste.dtb run.dtb > /dev/null; rc=$?
  [ $rc = 0 ] && break
  case $rc in 2|3) sleep 3;; *) fail "watchdog patch rc=$rc";; esac
done
[ $rc = 0 ] || fail "watchdog patch rc=$rc"
say "Watchdog handover ready"
# BB10's USB device controller keeps DMA-ing into its old buffers after the hand-off, over the kernel: stop it.
slay -f usbmgr > /dev/null 2>&1; slay -f io-usb-dcd > /dev/null 2>&1
sleep 1
n=$(pidin | grep -c -e '[u]sbmgr' -e '[i]o-usb-dcd')
say "usb-left: ${n:-0}"
[ "${n:-0}" -gt 0 ] && { slay -f usbmgr > /dev/null 2>&1; slay -f io-usb-dcd > /dev/null 2>&1; sleep 1; }
say "Starting Maemo Leste (about 1 minute)"
# Three busy loops keep CPUs 1-3 online for the park; wake the screen if BB10 blanked it.
for c in 1 2 3; do ( i=0; while [ $i -lt 1000000 ]; do i=$((i+1)); done ) & done
sleep 2
# The wake is a software event written to BB10's button service (PPS), not a key the user presses.
case "$(cat $R/pps/services/backlight/display0/state)" in *CurrentBrightness:n:0.000*)
  echo bid_power::b_down >> $R/pps/system/buttons/status; sleep 1; echo bid_power::b_up >> $R/pps/system/buttons/status; sleep 2;; esac
# The go re-verifies the blobs uncached and stops BEFORE the hand-off on a mismatch, so a retry is safe.
for t in 1 2 3; do
  ./$Q --go $ARGS > go.txt 2>&1
  grep -q 'content mismatch' go.txt || break
  say "verify mismatch, retry $t"; sleep 3
done
# BB10 has no head: read takes the first matching line.
fail "loader returned: $(grep -e FAIL -e rc go.txt | { IFS= read -r l; echo "$l"; })"
