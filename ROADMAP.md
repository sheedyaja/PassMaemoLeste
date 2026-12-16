# Roadmap

Phases follow [MAEMO-LESTE-PLAN.md](MAEMO-LESTE-PLAN.md). Every phase ends with a test on the phone and
a way to roll back. Status as of 2026-12-16.

| Phase | Goal | Status |
|---|---|---|
| L0 | Build setup: debos recipe, kernel `.deb`, `leste-config-passport`, card image | ✅ Done |
| L1 | First boot to a console: OpenRC, SSH over Wi-Fi, watchdog keep-alive, return to BB10 | ✅ Working (1 h idle test not recorded) |
| L2 | Hildon on screen: X.org modesetting, Mesa freedreno, touch | ✅ Working (30 min GPU soak not recorded) |
| L3 | Square screen and keyboard: scaling, theme, input | 🟡 In progress |
| L4 | Daily basics: battery, charger, backlight, suspend, Bluetooth | ⬜ Not started |
| L5 | Modem: data and SMS (adopted BB10 modem, ofono) | ⬜ Not started |
| L6 | Sound and calls | ⬜ Not started |
| L7 | Camera, sensors, deep sleep | ⬜ Not started |
| L8 | Install without a computer; offer packages to Maemo Leste | ⬜ Not started |

## What works

- Boot from BB10 through `qload` into Leste. Reboot and power-off return to BB10.
- Watchdog keep-alive (`passport-alive`, in `sysinit`) and the hand-off exit on shutdown.
- Wi-Fi with DHCP at boot (`passport-wifi`). Key-only SSH.
- Hildon desktop at 60 fps: glamor with page flips off, which avoids the MDP5 "pp done" stalls.
- UI scaled 2× with `xrandr` on the 1440×1440 panel. Marina theme.
- Touchscreen and hardware keyboard (`qcom-spmi-keypad`).
- Settings and other icon views open on a single tap (the `passport-tap` GTK module).
- MCE screen blanking and touch lock turned off, because the power key is dead.
- Per-boot logs and dev hooks on the card's FAT partition. Auto-return to BB10 when nobody logs in.

## Next up (L3)

- [ ] Keyboard symbols and on-screen keys for Esc, Tab, Ctrl and the arrows
- [ ] Touchpad scrolling (`passport-touchpadd`)
- [ ] Check every main app (browser, terminal, settings) at 2× scale
- [ ] Re-enable a safe screen blank with wake-by-keyboard

## Known issues

- Hildon's Wi-Fi menu has no supplicant (`passport-wifi` owns `wlan0`). For development only.
- After a failed launch, BB10 needs a restart before the next launch.
- Silent resets (PMIC `0x88110200`) are also seen on BB10 alone. No reset log survives yet.
- No deep sleep, so battery life is a few hours.
