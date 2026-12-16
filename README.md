# PassMaemoLeste

Maemo Leste on the BlackBerry Passport. No eMMC swap: a rooted BB10 hands off to a
mainline-based Linux kernel, and the root filesystem lives on a microSD card.

- `PLAN.md`, `MAEMO-LESTE-PLAN.md`: overall plan and Leste-specific plan
- `leste/debos/`: debos recipe (`passport.yaml`) for the rootfs
- `leste/boot/`: boot hand-off and card-image scripts
- `leste/kernel/`: kernel patches and packaging
- `leste/overlay/`: rootfs overlay (includes our `libpassport-tap.so` GTK2 module)
- `leste/src/passport-tap/`: source of the tap module
- `leste/leste-config-passport/`: device config package

Firmware, blobs, kernels, keys, logs and device identifiers are deliberately not in this repo.
