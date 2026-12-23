# PS4 Baikal Pro — WORKS / BREAKS (live scoreboard)

**Hardware:** Baikal Pro (`DG1307SML87IB`), neocine `5.4.247`.  
**Last proven:** 2026-12-18 — kernel `5.4.247-neocine-1.1-mts-cec` with `/dev/cec0` (`ps4_cec` @ ICC `0x3d`); prior LAN proof 2026-12-17 `5.4.247-neocine-1.1-mts` + `ps4_gbe` → **`eth0` UP**. Arch Wi‑Fi SSH, Lightshot, desktop/start menu. **Bravia / no-signal recovery = 720p↔1080p mode bounce only** — never ask for physical HDMI unplug. TV Bravia Sync TX still unproven (LA/phys-addr).

**2026-12-16 21:29 (user-confirmed TV picture):** After a Bravia switch + TV reboot the TV stayed black with `edid_bytes=0`. Recovered by a 1920x1080 → 1280x720 → 1920x1080 `xrandr` mode bounce (after one HPD cycle and a `force=on` 3s test had not helped). The 720p step logged `clock recovery failed` at 21:28:51–54 and the link then came back `Good`. Guard `ps4-hdmi-guard` is **stopped + masked** (`/etc/systemd/system/ps4-hdmi-guard.service` → `/dev/null`); watchdog no longer starts it. HDMI connect/disconnect now logged to `/var/log/ps4-hdmi-events.log`. Open: Battle.net window had unpainted strips and tray order looked different after recovery (not yet fixed). **Space+Enter** (either order, no key grab) runs that same one-shot bounce via `ps4-hdmi-space-enter.service` (2026-12-16 21:39). Ctrl+Space remains the layout toggle.

Authority for boot order/cmdline: `docs/PS4-AGENT-NEVER-BREAK.md` + `downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER`.

**2026-12-19 session snapshot (works / breaks / how anim boot works):** [`PS4-BOOT-ANIM-SNAPSHOT-2026-12-19.md`](PS4-BOOT-ANIM-SNAPSHOT-2026-12-19.md).  
**Initramfs file (pack, HDMI, logger):** [`PS4-INITRAMFS.md`](PS4-INITRAMFS.md).  
**2026-12-19 ~05:00 UTC+2 FTP status (works / breaks / results, console on Orbis):** [`PS4-SESSION-STATUS-2026-12-19.md`](PS4-SESSION-STATUS-2026-12-19.md).

---

## WORKS (keep forever)

| What | Evidence / how |
|------|----------------|
| HDMI desktop (X + jwm) | Lightshot; root `/usr/lib/Xorg :0 vt1` + `jwm` as `psxita` via `ps4-desktop-launch.sh` |
| Continuous desktop restore | `ps4-desktop-ensure.timer` `OnUnitInactiveSec=45s` + getty `Restart=no`/`TTYVTDisallocate=no`; soft-hold tty1/2/3 while X up (2026-12-17 — fixes mid-session VT_ACTIVATE death with no relaunch) |
| X/input hang self-heal | `desktop_up` requires `timeout 2 xset q`; `ps4-x-input-watchdog` kills Wine → ensure → soft reboot (rate-limited) after GPU hang (2026-12-18) |
| PSXITA wallpaper + Desktop icons | `wallpsxita.png` via pcmanfm; **never** force `ubuntu.png`; `ensure_desktop_icons` re-trusts `~/Desktop/*.desktop` after X relaunch (2026-12-16) |
| Arch/PS4 logo wallpapers (optional) | `~/.icons/jwm/wall-ps4-arch-{blue,purple,gold,red}.png` + `/usr/share/backgrounds/ps4-arch/` (spinner-free; 2026-12-16) |
| USB combo dock KB/mouse (`0513:0318`) | Physical input after clean Boot; X holds `/dev/input/event3`+`event4` |
| Keyboard layout US + UA | `setxkbmap us,ua` / `40-ps4-hid-combo.conf`; Alt+Shift toggles |
| Ignore Consumer Control / System Control as extra pointers | `MatchProduct` `Option Ignore` in `40-ps4-hid-combo.conf` |
| Seat0 for X | Recovery `getty@tty2`/`tty3` **stopped + disabled** before desktop |
| Bluetooth daemon + white tray button | `bluetooth.service` + `ps4-blueman-backend.sh` + tray LMB `ps4-bluetooth-tray-menu.py --quick`; **golden:** `restore-bluetooth-golden-ps4.sh` (2026-12-20 adapter On + DualShock 4 Alias) |
| Bluetooth self-heal + Wi-Fi power-save off (2026-12-22) | SSH: Wi-Fi FW hang in power-save resets the Marvell SDIO card hours after boot → BT `module_cfg_cmd(f1) failed`. udev `99-ps4-bt-heal.rules` → `ps4-bt-heal.service` rebinds only fn2; tested: broken → healed, Powered yes. [`PS4-BLUETOOTH-TRAY.md`](PS4-BLUETOOTH-TRAY.md) |
| **Spotify snap --devmode logs in + plays** | 2026-12-22 TV: QR login → library/playback. Strict snap dies (`cannot attach cgroup program`); Flatpak logs in then stalls. `install-spotify-snap-ps4.sh`. `docs/PS4-SPOTIFY.md` |
| **DualSense BT speaker + mic → PulseAudio** | 2026-12-22: pad speaker plays (user heard it), mic 30 s continuous. Opus in HID 0x36 / 0x31 type 2; `ps4-dualsense-audio@hidrawN` via udev. Discord: pick DualSense Speaker / Mic. [`PS4-DUALSENSE-AUDIO.md`](PS4-DUALSENSE-AUDIO.md) |
| **DualShock 4 BT speaker + BT battery tray icons** | 2026-12-22: DS4 speaker plays (SBC in 0x17, user heard it). Tray: one icon + battery % per connected BT device (DualSense 15+, DS4 10+ on the TV). [`PS4-DUALSENSE-AUDIO.md`](PS4-DUALSENSE-AUDIO.md), [`PS4-BLUETOOTH-TRAY.md`](PS4-BLUETOOTH-TRAY.md) |
| **CurseForge (native AppImage) manages WoW Forever addons in the Wine prefix** | 2026-12-22: the first-run scan found `…/World of Warcraft/_forever_/` ("Forever", valid). Mods Agent "boot loop" = 30 s start timeout on a loaded console, patched to 90 s; self-update re-extracts. [`PS4-CURSEFORGE.md`](PS4-CURSEFORGE.md) |
| GoldHEN FTP on Orbis only | `10.0.1.7:2121` (IP can move); push/read `/data/linux/boot/` **while on GoldHEN** — **FTP is unavailable during Arch boot/desktop** (2026-12-19) |
| Arch SSH on Linux only | Wi‑Fi `psxita@10.0.1.11` and/or LAN `psxita@10.0.1.7` (`eth0`) after NM is up — **no SSH on Orbis**; use FTP there instead (2026-12-19) |
| Built-in Baikal LAN (`ps4_gbe`) | Kernel **`5.4.247-neocine-1.1-mts`** (and `-mts-cec`) binds `104d:90d8` → `eth0`; NM `ps4-ethernet`; proven 2026-12-17 |
| HDMI-CEC adapter (`ps4_cec`) | Kernel **`5.4.247-neocine-1.1-mts-cec`** + modules → **`/dev/cec0`** @ ICC `0x3d` (2026-12-18). **`tx_mode=1` fill-only OK**; **any kick/`tx_mode=2` wedges ICC** — default soft; see `docs/PS4-HDMI-CEC.md` |
| MN864729 CQ RO via `/dev/icc` | 2026-12-18: userspace CQ READ proves IRQ page `0x10` (f0f match); CQ `0x80` ≠ SMBus `@0x3d` CEC map; **no kick**; dumps `tmp/ps4-cec-cq-ro-probe.txt` + clean-boot reconfirm |
| CEC clean-Boot soft session | 2026-12-18 ~09:52: `tx_mode=0` → `/dev/cec0`; CQ RO OK; phys `1.0.0.0`; D=0; Lightshot OK — full log in `docs/PS4-HDMI-CEC.md` Experiment log |
| CEC TX map offline hunt | 2026-12-18: f0f/psdevwiki/EMC blobs/GitHub — **no published kick**; next = Orbis UART/`hdmiw` or I2C sniff (`docs/PS4-HDMI-CEC.md` Offline TX map hunt) |
| DualShock BT mic / chat audio | **Goal** 2026-12-18: learn Orbis pad BT mic path → implement on Arch — `docs/PS4-DUALSHOCK-BT-MIC.md` (not done yet) |
| Orbis soft-reboot via `/tmp` helper | 2026-12-18: sick `loop0` → rootfs `ps4-orbis-reboot.sh` EIO; **scp → `/tmp` + `sudo bash`** → sysrq `b` → Orbis (user-confirmed) |
| `/ps4hdd` full RW | Explicit `rw` mount + `ps4-ensure-ps4hdd-rw.sh`; overwrite-existing on dirty UFS CG (2026-12-17) |
| Bootargs without legacy cgroup cmdline | PKG path; no `unified_cgroup_hierarchy=0` |
| Early + post-UFS boot watchdog handoff | Busybox `sleep`, durable cancel, no WD across `switch_root` |
| Lightshot self-check | `lightshot` → `/tmp/lightshot-now.png` (not fb0 alone) |
| Single volume tray icon | `/usr/local/bin/ps4-pasystray` single-instance wrapper; xdg Hidden; desktop-launch prunes extras (2026-12-16) |
| Single Wi‑Fi tray icon | `/usr/local/bin/ps4-nm-applet` single-instance wrapper (same rule as volume); xdg Hidden; desktop-launch prunes extras (2026-12-16) |
| Uniform tray + Lightshot button | JWM `Tray height=48` (never 32) + `/usr/local/bin/ps4-tray-lightshot.sh` left of Dock; Lightshot-verified (2026-12-16) |
| Ukrainian locale | `uk_UA.UTF-8` + `firefox-i18n-uk` + `aspell-uk`; keyboard stays `us,ua` (2026-12-16) |
| Wi‑Fi SSH + dual-net ready | `mlan0` → `10.0.1.11`; NM `Ace` + `ps4-ethernet` (autoconnect priority 100); `ps4-dual-net.service` enabled — when an `eth*` iface appears, cable wins without touching live Wi‑Fi |
| Full JWM start menu (apps tree) | `ps4-jwm-xdgmenu` wrapper (DISPLAY + `&` escape); favorites + categories; stock bare `xdgmenumaker` was disabled by `fix-jwm-console` (2026-12-16) |
| Desktop LMB/RMB vs Start menu | Main `RootMenu onroot="8"` + tray `root:8` / Alt+F1; LMB/RMB go to pcmanfm (`show_wm_menu=0`) — not JWM (2026-12-16) |
| Align Icons H/V + to grid | Desktop **RMB** submenu via libfm DES-EMA (`~/.local/share/file-manager/actions/ps4-align-icons-*.desktop`) + Start menu; `show_wm_menu=0` kept (2026-12-16) |
| Desktop invisible snap grid | `ps4-desktop-icon-snap` lattice **240×224** (half density vs 120×112), tol±2px; **pitch change preserves x/y** (no mass remlayout); drag-settle snaps only (2026-12-18) |
| Refresh UI keeps icon x/y | RMB Refresh soft-recycles pcmanfm only; suppresses snap; re-asserts `sort=none` after pcmanfm stomps `mtime` (2026-12-18 Lightshot) |
| Never `jwm -restart` from enable-align | That exited jwm with no respawn → Start+tray gone; enable script is USR1-only; Lightshot gate rule added (2026-12-16) |
| HDMI DPMS stay-on (safe) | `ps4-display-stay-on.service` — keeps DPMS off; never `xrandr --off` (2026-12-16) |
| HDMI Bravia soft-first heal | `ps4-hdmi-bravia-heal.service` — soft unblank on Monitor Off/Bad; then **720p↔1080p mode bounce** (not HPD); old 10Hz guard stays masked (2026-12-18) |
| Golden 2026-12-22 (tray + BT + HDMI wake) | `ps4-ui-boot-heal.sh` manifest restores BT input.conf guard/drop-in/input.conf, polish, HDMI wake+bounce, battery tray from `/ps4hdd/system/boot`; BT golden tree (with guard) on HDD + `/usr/local/share/ps4-linux-pro/bluetooth-golden`; repo gate `scripts/check-golden-tray-bt-2026-12-22.sh` in lint-all |
| Paired pads reconnect after reboot | 2026-12-22: rebuilt image had no `/etc/bluetooth/input.conf` → BlueZ 5.61 default `ClassicBondedOnly=true` → btmon: pad's HID PSM 17 "Connection refused - security block" ~30 ms before encryption → blink + off. `ps4-bt-input-conf.sh` runs as `ExecStartPre=-+` of bluetooth.service (drop-in `ps4-input-conf.conf`; `+` because ProtectSystem=full) and rewrites input.conf before every bluetoothd start. DualSense reconnected on PS press |
| Pads never host-paged (2026-12-23) | After reboot the DualSense connected and dropped instantly: its own link-up started autoreconnect, whose `bluetoothctl connect` collided with it (btmon Page Timeout / Connect Failed). Now pads are only trusted, never connected from the host; link-up → `ps4-bt-trust.service` (`--trust-only`). Verified 0 host pages, DualSense stayed connected. Golden (boot heal + repo gate). [`PS4-BLUETOOTH-TRAY.md`](PS4-BLUETOOTH-TRAY.md) |
| Pad D-pad / L3 / R3 / mic button | 2026-12-22, golden. **Proven by hand:** D-pad → arrow keys; DualSense mic button → LED lit + muted (state file 1, PulseAudio `dualsense_mic` Mute: yes, 3 s recording peak 0). L3/R3 → left/right click and sticks (left = cursor, right = focused non-maximized window) proven by hand 2026-12-22. No injection while a game has focus. Details `docs/PS4-BLUETOOTH-TRAY.md` |
| Pad face buttons ✕ ○ □ △ (2026-12-23) | ✕ Enter, ○ Esc, □ Tab, △ Space on DualSense + DualShock 4; golden. Live DualSense virtual device advertises the keys; DS4 mapping from hid-sony keymap (DS4 not connected for a hand test yet). Gated off in games like every other binding (touchpad + mic mute stay). Tests `test/python/test_pad_input.py` |
| WoW square shadow under character (TO-DO, driver) | 2026-12-23: still square after clean shader cache + LLVM recompile, shadow quality 1, texture resolution 1, projected textures on (`/console` proven). Not a CVar/cache — RADV/Liverpool texture bug class (like the green shards). Next steps in `docs/WOW-FOREVER-PS4-OPT.md` |
| Bravia Sync auto input switch (TO-DO, user 2026-12-23) | Not working under Linux: the TV does not switch to the PS4 by itself like Orbis does. CEC TX start is still unmapped (`tx_mode=2` wedges ICC — banned). Plan in `docs/PS4-HDMI-CEC.md` (TO-DO section) |
| One sound icon after boot (2026-12-23) | Two `pasystray` after boot: jwmrc StartupCommand `pasystray &` raced `ps4-tray-order-lock.sh once`. Every starter now goes through `flock -n /tmp/.ps4-applet-<name>.lock` (jwmrc SoT migrates the bare lines). Duplicate stopped live; next-boot proof pending |
| Tray after reboot: stock applets + seconds clock | 2026-12-22: `ps4-desktop-polish.sh` no longer pkills nm-applet/pasystray/blueman-tray (it did ~1 min after login; order-lock watch is off so nothing restarted them → no LAN/sound icons). Polish ends with a final `ps4-tray-order-lock.sh once`. `ps4-tray.conf`: only freemem + lightshot TrayButtons + language Dock; Clock `%H:%M:%S`. JWM 2.3 `-reload` = menus only → tray edits use `-restart`. Screenshot-verified |
| HDMI TV input switch (PS5→PS4) | Linux sees no event; `ps4-hdmi-wake-bounce.service` bounces on first input after 120 s idle, PS button held 1 s, or Space+Enter — verified 2026-12-22. TMONREG bit 2 = candidate auto-detect. [`PS4-HDMI-INPUT-SWITCH.md`](PS4-HDMI-INPUT-SWITCH.md) |
| HDMI no-signal agent recovery | `ps4-hdmi-mode-bounce.sh` only — **never** ask user to unplug cable (`ps4-hdmi-never-ask-unplug.mdc`, 2026-12-18) |
| Boot display: two products | `BootDisplayMode` + `ps4-boot-display.sh` — **HdmiLogs** vs **Animation** isolated (cmdline/UI/init); anim tuning stays in splash only (2026-12-16) |
| Anim smoothness | GIF = Mac source only; boot paints **fbraw**. Animator is a **bg worker** (high ionice/nice); preload is **async** so spinner never stalls on “waiting for disk…”. Never paint from `/ps4hdd` mid-spin (2026-12-17) |
| Anim ≠ logs on HDMI | `ps4-hush-console.sh printk` must **not** mean logs (that rebound vtcon mid-anim). Anim = printk 0 + vtcon unbound; logs product gets full-width `stty cols 240` (2026-12-17) |
| Boot logs readability | Match **Nazky stock**: logs mode = keep console visible + Nazky `>>>` einfo (not our old printk 0). Logger owns HDMI; raw printk stays quiet (`1 4 1 7`) after takeover. Plus geom/wrap/colors + dmesg replay after fbcon. How-to: [`PS4-BOOT-LOGS.md`](PS4-BOOT-LOGS.md) (2026-12-17) |
| HDMI Boot logs on TV during install | 2026-12-19 ~05:33 user photo: logs product painted `>>>` install-HDD / `mkfs.ext2` on HDMI. Initramfs [`PS4-INITRAMFS.md`](PS4-INITRAMFS.md). |
| Tray KB switcher EN/UA | JWM icon-only **48×48** bold white EN/UA (no keyboard glyph); menu English US + Ukrainian only (2026-12-16) |
| Tray LAN (wired) icon | White RJ45 art; **TrayButton shortcut** (instant) → nm-connection-editor; SoT order …\|lan\|wifi\|… (2026-12-17) |
| Tray icons = shortcuts | Locked tray is JWM `TrayButton` + `ps4-tray-shortcut.sh` — not Dock StatusIcon processes; no multi-attempt embed (2026-12-17) |
| Tray Fluent + gothic clock + EN Dock | Segoe Fluent shortcut PNGs; mid-tray `ps4-tray-clock` (Yeseva One 21, locale from `/etc/locale.conf`); language StatusIcon re-embeds after jwm restart. Golden freeze `assets/psxitarch-safe-default/` + `restoration-example-hdmi.png` (2026-12-18 Lightshot) |
| Correct time + seconds | `Europe/Kyiv` + `systemd-timesyncd` (pool.ntp.org / Cloudflare); overlay clock `%A %d %B %Y %H:%M:%S` (2026-12-18) |
| Clock viewable ≠ pgrep | Mid-tray datetime must be X `IsViewable` (≥200×24). Unmapped zombie PID held flock → empty Spacer while golden heal said OK. `ensure_tray_clock` / wrapper / desktop-ensure restart unmapped; `check-tray-clock-viewable.sh` (2026-12-18 Lightshot after forced-unmap heal) |
| Clock stable (no flicker/jump) | 2026-12-19: overlay uses **fixed width** (worst-case locale string), tick updates text only (no resize/re-center); gentle `_ensure_mapped` (no hide/show); order-lock debounces unmapped before restart. 10s tray ffmpeg: seconds tick, **same horizontal position** (`tmp/ps4-tray-f000.png` vs `f150.png`) |
| Clock self-repairs X-unmap | 2026-12-18+19: periodic viewable check + deiconify/show (debounced); `xwininfo` on miss; `ensure_tray_clock` waits 0.5s before kill |
| No post-desktop HDMI bounce | 2026-12-18: `ps4-hdmi-bounce-once.service` disabled (it caused the 1s blink/white-noise ~8s after desktop; picture was already fine). `ps4-hdmi-bravia-heal` (only on bad picture) + Space+Enter recovery stay. `heal-boot-warnings-ps4.sh` keeps it disabled |
| Cursor SQLite self-heal | 2026-12-18: `ps4-cursor.sh` runs pre-launch `PRAGMA quick_check` on `globalStorage/state.vscdb`; on WAL/B-tree corruption after hard/sysrq reboots, quarantines corrupt DB, runs `sqlite3 .recover` (or restores rolling `.ps4-good` backup), and launches cleanly without `Storage Error`. Verified via Lightshot (239 rows recovered) |
| Input watchdog no boot-reboot deadlock | 2026-12-18: Fixed self-deadlock (`ps4-desktop-ensure` held lock → called `ps4-x-input-watchdog check` → called `desktop-ensure` recursively → flock skip → `systemctl reboot` mid-boot at 12:25:25). `x_responsive()` now tries `env -u XAUTHORITY` first + 4s timeout; `desktop-ensure` kills Wine inline (no recursive watchdog call); watchdog only reboots after boot (`uptime>=300`, prep/polish finished, real `rc=124` hang or `amdgpu_job_timedout`); `stop_getty`/`loginctl` bounded with `timeout 2` |
| Boot polish vs ensure grace (deployed) | 2026-12-19 FTP sync: `/run/ps4-desktop-polish-active` + `ps4_desktop_polish_active()` — `desktop-ensure` timer starts **after** polish; ensure/watchdog defer X probe/kill while polish runs (fixes 01:21 boot freeze: ensure timer + sync ensure + xset under load). **Await Boot proof on TV/SSH.** |
| Anim boot + e2fsck before mount | 2026-12-19 user: anim mostly consistent; one boot showed `ps4-init-splash.sh fail` + Ctrl+Alt+Del (cannot mount root). FTP tail: `e2fsck_probe_fs: not found` (ash grow path) + `loop0` mount **I/O error**. Fix: define `e2fsck_probe_fs` before grow; init retries on `probe_fs`/`splash` not-found. Re-sync + Boot; if mount I/O persists → journal/full e2fsck on next good init path. |
| Anim status timer on spinner | 2026-12-19: `(Ns)` under spinner used 30s buckets + t0 at animate start → stale/wrong time and text vanishing during slow strip rebuild. Fix: `ps4_boot_splash_t0_ensure` at Welcome; elapsed refresh every 1s (`.1f`); faster strip recovery. FTP `ps4-arch-e2fsck-force` armed after mount I/O (`a6f73f8`). |
| Clock font customizable | Default **SF Pro Text Regular 17**; `~/.config/ps4/tray-clock.conf` — **mtime** poll ~30s (not per-tick fc-list) |
| Golden UI restore 2026-12-19 | `restore-jwm-safe-default-ps4.sh`: mushroom `onroot=8`, nested **Applications** (`ps4-jwm-xdgmenu`), PS easter egg (`python-xlib`); snapshot `~/.ps4-linux-pro-ui-safe/` |
| Exit splash status text | Start → Reboot / Turn off: anim shows **Rebooting PS4** or **Shutting Down PS4** on the blue band (`ps4-shutdown-with-splash.sh` + `ps4-fbstatus.sh`); next Linux boot reads one-shot `ps4-boot-status-pending.txt` on HDD (2026-12-19) |
| Fast desktop-prep (stamp-skip) | `ps4-boot-opt.sh` + `run_once` enables; early X/jwm launch; `ntpdate` **masked**, `NetworkManager-wait-online` **disabled**; stamps under `/ps4hdd/system/boot/ps4-enable-stamps/` (2026-12-16) |
| Wine runners on disk | `~/Games/runners/wine-11.23-staging-amd64` + Wine-GE tree present (install path for Windows apps) |
| **Battle.net launcher under Wine** | 2026-12-17 Lightshot: full UI (WoW Forever / Play / friends). Needs `wine explorer /desktop=BattleNet,…`, `ps4-run-heavy` **nice/ionice fallback** (user systemd scope fails), soft-GL (`GALLIUM_DRIVER=llvmpipe`). Cold start can look blank ~30–60s while CEF GPU process AVs then falls back |
| **WoW Forever login + render (2026-12-21)** | TV screenshot: logged in → "Choose Your Experience Preset", 29.9 FPS on RADV/DXVK sidecar. Login **only** via Battle.net **Play** with BN started by Desktop **WoW Forever** (GPU env + per-exe `AppDefaults` DLL overrides); in-game password → `BLZ51914400`, direct `-launcherlogin` → `WOW51900308`. BN setting *Exit Battle.net completely* frees RAM. [`WOW-FOREVER-PS4-OPT.md`](WOW-FOREVER-PS4-OPT.md) |
| **WoW Forever update-proof fixes (2026-12-21)** | SSH: `wow-forever-fixup.path` (system unit, inotify on `.build.info`/`Wow.exe`/`d3d11.dll`/`dxgi.dll`) restored a deliberately broken DXVK dll, then went idle. Build 1.60.1.71542 runs 30 FPS on ACO; `PS4_WOW_LLVM=1` crashes it at device create. [`WOW-FOREVER-PS4-OPT.md`](WOW-FOREVER-PS4-OPT.md) |

---

## BREAKS / DOES NOT WORK (never again or still broken)

| What | What happens |
|------|----------------|
| `systemd.unified_cgroup_hierarchy=0` / cgroupv1 cmdline | No-signal + hard freeze after `switch_root` |
| `ps4-startx.service` with `Conflicts=getty` | HDMI blank + hard freeze |
| Bare `exec startx` from getty profile | getty start-limit → black HDMI |
| Ensure timer **OnBootSec-only** (stops after ~5min) | X can die mid-session (`VT_ACTIVATE`) with SSH up and no relaunch (2026-12-17) — use `OnUnitInactiveSec` continuous |
| getty@tty1 `Restart=always` + `TTYVTDisallocate=yes` under live X | VT thrash / seat fight → X dies; override must be `Restart=no` + `TTYVTDisallocate=no` while desktop owns vt1 |
| `runuser`/user `startx` without root X on vt1 | DRM “Unable to retrieve master” |
| Bind **dummy** vtcon | Black HDMI while Arch/SSH still alive |
| `runuser` jwm **without** user `XDG_RUNTIME_DIR` + dbus | Black desktop, no icons; blueman/nm-applet die on `/run/user/0` |
| Active recovery `getty@tty2`/`tty3` under desktop | Steals seat0 → KB/mouse dead in X |
| Thrash-kill `pcmanfm` / leave `desktop_bg=#000000` | Wallpaper looks “ruined” (black); icons can vanish until re-trust |
| Kill/relaunch X for HDMI without `ensure_desktop_icons` | Desktop launchers exist but pcmanfm hides untrusted `.desktop` (2026-12-16) |
| `pcmanfm --desktop` alive but window **IsUnMapped** | Icons gone + desktop not RMB-clickable; heal with `ps4-desktop-icons-failsafe` (2026-12-16) |
| `setxkbmap de` in `.jwmrc` StartupCommand | Keys “wrong” (German layout) |
| Consumer Control left as second core pointer | Mouse feels broken / jumpy |
| USB `authorized` toggle / reckless xHCI unbind on live host | `xhci_aeolia` HC died; KB/mouse gone until **power-hold** |
| Forever/DXVK `amdgpu_job_timedout` left running | Xorg+jwm still “up” but `xset` hangs → KB/mouse dead; ensure skipped on pgrep-only (2026-12-18) |
| Forever closest: proper window + WoW cursor + **black client**, then freeze | **Closest hardware progress (2026-12-18, user-confirmed):** proper Forever window opened, cursor became the **in-game WoW cursor**, **client area stayed black**, then `amdgpu_job_timedout` ring gfx / `Wow.exe` `dxvk-submit` → X wedge / SSH refused / power-hold. ACO **and** LLVM both hang after Dx11 create+present. Wine vdesk was worse (taskbar “wine”, no in-game cursor). `DXVK_CONFIG` env ignored (still 5 compiler threads — need `dxvk.conf`). Sidecar Mesa `/opt/mesa-ps4-patched` is Vulkan-only prep; **no TV proof** it paints Forever. Detail: [`WOW-FOREVER-PS4-OPT.md`](WOW-FOREVER-PS4-OPT.md). |
| `llvm11-libs` overwriting `llvm-libs-git` libLLVM | mesa-git dri fails `AtomicCmpXchgInst`/`AtomicRMWInst` old ctors → AIGLX swrast fail → **no GLX** → Wine `eglChooseConfig`/no window. Sidecar Mesa on `LD_LIBRARY_PATH` also breaks winex11 EGL — Vulkan-only path |
| **Auto `LD_PRELOAD` `libllvm_oldctor.so` into `Xorg`** | **2026-12-18 (3 consecutive boots `10:59`/`11:11`/`11:28`):** `Xorg` immediately wedged (`timeout 2 xset q` hung → `desktop-ensure` 60s `kill -9 Xorg` relaunch loop, looks frozen). Must stay disabled by default (opt-in `ps4-want-llvm-oldctor-xorg` only); guarded by `scripts/check-xorg-no-llvm-preload.sh` + `.cursor/rules/ps4-xorg-no-llvm-preload.mdc` |
| Soft-kill Xorg/jwm mid-session to restore GLX | 2026-12-18: after shim install + `ps4-desktop-launch` recycle, host went unreachable (no ping/SSH) — treat as freeze-class until proven safe |
| Soft `systemctl reboot` when rootfs/`reboot.target` I/O-broken | Access denied / unit error — need power-hold to Orbis |
| `/usr/local/sbin/ps4-orbis-reboot.sh` EIO on sick `loop0` | Script unreadable on dying Arch.img — **scp helper → `/tmp` then `sudo bash /tmp/ps4-orbis-reboot.sh`** (sysrq `b`; proven 2026-12-18). See `.cursor/rules/ps4-orbis-reboot-sick-rootfs.mdc` |
| Trust Mac FTP `/data` health alone | Dual-slot lie; heal uses `/user` when present |
| Boot-time SSH / dropbear / early-ssh | Forbidden (net failsafe + policy) |
| `pacman -Sy` / NM reconnect / iface flush in heal while SSH up | Drops live session |
| JWM `pasystray` **and** `/etc/xdg/autostart/pasystray.desktop` both enabled | Two volume icons in tray (2026-12-16) |
| JWM `nm-applet` **and** `/etc/xdg/autostart/nm-applet.desktop` both enabled (or bare `nm-applet` on every jwm restart) | Three+ Wi‑Fi icons in tray (2026-12-16) |
| Expect built-in LAN on stock neocine `5.4.247` (no `-mts`) | PCI `104d:90d8` unbound — no `eth*`. Use **`neocine-1.1-mts`** bzImage (`CONFIG_PS4_GBE`); not sky2/userspace |
| `mount … onerror=panic` remount on dirty UFS | Next write can **kernel panic** — use remount `rw` only; prefer overwrite existing files |
| **Auto HDMI HPD guard / debugfs `force` off→on loop** | Feedback loop → `amdgpu … clock recovery failed` → TV no signal until **physical HDMI unplug ~5s**. Guard + hotplug **must stay masked** (2026-12-16). **2026-12-17 live regression:** `ps4-hdmi-guard.service` found **enabled+running** again — remask (see `docs/PS4-ARCH-PERF-SAFE.md`) |
| Leave DRM `HDMI-A-1/force=on` | Lies about sink; breaks real detect — keep `unspecified` (`echo -n`) |
| `xrandr --output … --off` | Can brick link / wrong mode (never) |
| Bare `<Include>exec: xdgmenumaker…` without DISPLAY | Empty/broken Apps menu — use `/usr/local/bin/ps4-jwm-xdgmenu` |
| JWM `RootMenu onroot="12"` (LMB opens Start) | Steals desktop clicks; use `onroot="8"` + tray `root:8` |
| Forever via **working** sidecar RADV (2026-12-20) | Earlier "sidecar" runs never loaded it (`libLLVM-11.so.1` missing → ICD dlopen fail → DXVK `VK_KHR_surface not supported` → WoW *"3D accelerator card is not supported"*). Fixed with `ps4-llvm11-shim.c` + DXVK self-heal in launcher. First real run: `Dx11 Device Create Successful` on `AMD RADV LIVERPOOL (ACO)`, window on TV, swapchain **IMMEDIATE**, then `ring gfx timeout` (dxvk-submit) ~25 s → X D-state. **`amdgpu_gpu_recover` debugfs hard-locked the console (no ping) → never use.** Next lever: force FIFO. [`WOW-FOREVER-PS4-OPT.md`](WOW-FOREVER-PS4-OPT.md) |
| **Native WoW / Battle.net on Linux** | No official Linux client; Wine path only |
| Battle.net without Wine virtual desktop | 2026-12-22: **fixed, now the default.** The hidden main Qt window ("Battle.net", 640×480) only needs one `xdotool windowmap`, done by a 120 s helper in `wow-forever-launch-ps4.sh`; then login + the maximized client appear (TV). No blue frame. `PS4_BNET_VDESK=1` = old vdesk. Before: IsUnMapped / 113×2 "not opening" |
| Battle.net Agent hammering rootfs | 2026-12-16 21:47: `EXT4-fs error (loop0)` + UFS inode read fail while Agent/explorer wrote heavily — stop Wine if rootfs goes EIO |
| Bravia Sync auto-heal / TV control | `/dev/cec0` now exists on `-mts-cec` after loading modules (2026-12-18), but **phys addr stays `f.f.f.f`**, LA not allocated, and a `cec-ctl` TX attempt hung — do not claim Sync. HPD can stay `connected` across a PS5 input switch with empty EDID/ELD (2026-12-16). Bounce remains the hard recovery — see **Orbis vs Linux HDMI** below |
| CEC `tx_mode=2` / kick @`0x8f` (or candidates) | Wedges ICC mutex → D-state (`cec-ctl`/`ps4_cec`) → SSH death until **power-hold** (2026-12-18) |
| Full CQ page-scan via `/dev/icc` | Hundreds of ICC READs pile D-state waiters (2026-12-18) — anchors + IRQ `0x10` window only |
| Orbis app “Kernel bad size” on CEC bzImage | Active `bzImage` 7.8 MiB (`-mts-cec`) failed the hard **8 MiB** floor before catalog (empty HTTPS URL → “re-download” noop). Fixed in PKG **0.7.213** (catalog-first); restore proven `mts` 9.1 MiB if slots desync (2026-12-18) |
| Arch.img HDD I/O collapse mid-session | 2026-12-18: after reboot, `blk_update_request` I/O errors on `sda`/`dm-0`/`loop0` → `/usr/bin/{git,curl,gcc,Xorg,tar,…}` EIO/segfault; no `:0`; SSH then reset. **Do not** build Mesa / pacman on that live root — restore LKG / next Boot after Orbis; sidecar Mesa build off-box (`tmp/mesa-sidecar-build`) |
| Treat zeros `Arch.img` as bootable root | 2026-12-19 ~05:00 UTC+2 FTP: `/user/home/Arch.img` **107374182400** bytes, mtime **00:43:04 GMT**, offset 1080 = `00 00`. Earlier Boots: `mount loop0` **Input/output error** → STOPPED. Handler now catches, classifies, and self-heals (no STOP). Confirmed zeros resume installer; unreadable never mkfs. Size SoT **160**. **Await Boot proof.** |
| Boot STOP / halt on recoverable errors | STOPPED sleep loops left health BOOTING and never repaired zeros/mount I/O. Handler catch → classify → restore helpers / e2fsck / installer / extract. STOP is not an option. **Await Boot proof.** |
| Boot intent + replace wiped Arch.img at 100G | 2026-12-19 00:43 UTC: user **Boot** (`intent=boot`) but rev 10 logged `no finished target` then `removing previous Arch.img for replace` and allocated **100 GB**. Console size stamps are now **160**, but the zeros file is still 100 GiB. Boot must never wipe a usable ext root. |
| Boot logs P2 sync `start-logs` / pre-UFS HDD writes | 2026-12-19 ~05:08: user Boot → no HDMI, logger wrote **zero** new lines, health stayed leftover `SUCCESS` (Linux never stamped `BOOTING`). Launcher did write intent/bootargs. Fix: `apply_logs` uses `start-logs-bg` only; no `/ps4hdd` writes before UFS; handler CLI never `exit` when sourced. **Await Boot proof.** |

---

## Orbis vs Linux HDMI (Bravia Sync / CEC)

**Goal:** Orbis-like seamless TV input / Bravia Sync under Linux. Not impossible — blocked on **driver/firmware plumbing**, not “TV magic.”

| Layer | Orbis (stock) | Linux (neocine Baikal / amdgpu) |
|-------|---------------|----------------------------------|
| HDMI video | MN864729 → TV | Same silicon; DRM/`amdgpu` modeset |
| Bravia Sync / Device Link | **CEC** via southbridge/EMC + HDMI bridge | **`/dev/cec0`** via `ps4_cec` on `-mts-cec` (2026-12-18); Sync TX still unproven |
| Link recovery after input switch | CEC + OS link management | **720p ↔ 1080p mode-bounce** (`ps4-hdmi-mode-bounce.sh`) — **never** ask to unplug HDMI |
| Forbidden “heal” | n/a | Continuous HPD / `force` off→on loops → `clock recovery failed` until bounce |

### Why Linux Sync is still incomplete

1. **Adapter present, link protocol not** — `/dev/cec0` works on `-mts-cec` after `insmod` (2026-12-18); TV Active Source / LA claim not proven (TX hung once).
2. **amdgpu DP-CEC** is not the PS4 MN864729/ICC path — `cec-utils` alone never was enough.
3. Historic **f0f / Orbis CEC** talks southbridge/EMC; Linux drives the **SMBus** map via `ps4_cec`. CQ `/dev/icc` RO proves IRQ page `0x10`; CQ `0x80` ≠ SMBus CEC. TX start still unknown — default soft.
4. After a PS5/other-input switch, **HPD often stays `connected`** while the Bravia stops clocking the PS4 lane — DRM thinks the cable is fine; only bounce re-trains.

### Feasibility ladder (nothing impossible — ordered)

| Step | What | Status |
|------|------|--------|
| A | Mode-bounce recovery (Space+Enter / `ps4-hdmi-mode-bounce.sh`) | **Works** — current SoT |
| B | Probe `/dev/cec*` + ICC `i2c` + ELD | `scripts/linux-postinstall/ps4-hdmi-cec-probe.sh` |
| C | Kernel: `ps4_cec` on MN864729 via ICC I2C (same pipeline as `ps4_gbe`) | **Live** 2026-12-18: `-mts-cec` + `/dev/cec0` bound `icc` `0x3d` — see `docs/PS4-HDMI-CEC.md` |
| D | Userspace: `cec-ctl` Active Source / Image View On after link-up | **Open** — phys addr / LA / TX ACK still heuristic |
| E | Optional: soft “input changed” heuristics (ELD/monitor_name flip) → bounce | Partial; bounce remains the hard recovery |

**LAN precedent (2026-12-17):** stock neocine had no `eth0` → vendored `ps4_gbe` into feeRnt tree → `5.4.247-neocine-1.1-mts`. CEC is the same class of work: neocine already has `ps4_bridge` + `drivers/ps4/icc/i2c.c` (adapter **`icc`**); we still need a `cec_adapter` that drives MN864729 CEC regs (f0f map) and a rebuilt bzImage.

**Verdict:** `/dev/cec0` exists; seamless Sync still needs proven TX/LA. Bounce remains product recovery; do not chase HPD spam or cable unplug.

**Probe evidence 2026-12-18 (Arch `5.4.247-neocine-1.1-mts-cec`, SSH `10.0.1.11`):** after `insmod cec` + `ps4-cec` → **`/dev/cec0`**; dmesg `MN864729 CEC … @0x3d` + `bound to icc 0x3d`; `cec-ctl` shows TX caps, phys `f.f.f.f`. Earlier same day on stock `-mts`: no `/dev/cec*`, ICC `i2c-0` ACK at `0x3d`. See `docs/PS4-HDMI-CEC.md`.

---

## Notes

- Kernel USB driver name is still `xhci_aeolia` on **Baikal Pro** (southbridge xHCI). Hardware is Baikal; do not “fix” by chasing a different driver name.
- **LAN:** `neocine-1.1-mts` provides `eth0` via `ps4_gbe`. Dual-net prefers cable when present; failsafe skips live `nmcli` when already online (SSH-safe). Stock (non-mts) neocine still has no copper driver.
- After USB host death: software reboot often fails → **power-hold ~15s → Orbis → Boot**.
- After Bravia Sync / TV input no-signal with `clock recovery failed`: run **`ps4-hdmi-mode-bounce.sh`** (720p→1080p). **Never** ask to unplug HDMI or power-cycle the TV. Do not re-enable continuous HPD guard.
- Verify UI with Lightshot + read the PNG before claiming success (`.cursor/rules/ps4-lightshot-verify.mdc`, `.cursor/rules/ps4-ui-screenshot-validate.mdc` — positions/quantity/quality/items).
