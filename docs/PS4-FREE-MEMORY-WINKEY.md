# PS4 Arch — Free memory button, Windows key, bounded disk swap (2026-12-20)

4 GiB RAM is the limit for Battle.net + WoW. Three small tools, all idempotent:

| Piece | Where | Behaviour |
|-------|-------|-----------|
| **Free memory** tray button (id `freemem`, left of Lightshot) | `ps4-free-memory.sh` → `/usr/local/bin/ps4-free-memory` | Stops *optional* apps by exact name (`pkill -x`): Chromium/Chrome, Firefox, Spotify (+flatpak), Discord, Cursor, Steam, gnome-software, RetroArch, VLC, CurseForge, HL2. Then `sync`, drop clean page cache, compact. Extra names: `/etc/ps4-free-memory.conf`. `--dry-run` lists targets. |
| **Windows key** | `ps4-win-key.sh` → `ps4-win-key.service` (User=psxita) | Tap: minimize all normal windows + open Start menu. Tap again: close it. Win+key combos are ignored. |
| **Disk swap 2 GiB** | `create-disk-swap-ps4.sh` → `/var/lib/ps4-swap/disk-swap.img`, `ps4-disk-swap.service` | Priority **below zram** (-3 vs -2): only used once zram is full. |

Install: `sudo bash scripts/linux-postinstall/enable-free-memory-ps4.sh` (needs `xorg-xinput`; no `-Syu`).

## Never-break notes

- **Protected, never killed:** Xorg, jwm, pcmanfm, sshd, NetworkManager, bluez, audio, tray applets,
  and the entire Wine / Battle.net / WoW stack. The script only ever touches a denylist.
- **Never `pkill -f`** (matches SSH recovery shells). Never `swapoff` from the button (needs free RAM ≥ swap used).
- **Win key uses XInput2 raw events, not a `<Key>` in `.jwmrc`**: an open JWM menu holds the keyboard
  grab, so a JWM binding never sees the second press. Menu-open detection = unnamed override-redirect
  window 100–700 px wide with its top edge at y≈47 (under the 48 px tray) — re-check if tray height changes.
- **Tray button needs `jwm -restart`** (not `-reload`, which only reloads menus). Restart keeps windows.
- Boot-prep copies tray SoT files from `/ps4hdd/system/boot` each boot, so the installer patches those copies too.
- **Disk swap is capped at 2 GiB on purpose** (see `PS4-SWAP-PANIC-2026-12-15.md`): created with
  O_DIRECT 64 MiB chunks, nice/ionice idle, abort if MemAvailable < 500 MB. Root is ext2 on a loop over
  `Arch.img` (no fallocate, loop-in-UFS) — swapping onto it under extreme pressure is the riskiest
  config here; keep zram the first line of defence. Remove: `sudo bash create-disk-swap-ps4.sh remove`.

## Start-button Easter egg + order-lock watcher (2026-12-20)

- `ps4-start-easter-egg.py` polled X every 25 ms (~40% of a core, 8.6 MB RSS). Replaced by the C build
  `ps4-start-easter-egg.c` → `/usr/local/bin/ps4-start-easter-egg-c` (blocks in `XNextEvent`; 0 CPU idle,
  ~390 KB PSS / 250 KB private). Icon baked to `/usr/local/share/ps4/ps4-start-easter.bgrx`.
  The wrapper `ps4-start-easter-egg` prefers the C binary and falls back to the (now event-driven) Python.
  Install: `sudo bash scripts/linux-postinstall/install-start-easter-fast-ps4.sh`.
- `ps4-tray-order-lock.sh` `clear_dock_plugs` destroyed any named 20-64 px window near the top-left every 8 s,
  including the overlay (now skipped by title; the C build also re-creates its window if destroyed).
- **order-lock `watch` loop disabled**: it forked python3+Xlib and xwininfo every 8 s. Off switch:
  `/etc/ps4-no-order-lock-watch` (delete it to re-enable). `ps4-tray-order-lock.sh once` at JWM start still runs.
  Trade-off: nothing auto-restarts the EN/UA applet or tray clock if they crash mid-session.
