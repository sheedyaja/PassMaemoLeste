#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# mk-deb.sh: Build and package the BlackBerry Passport 7.3.8 kernel, in-tree
# modules, out-of-tree Passport modules (bb10_spf2, kpwr-poll, passport-usbin),
# and Passport DTB into an armhf Debian package:
#   linux-image-7.3-passport_<version>_armhf.deb
#
# Runs inside the passport-kbuild:trixie Docker image on Colima default, keeping
# PassDroid's upstream/ repos and passport-kbuild volume strictly read-only and
# streaming the finished .deb directly into OUT_DIR (default /Volumes/leste-build/debs).
#
# Usage:
#   ./mk-deb.sh [--out DIR] [--jobs N] [--pkg-rev REV] [--localversion STR]
#   ./mk-deb.sh --existing-build NAME [--out DIR]   # package existing /work/build-NAME without rebuilding
#
# Environment overrides:
#   PASSDROID_DIR  default /Users/sheedy/Documents/PassDroid/passport-android (read-only)
#   DOCKER_IMAGE   default passport-kbuild:trixie
#   OUT_DIR        default /Volumes/leste-build/debs

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
PASSDROID_DIR=${PASSDROID_DIR:-/Users/sheedy/Documents/PassDroid/passport-android}
DOCKER_IMAGE=${DOCKER_IMAGE:-passport-kbuild:trixie}
OUT_DIR=${OUT_DIR:-/Volumes/leste-build/debs}
JOBS=${JOBS:-8}
PKG_REV=${PKG_REV:-2}
LOCALVERSION=${LOCALVERSION:--leste}
EXISTING_BUILD=""
IN_CONTAINER=0

while [ $# -gt 0 ]; do
	case "$1" in
		--out) OUT_DIR=$2; shift 2 ;;
		--jobs) JOBS=$2; shift 2 ;;
		--pkg-rev) PKG_REV=$2; shift 2 ;;
		--localversion) LOCALVERSION=$2; shift 2 ;;
		--existing-build) EXISTING_BUILD=$2; shift 2 ;;
		--in-container) IN_CONTAINER=1; shift ;;
		-h|--help)
			sed -n '2,22p' "$0"
			exit 0
			;;
		*)
			echo "Unknown argument: $1" >&2
			exit 2
			;;
	esac
done

if [ "$IN_CONTAINER" -eq 0 ]; then
	KSRC_HOST="$PASSDROID_DIR/upstream/passport-kernel"
	UPSTREAM_PL_HOST="$PASSDROID_DIR/upstream/Blackberry-10-Linux-Passport"
	[ -d "$KSRC_HOST" ] || { echo "Missing kernel source: $KSRC_HOST" >&2; exit 1; }
	[ -d "$UPSTREAM_PL_HOST/launcher/modules" ] || { echo "Missing OOT modules: $UPSTREAM_PL_HOST/launcher/modules" >&2; exit 1; }
	[ -d "$UPSTREAM_PL_HOST/launcher/dts" ] || { echo "Missing DTS dir: $UPSTREAM_PL_HOST/launcher/dts" >&2; exit 1; }

	mkdir -p "$OUT_DIR"

	DOCKER_VOLS=(
		-v "$SCRIPT_DIR":/script:ro
		-v "$KSRC_HOST":/ksrc:ro
		-v "$UPSTREAM_PL_HOST/launcher":/launcher:ro
	)
	if [ -n "$EXISTING_BUILD" ]; then
		DOCKER_VOLS+=(-v passport-kbuild:/kbuild-ro:ro)
	fi

	# Container writes logs to stderr and emits a tar archive of finished artifacts to stdout.
	docker run --rm "${DOCKER_VOLS[@]}" "$DOCKER_IMAGE" \
		bash /script/mk-deb.sh --in-container \
			--jobs "$JOBS" \
			--pkg-rev "$PKG_REV" \
			--localversion "$LOCALVERSION" \
			${EXISTING_BUILD:+--existing-build "$EXISTING_BUILD"} \
		| tar -C "$OUT_DIR" -xvf - >&2

	ls -lh "$OUT_DIR"/linux-image-7.3-passport_*_armhf.deb >&2
	exit 0
fi

# === Inside container (all progress logs MUST go to stderr; stdout is the output tar) ===
log() { echo "[mk-deb] $*" >&2; }

WORK=/tmp/leste-kpkg
rm -rf "$WORK"
mkdir -p "$WORK/out"
APPLIED_PATCHES=""
BASE_GIT_SHORT=""

if [ -n "$EXISTING_BUILD" ]; then
	log "Packaging existing build '$EXISTING_BUILD' from passport-kbuild volume (read-only)"
	KSRC=/kbuild-ro/linux
	KOUT="/kbuild-ro/build-${EXISTING_BUILD}"
	MODROOT="/kbuild-ro/modroot-${EXISTING_BUILD}"
	OOT_DIR="/kbuild-ro/oot-${EXISTING_BUILD}"
	[ "$EXISTING_BUILD" = "base" ] && OOT_DIR="/kbuild-ro/oot"
	[ -f "$KOUT/arch/arm/boot/zImage" ] || { log "ERROR: missing $KOUT/arch/arm/boot/zImage"; exit 1; }
	[ -d "$MODROOT/lib/modules" ] || { log "ERROR: missing $MODROOT/lib/modules"; exit 1; }
	KREL=$(cat "$KOUT/include/config/kernel.release")
	DTC_BIN="$KOUT/scripts/dtc/dtc"
else
	log "Cloning clean passport-kernel into case-sensitive container workspace"
	git config --global --add safe.directory "*"
	git clone -q --no-hardlinks /ksrc "$WORK/linux" >&2
	cd "$WORK/linux"
	log "Kernel base commit: $(git log -1 --oneline)"
	BASE_GIT_SHORT=$(git rev-parse --short=8 HEAD)

	log "Applying Passport Linux v0.3 + PassDroid L0 kernel patches (in numeric order)"
	APPLIED_PATCHES=""
	for p in /script/patches/*.patch; do
		[ -f "$p" ] || continue
		log "  patch: $(basename "$p")"
		patch -p1 < "$p" >&2
		APPLIED_PATCHES="${APPLIED_PATCHES}  - $(basename "$p")
"
	done

	KSRC="$WORK/linux"
	KOUT="$WORK/build"
	MODROOT="$WORK/modroot"
	OOT_DIR="$WORK/oot"
	mkdir -p "$KOUT" "$MODROOT"

	log "Configuring passport_defconfig (ARCH=arm LLVM=1 LOCALVERSION=$LOCALVERSION, LOCALVERSION_AUTO=n)"
	make -C "$KSRC" O="$KOUT" ARCH=arm LLVM=1 LOCALVERSION="$LOCALVERSION" passport_defconfig >&2
	"$KSRC/scripts/config" --file "$KOUT/.config" --disable LOCALVERSION_AUTO
	make -C "$KSRC" O="$KOUT" ARCH=arm LLVM=1 LOCALVERSION="$LOCALVERSION" olddefconfig >&2

	log "Building zImage, modules, and dtc with -j$JOBS"
	make -C "$KSRC" O="$KOUT" -j"$JOBS" ARCH=arm LLVM=1 LOCALVERSION="$LOCALVERSION" zImage modules scripts_dtc >&2
	KREL=$(cat "$KOUT/include/config/kernel.release")
	log "Built kernel release: $KREL"

	log "Installing stripped in-tree modules"
	make -C "$KSRC" O="$KOUT" ARCH=arm LLVM=1 LOCALVERSION="$LOCALVERSION" \
		INSTALL_MOD_PATH="$MODROOT" INSTALL_MOD_STRIP=1 modules_install >&2

	log "Building out-of-tree Passport modules (bb10_spf2, kpwr-poll, passport-usbin)"
	cp -a /launcher/modules "$OOT_DIR"
	for m in bb10_spf2 kpwr-poll passport-usbin; do
		log "  module: $m"
		make -C "$OOT_DIR/$m" KSRC="$KSRC" KOUT="$KOUT" >&2
	done

	mkdir -p "$MODROOT/lib/modules/$KREL/extra"
	for m in bb10_spf2 kpwr-poll passport-usbin; do
		cp "$OOT_DIR/$m"/*.ko "$MODROOT/lib/modules/$KREL/extra/"
		llvm-strip --strip-debug "$MODROOT/lib/modules/$KREL/extra/$(basename "$OOT_DIR/$m"/*.ko)" 2>/dev/null || true
	done
	rm -f "$MODROOT/lib/modules/$KREL/build" "$MODROOT/lib/modules/$KREL/source"
	depmod -b "$MODROOT" "$KREL" >&2
	DTC_BIN="$KOUT/scripts/dtc/dtc"
fi

[ -x "$DTC_BIN" ] || DTC_BIN=$(command -v dtc)

# Build Passport DTB using upstream launcher/dts/mk-dtb.sh against a 4-byte placeholder initrd
# (mk-dtb.sh checks that sed actually changed linux,initrd-end, so 0 bytes is rejected).
# When staging on BB10 for a specific initrd, fdtput / mk-dtb.sh updates linux,initrd-end to match.
log "Building Passport DTB (placeholder initrd-end; update per initrd when staging)"
printf 'LEST' > "$WORK/placeholder.initrd"
mkdir -p "$WORK/dts-stage"
cp -a /launcher/dts "$WORK/dts-stage/dts"
cp -a /launcher/loader "$WORK/dts-stage/loader"
KSRC="$KSRC" DTC="$DTC_BIN" sh "$WORK/dts-stage/dts/mk-dtb.sh" \
	"$WORK/placeholder.initrd" "$WORK/qcom-msm8974pro-blackberry-passport.dtb" >&2

# Assemble Debian package tree (armhf)
PKG_NAME="linux-image-7.3-passport"
# Debian version derived from KREL (e.g. 7.3.8-passport-leste -> 7.3.8+leste.v03.e82b94ab-2)
BASE_VER=$(echo "$KREL" | cut -d- -f1)
GIT_SHORT=${BASE_GIT_SHORT:-$(echo "$KREL" | sed -n 's/.*-g\([0-9a-f]\{8,\}\).*/\1/p' | cut -c1-8)}
GIT_SHORT=${GIT_SHORT:-local}
FLAV=$(echo "$LOCALVERSION" | tr -cd 'a-zA-Z0-9.')
FLAV=${FLAV:-passport}
DEB_VER="${BASE_VER}+${FLAV}.v03.${GIT_SHORT}-${PKG_REV}"
DEB_FILE="${PKG_NAME}_${DEB_VER}_armhf.deb"

PKG="$WORK/pkg"
mkdir -p \
	"$PKG/DEBIAN" \
	"$PKG/boot" \
	"$PKG/lib/modules" \
	"$PKG/usr/lib/linux-image-${KREL}/qcom" \
	"$PKG/usr/share/doc/${PKG_NAME}"

cp "$KOUT/arch/arm/boot/zImage" "$PKG/boot/vmlinuz-${KREL}"
cp "$KOUT/.config" "$PKG/boot/config-${KREL}"
[ -f "$KOUT/System.map" ] && cp "$KOUT/System.map" "$PKG/boot/System.map-${KREL}"
cp -a "$MODROOT/lib/modules/${KREL}" "$PKG/lib/modules/${KREL}"
rm -f "$PKG/lib/modules/${KREL}/build" "$PKG/lib/modules/${KREL}/source"

# Ensure OOT modules are present even in --existing-build mode
mkdir -p "$PKG/lib/modules/${KREL}/extra"
for m in bb10_spf2 kpwr-poll passport-usbin; do
	if [ -d "$OOT_DIR/$m" ]; then
		for ko in "$OOT_DIR/$m"/*.ko; do
			[ -f "$ko" ] || continue
			if [ ! -f "$PKG/lib/modules/${KREL}/extra/$(basename "$ko")" ]; then
				cp "$ko" "$PKG/lib/modules/${KREL}/extra/"
			fi
		done
	fi
done
depmod -b "$PKG" "$KREL" >&2

cp "$WORK/qcom-msm8974pro-blackberry-passport.dtb" \
	"$PKG/usr/lib/linux-image-${KREL}/qcom/qcom-msm8974pro-blackberry-passport.dtb"

INSTALLED_KB=$(du -sk "$PKG" | awk '{print $1}')

cat > "$PKG/DEBIAN/control" <<EOF
Package: ${PKG_NAME}
Version: ${DEB_VER}
Architecture: armhf
Maintainer: BlackBerry Passport Leste Port <passport-leste@localhost>
Installed-Size: ${INSTALLED_KB}
Section: kernel
Priority: optional
Depends: kmod
Provides: linux-image-${KREL}
Description: Linux ${KREL} kernel and modules for BlackBerry Passport (Maemo Leste)
 Mainline-based Linux ${KREL} zImage, stripped in-tree modules, out-of-tree
 Passport modules (bb10_spf2, kpwr-poll, passport-usbin), and device tree blob
 for the BlackBerry Passport (MSM8974 Pro).
 .
 Note: BB10's qload loads zImage, initrd and dtb from BB10 storage; the DTB
 shipped here uses a placeholder linux,initrd-end that must be updated to
 match the staged initrd size before launching on hardware.
EOF

cat > "$PKG/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e
if [ "\$1" = "configure" ] && command -v depmod >/dev/null 2>&1; then
	depmod -a "${KREL}" || true
fi
exit 0
EOF
chmod 0755 "$PKG/DEBIAN/postinst"

cat > "$PKG/usr/share/doc/${PKG_NAME}/README.Debian" <<EOF
BlackBerry Passport Linux kernel package (${KREL}) for Maemo Leste.
Built with ARCH=arm LLVM=1 from Passport kernel ${GIT_SHORT} plus applied patches:
${APPLIED_PATCHES}Out-of-tree modules included in /lib/modules/${KREL}/extra/:
  - bb10_spf2.ko
  - kpwr-poll.ko
  - passport-usbin.ko
EOF

dpkg-deb --root-owner-group --build "$PKG" "$WORK/out/$DEB_FILE" >&2
log "Built package: $DEB_FILE"
dpkg-deb -I "$WORK/out/$DEB_FILE" >&2
log "Module count in package: $(find "$PKG/lib/modules/$KREL" -name '*.ko' | wc -l)"
log "OOT module vermagics:"
modinfo -F vermagic "$PKG/lib/modules/$KREL/extra"/*.ko >&2

# Also emit standalone zImage and dtb beside the .deb for inspection
cp "$PKG/boot/vmlinuz-${KREL}" "$WORK/out/zImage-${KREL}"
cp "$WORK/qcom-msm8974pro-blackberry-passport.dtb" "$WORK/out/qcom-msm8974pro-blackberry-passport-${KREL}.dtb"

tar -C "$WORK/out" -cf - .
