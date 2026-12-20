# Session memory (2026-12-19) — graphify / KB seeds

## Desktop Refresh UI (NEVER kill pcmanfm on RMB)

- **Symptom:** RMB → Refresh UI — icons gone ~5s, wallpaper stretch/flash, then restore.
- **Root causes:**
  - `soft_recycle` killed `pcmanfm --desktop` (full teardown).
  - `pcmanfm -w --wallpaper-mode=stretch` repainted wallpaper.
  - `desktop_mapped()` used missing `xwininfo` → false retries + `kill -9`.
  - `heal_tray_after_refresh` → `ps4-tray-order-lock once` (tray flicker).
- **Fix (SoT):** `scripts/linux-postinstall/ps4-desktop-refresh-ui.sh`
  - `view_refresh_in_place`: `sort=none`, touch Desktop, Xlib/xdotool F5, **no pcmanfm restart**.
  - `PS4_REFRESH_HARD=1` only for optional `hard_recycle_pcmanfm_desktop`.
  - `tray_quick_if_missing` replaces heavy tray heal.
- **DES-EMA:** `ps4-refresh-ui.desktop` sets `DISPLAY` + `XAUTHORITY`.
- **Deps:** `xdotool` on psxitarch (Arch archive); `check-desktop-refresh-no-move.sh` updated.
- **Graphify seeds:** `view_refresh_in_place`, `ps4-desktop-refresh-ui.sh`, `suppress_icon_snap`, `force_sort_none`, `items_xy_fingerprint`.

## Boot HDMI [FAILED] lines (systemd, not ps4-boot-log)

- **Three red lines:** `systemd-remount-fs` (LABEL=ps4linux fstab), `systemd-modules-load` ×2 (no module tree / crypto_user).
- **Heal:** `heal-boot-warnings-ps4.sh` → `fix_benign_systemd_red_failed` (fstab + modules-load mask).
- **SoT log:** `ps4_boot_log systemd-skip`.
- **Seeds:** `fix-fstab-remount-ps4.sh`, `fix-systemd-modules-load-ps4.sh`, `heal-boot-warnings-ps4.sh`.

## Spotify / Cursor / Battle.net / GitHub (Baikal)

- **Spotify:** Official client via **Flatpak** `com.spotify.Client` (glibc 2.33); not Chromium wrapper. `install-spotify-native-ps4.sh`, `sync-spotify-auth-from-mac.sh`. Launcher: **direct** `flatpak run --user` (do **not** wrap `ps4-run-heavy`). `harden-…` must not rewrite run-heavy with `OOMScoreAdjust`. Full recipe: `docs/PS4-SPOTIFY.md` + `graphify-out/memory/spotify-flatpak-launch-2026-12-20.md`.
- **Cursor:** `sync-cursor-settings-from-mac.sh`, `sync-cursor-auth-from-mac.sh`, `ps4-cursor.sh` `--classic` + `--password-store=basic`; Mac Keychain → Linux peanuts auth.
- **Battle.net:** No native Linux client — Wine 11.23 staging + `install-battlenet-wine-ps4.sh`, `explorer /desktop=BattleNet,1280x800`.
- **GitHub on Arch:** SSH key + `gh auth login --with-token`; desktop clone scripts.

## Bluetooth

- **`blueman-applet` must run** for `ps4-bluetooth-gui` / tray shortcut (DBus `org.blueman.Applet`).
- **Tray:** shortcuts-only; `ps4-blueman-divert-tray.sh` → noop `blueman-tray`; `ps4-blueman-backend.sh`.
- **Seeds:** `ps4-bluetooth-gui.sh`, `enable-bluetooth-ps4.sh`, `ps4-tray-shortcut.sh bluetooth`.

## Tray clock (2026-12-18/19)

- Fixed flicker: `ps4-tray-clock.py` fixed width; order-lock debounce.
- **Seeds:** `ps4-tray-clock`, `ensure_tray_clock`, `ps4-tray-order-lock.sh`.

## Shutdown splash

- `ps4-shutdown-with-splash.sh` + `ps4-fbstatus.sh` pending text: Rebooting/Shutting Down PS4.