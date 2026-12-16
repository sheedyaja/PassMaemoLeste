# Passport Maemo Leste debos Recipe

`passport.yaml` builds a Maemo Leste (Devuan Excalibur, `armhf`) **rootfs tarball** for the BlackBerry Passport (MSM8974 Pro, Adreno 330).

- **No bootloader, no boot partition, no disk image:** BB10's `qload` loads `zImage`, `initrd`, and `dtb` directly from BB10 storage; this tarball is unpacked onto the microSD card's `ext4` root partition (`LABEL=leste-root`).
- **Key-only SSH, no default passwords:** both `root` and `user` passwords are locked (`passwd -l`). No SSH host keys or `authorized_keys` are baked into the tarball (`passport-import-ssh-key` generates host keys on first boot and imports `authorized_keys` from the card's FAT partition 1).
- **Local Passport `.deb` packages:** pass `-t local_debs:<dir>` (containing `leste-config-passport_*.deb` and `linux-image-7.3-passport_*_armhf.deb`) to install them during the build.

## Running with Docker (Colima `android`, arm64 host)

Colima on Apple Silicon runs an `aarch64` Linux VM without nested `/dev/kvm`, so:
1. Register `qemu-arm` in the VM kernel's `binfmt_misc` (`docker run --rm --privileged tonistiigi/binfmt --install arm`).
2. Run `debos` inside a privileged container with `--disable-fakemachine` and a Docker volume (`leste-debos-work`) so scratch/rootfs files stay off the Mac's internal disk.
3. Copy the finished tarball out to `/Volumes/leste-build/out/`.
