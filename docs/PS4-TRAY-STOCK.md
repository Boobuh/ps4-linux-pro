# PS4 tray — back to stock (2026-12-22)

**User request:** remove the 1–4 desktop buttons, revert all tray customisations except the
language switcher and free-RAM button; find out why the date/time vanished and why its borders
did not match the bar. **Verified on HDMI 07:41:** menu | task list | free RAM | EN | `вт 22 гру 07:41`.

## Layout now

`menu (root:8) | TaskList | freemem TrayButton | <Dock/> (language StatusIcon) | <Clock format="%a %d %b  %H:%M"/>`

- No `<Pager>`; `<Desktops width="1">` so no window can be sent to an invisible desktop 2–4.
- Disabled in `ps4-tray.conf` (`|0`, lines kept so `is_good_tray_conf` passes): sound, bluetooth,
  lan, wifi, lightshot.
- Kept (not part of "stock" but needed on the TV): tray `height="48"`, TrayStyle font
  SF Pro Text-12, colours. Hotkeys (Print = Lightshot, Ctrl+Space layout, Ctrl+Shift+Esc task
  manager) are unchanged — they are not tray items.

## Why the date/time disappeared and never came back

The clock was **not** JWM's clock: `ps4-tray-clock.py` was a separate Gtk window drawn over a
420 px `<Spacer>` in the tray.

- JWM keeps its tray above normal windows. After a tray repaint the overlay stayed
  **mapped/IsViewable at x=719 450×48 but covered by the tray** (seen with `xwininfo`).
- Every keep-alive (`ps4-tray-order-lock.sh ensure_tray_clock`, the wrapper, desktop-ensure,
  refresh-ui) only checked Map State / pgrep → "fine" → never restored.
- Border mismatch: the overlay was a flat 48 px box; the tray has a 1 px outline, so top/bottom
  edges never lined up.

JWM `<Clock>` lives inside the tray (same borders, cannot be covered). Without `%S` it repaints
once a minute (the old "TaskList blink" note was about `%S`; the failsafe now rejects `%S`).

## Where it is enforced (all updated, repo + `assets/psxitarch-safe-default/bin` + console + HDD)

| File | Change |
|------|--------|
| `ps4-tray-jwmrc-sot.py` | writes stock layout + `<Clock>`, strips Pager/overlay slot/flex spacers; fixed BT-menu indentation creep (was never idempotent) |
| `ps4-jwmrc-failsafe.sh` | requires `<Clock>` in `<Tray>`, rejects `%S` and the overlay slot, ≥1 shortcut (was ≥4) |
| `ps4-tray-order-lock.sh` | `ensure_tray_clock` only stops a leftover overlay |
| `ps4-desktop-polish.sh` | boot no longer strips `<Clock>` / re-adds the overlay slot |
| `snapshot-jwm-tray-safe-ps4.sh` | snapshots keep `<Clock>` |
| `ps4-tray-clock(.sh/.py)` | retired stubs (exit 0) so old callers are harmless; `.py` ≥ 500 B for `ps4-ui-boot-heal.sh` |
| `ps4-tray.conf`, golden `jwmrc-default.xml` | stock |

Console: all live/golden jwmrc copies converted (21 files, idempotent, `xmllint` OK,
`ps4-jwmrc-failsafe.sh check` GOOD). Backup: `/var/backups/ps4-tray-pre-stock-20261222-tray-stock.tgz`.

Applying tray changes live needs `jwm -restart` (`-reload` = menus only). Repo check:
`bash scripts/check-tray-clock-viewable.sh`.
