# Security

## What is never in this repository

- Firmware or blobs from BB10 (Wi-Fi, Bluetooth, ADSP, modem), kernel images, initrds, `.deb`s and card images
- The watchdog value file `P`, private keys, SSH host keys, `authorized_keys`
- IMEI, serial numbers, MAC addresses, IP addresses, Wi-Fi names or passwords
- Boot logs and screenshots, which can contain any of the above

`.gitignore` enforces this. Before every push, check the staged content, for example:

```sh
git grep --cached -n -I -i -E '([0-9a-f]{2}:){5}[0-9a-f]{2}|imei|BEGIN .*PRIVATE|psk='
```

## Device posture: this is a development build

The image is made for bring-up on a phone you own, not for daily use:

- **SSH:** key-only. Password and keyboard-interactive login are off, and root login is off. The root and
  `user` passwords are locked.
- **sudo:** `user` has passwordless sudo, because the passwords are locked.
- **The card's FAT partition is trusted.** Scripts in `leste-dev/hooks-*` on the card run as root at
  boot, and `authorized_keys` is imported from it. Anyone who can write the card can run code as root.
  Keep the card in the phone.
- **Logs on the card** (`leste-logs/`) include `auth.log`, network state and process lists, and are
  readable from BB10.
- **Wi-Fi:** the PSK is written into `/etc/wpa_supplicant/passport-wlan0.conf` on the card when the image
  is made.

## Reporting

Open a GitHub issue for problems that do not expose anyone's data. For anything sensitive, such as a
leaked identifier in the history, contact the maintainer through GitHub first, and do not post details
in public.
