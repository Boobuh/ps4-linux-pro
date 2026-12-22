#!/usr/bin/env bash
# RETIRED 2026-12-22 — the tray uses JWM's own <Clock> again (stock psxitarch tray).
#
# Why the overlay clock was dropped:
#   - It was a separate Gtk window placed over a mid-tray Spacer. JWM keeps its tray
#     above normal windows, so after a tray repaint the clock stayed "mapped" but was
#     hidden UNDER the tray. The keep-alive only checked Map State → never restored.
#   - Its flat 48 px box never matched the tray's 1 px outline (top/bottom borders off).
#
# Many boot/heal scripts still call /usr/local/bin/ps4-tray-clock; this stub makes those
# calls harmless: stop any leftover overlay and exit 0.
pkill -u "$(id -u)" -f 'python3? .*ps4-tray-clock\.py' 2>/dev/null || true
rm -f "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ps4-tray-clock.lock" 2>/dev/null || true
exit 0
