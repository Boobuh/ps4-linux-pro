#!/usr/bin/env bash
# Install + enable ps4-x-input-watchdog (never leave KB/mouse dead on wedged X).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot

install -d /usr/local/sbin /etc/systemd/system "$HDD" /var/lib/ps4

for f in ps4-x-input-watchdog.sh; do
  src=
  for c in "$SCRIPT_DIR/$f" "$HDD/$f" /usr/local/sbin/"$f"; do
    [[ -f "$c" ]] && src=$c && break
  done
  [[ -n "$src" ]] || { echo "FAIL: missing $f" >&2; exit 1; }
  install -m755 "$src" /usr/local/sbin/"$f"
  cp -f /usr/local/sbin/"$f" "$HDD/" 2>/dev/null || true
done

for f in ps4-x-input-watchdog.service; do
  src=
  for c in "$SCRIPT_DIR/$f" "$HDD/$f" /etc/systemd/system/"$f"; do
    [[ -f "$c" ]] && src=$c && break
  done
  [[ -n "$src" ]] || { echo "FAIL: missing $f" >&2; exit 1; }
  install -m644 "$src" /etc/systemd/system/"$f"
  cp -f /etc/systemd/system/"$f" "$HDD/" 2>/dev/null || true
done

systemctl daemon-reload
systemctl enable ps4-x-input-watchdog.service
systemctl restart ps4-x-input-watchdog.service
systemctl --no-pager -l status ps4-x-input-watchdog.service | head -20
echo "OK x-input-watchdog enabled"
