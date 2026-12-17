# PS4 Baikal Pro — WORKS / BREAKS (live scoreboard)

**Hardware:** Baikal Pro (`DG1307SML87IB`), neocine `5.4.247`.  
**Last proven:** 2026-12-17 — kernel `5.4.247-neocine-1.1-mts` with `ps4_gbe` → **`eth0` UP `10.0.1.7`**; `/ps4hdd` remounted full RW (`PS4HDD_RW_OK`). Prior: Arch Wi‑Fi SSH, Lightshot, desktop/start menu; Bravia no-signal still needs physical HDMI unplug.

**2026-12-16 21:29 (user-confirmed TV picture):** After a Bravia switch + TV reboot the TV stayed black with `edid_bytes=0`. Recovered by a 1920x1080 → 1280x720 → 1920x1080 `xrandr` mode bounce (after one HPD cycle and a `force=on` 3s test had not helped). The 720p step logged `clock recovery failed` at 21:28:51–54 and the link then came back `Good`. Guard `ps4-hdmi-guard` is **stopped + masked** (`/etc/systemd/system/ps4-hdmi-guard.service` → `/dev/null`); watchdog no longer starts it. HDMI connect/disconnect now logged to `/var/log/ps4-hdmi-events.log`. Open: Battle.net window had unpainted strips and tray order looked different after recovery (not yet fixed). **Space+Enter** (either order, no key grab) runs that same one-shot bounce via `ps4-hdmi-space-enter.service` (2026-12-16 21:39). Ctrl+Space remains the layout toggle.

Authority for boot order/cmdline: `docs/PS4-AGENT-NEVER-BREAK.md` + `downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER`.

---

## WORKS (keep forever)

| What | Evidence / how |
|------|----------------|
| HDMI desktop (X + jwm) | Lightshot; root `/usr/lib/Xorg :0 vt1` + `jwm` as `psxita` via `ps4-desktop-launch.sh` |
| Continuous desktop restore | `ps4-desktop-ensure.timer` `OnUnitInactiveSec=45s` + getty `Restart=no`/`TTYVTDisallocate=no`; soft-hold tty1/2/3 while X up (2026-12-17 — fixes mid-session VT_ACTIVATE death with no relaunch) |
| PSXITA wallpaper + Desktop icons | `wallpsxita.png` via pcmanfm; **never** force `ubuntu.png`; `ensure_desktop_icons` re-trusts `~/Desktop/*.desktop` after X relaunch (2026-12-16) |
| Arch/PS4 logo wallpapers (optional) | `~/.icons/jwm/wall-ps4-arch-{blue,purple,gold,red}.png` + `/usr/share/backgrounds/ps4-arch/` (spinner-free; 2026-12-16) |
| USB combo dock KB/mouse (`0513:0318`) | Physical input after clean Boot; X holds `/dev/input/event3`+`event4` |
| Keyboard layout US + UA | `setxkbmap us,ua` / `40-ps4-hid-combo.conf`; Alt+Shift toggles |
| Ignore Consumer Control / System Control as extra pointers | `MatchProduct` `Option Ignore` in `40-ps4-hid-combo.conf` |
| Seat0 for X | Recovery `getty@tty2`/`tty3` **stopped + disabled** before desktop |
| Bluetooth daemon + white tray button | `bluetooth.service` + `ps4-blueman-backend.sh` + JWM `TrayButton` → `ps4-bluetooth-gui` |
| GoldHEN FTP on Orbis | `10.0.1.7:2121` (IP can move); push scripts to `/data/linux/boot/` |
| Arch SSH after Boot | Wi‑Fi `psxita@10.0.1.11` and/or LAN `psxita@10.0.1.7` (`eth0`) when up |
| Built-in Baikal LAN (`ps4_gbe`) | Kernel **`5.4.247-neocine-1.1-mts`** binds `104d:90d8` → `eth0`; NM `ps4-ethernet`; proven 2026-12-17 |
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
| Never `jwm -restart` from enable-align | That exited jwm with no respawn → Start+tray gone; enable script is USR1-only; Lightshot gate rule added (2026-12-16) |
| HDMI DPMS stay-on (safe) | `ps4-display-stay-on.service` — keeps DPMS off; never `xrandr --off` (2026-12-16) |
| HDMI Bravia soft-first heal | `ps4-hdmi-bravia-heal.service` — soft unblank on Monitor Off/Bad; rare HPD (≥90s); old 10Hz guard stays masked (2026-12-16) |
| Boot display: two products | `BootDisplayMode` + `ps4-boot-display.sh` — **HdmiLogs** vs **Animation** isolated (cmdline/UI/init); anim tuning stays in splash only (2026-12-16) |
| Anim smoothness | GIF = Mac source only; boot paints **fbraw**. Animator is a **bg worker** (high ionice/nice); preload is **async** so spinner never stalls on “waiting for disk…”. Never paint from `/ps4hdd` mid-spin (2026-12-17) |
| Anim ≠ logs on HDMI | `ps4-hush-console.sh printk` must **not** mean logs (that rebound vtcon mid-anim). Anim = printk 0 + vtcon unbound; logs product gets full-width `stty cols 240` (2026-12-17) |
| Boot logs readability | Match **Nazky stock**: logs mode = `printk 8` + keep console visible + Nazky `>>>` einfo (not our old printk 0). Plus geom/wrap/colors + dmesg replay after fbcon. How-to: [`PS4-BOOT-LOGS.md`](PS4-BOOT-LOGS.md) (2026-12-17) |
| Tray KB switcher EN/UA | JWM icon-only **48×48** bold white EN/UA (no keyboard glyph); menu English US + Ukrainian only (2026-12-16) |
| Tray LAN (wired) icon | White RJ45 art; **TrayButton shortcut** (instant) → nm-connection-editor; SoT order …\|lan\|wifi\|… (2026-12-17) |
| Tray icons = shortcuts | Locked tray is JWM `TrayButton` + `ps4-tray-shortcut.sh` — not Dock StatusIcon processes; no multi-attempt embed (2026-12-17) |
| Correct time + seconds | `Europe/Kyiv` + `systemd-timesyncd` (pool.ntp.org / Cloudflare); JWM clock `%H:%M:%S` (2026-12-16) |
| Fast desktop-prep (stamp-skip) | `ps4-boot-opt.sh` + `run_once` enables; early X/jwm launch; `ntpdate` **masked**, `NetworkManager-wait-online` **disabled**; stamps under `/ps4hdd/system/boot/ps4-enable-stamps/` (2026-12-16) |
| Wine runners on disk | `~/Games/runners/wine-11.23-staging-amd64` + Wine-GE tree present (install path for Windows apps) |
| **Battle.net launcher under Wine** | 2026-12-17 Lightshot: full UI (WoW Forever / Play / friends). Needs `wine explorer /desktop=BattleNet,…`, `ps4-run-heavy` **nice/ionice fallback** (user systemd scope fails), soft-GL (`GALLIUM_DRIVER=llvmpipe`). Cold start can look blank ~30–60s while CEF GPU process AVs then falls back |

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
| Soft `systemctl reboot` when rootfs/`reboot.target` I/O-broken | Access denied / unit error — need power-hold to Orbis |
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
| **Native WoW / Battle.net on Linux** | No official Linux client; Wine path only |
| Battle.net without Wine virtual desktop | Window stays **IsUnMapped** / 113×2 — looks like “not opening” on JWM (fixed via `explorer /desktop=BattleNet`) |
| Battle.net Agent hammering rootfs | 2026-12-16 21:47: `EXT4-fs error (loop0)` + UFS inode read fail while Agent/explorer wrote heavily — stop Wine if rootfs goes EIO |
| Bravia Sync auto-heal without CEC | No `cec` module on disk and no `/dev/cec`. HPD stays `connected` across a PS5 input switch (watcher 21:32–21:33, no kernel event). DDC on `i2c-1` (connector `ddc`) address `0x50` returns ENXIO — the TV does not answer EDID. ELD stays `monitor_present=1` with empty name / id 0 (2026-12-16) |

---

## Notes

- Kernel USB driver name is still `xhci_aeolia` on **Baikal Pro** (southbridge xHCI). Hardware is Baikal; do not “fix” by chasing a different driver name.
- **LAN:** `neocine-1.1-mts` provides `eth0` via `ps4_gbe`. Dual-net prefers cable when present; failsafe skips live `nmcli` when already online (SSH-safe). Stock (non-mts) neocine still has no copper driver.
- After USB host death: software reboot often fails → **power-hold ~15s → Orbis → Boot**.
- After Bravia Sync / TV input no-signal with `clock recovery failed`: **unplug HDMI ~5s** (or power-cycle TV). Do not re-enable auto HPD guard until a non-looping design exists.
- Verify UI with Lightshot + read the PNG before claiming success (`.cursor/rules/ps4-lightshot-verify.mdc`, `.cursor/rules/ps4-ui-screenshot-validate.mdc` — positions/quantity/quality/items).
