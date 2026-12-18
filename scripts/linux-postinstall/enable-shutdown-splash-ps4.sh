#!/usr/bin/env bash
# PS4_SUDO_ELEVATE
# Install shutdown splash wrapper + wire Start menu Exit items.
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
set -euo pipefail

REPO="${PS4_LINUX_PRO_REPO:-/home/psxita/dev/ps4-linux-pro}"
SRC="$REPO/scripts/linux-postinstall/ps4-shutdown-with-splash.sh"
USER_NAME="${1:-psxita}"
HOME_DIR=$(getent passwd "$USER_NAME" | cut -d: -f6)
[[ -n "$HOME_DIR" && -d "$HOME_DIR" ]] || HOME_DIR="/home/$USER_NAME"

if [[ ! -r "$SRC" ]]; then
  # Fallback: same directory as this enable script when run from a copy
  SRC="$(cd "$(dirname "$0")" && pwd)/ps4-shutdown-with-splash.sh"
fi
[[ -r "$SRC" ]] || { echo "missing ps4-shutdown-with-splash.sh" >&2; exit 1; }

install -m 0755 "$SRC" /usr/local/sbin/ps4-shutdown-with-splash.sh
mkdir -p /ps4hdd/system/boot /usr/local/share/ps4-linux-pro 2>/dev/null || true
cp -f /usr/local/sbin/ps4-shutdown-with-splash.sh /ps4hdd/system/boot/ps4-shutdown-with-splash.sh 2>/dev/null || true
chmod 0755 /ps4hdd/system/boot/ps4-shutdown-with-splash.sh 2>/dev/null || true

patch_jwmrc() {
  local f="$1"
  [[ -f "$f" ]] || return 0
  python3 - "$f" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8", errors="replace")
orig = t
t = t.replace("sudo reboot", "/usr/local/sbin/ps4-shutdown-with-splash.sh reboot")
t = t.replace("sudo poweroff", "/usr/local/sbin/ps4-shutdown-with-splash.sh poweroff")
# NEVER-AGAIN: live menus kept "Return to ORBIS OS" after SoT renamed to Reboot
for old in (
    'label="Return to ORBIS OS"',
    "label='Return to ORBIS OS'",
    'label="Return to ORBIS"',
    "label='Return to ORBIS'",
    'label="Return to Orbis OS"',
    'label="Return to Orbis"',
):
    t = t.replace(old, 'label="Reboot"')
if t != orig:
    p.write_text(t, encoding="utf-8")
    print("patched", p)
else:
    print("ok", p)
PY
}

for f in "$HOME_DIR/.jwmrc" "$HOME_DIR"/.jwmrc-en_US "$HOME_DIR"/.jwmrc-uk_UA \
         "$HOME_DIR"/.jwmrc-de_DE "$HOME_DIR"/.jwmrc-es_ES "$HOME_DIR"/.jwmrc-fr_FR "$HOME_DIR"/.jwmrc-it_IT \
         "$HOME_DIR/.config/ps4-linux-safe/.jwmrc" \
         /ps4hdd/system/boot/jwmrc-safe-default.xml \
         /usr/local/share/ps4-linux-pro/jwmrc-safe-default.xml; do
  patch_jwmrc "$f"
done

# Soft reload menu if X session is up (no jwm -restart)
if pgrep -x jwm >/dev/null 2>&1; then
  if [[ -n "${DISPLAY:-}" ]] || [[ -S /tmp/.X11-unix/X0 ]]; then
    sudo -u "$USER_NAME" env DISPLAY="${DISPLAY:-:0}" \
      XAUTHORITY="${XAUTHORITY:-$HOME_DIR/.Xauthority}" HOME="$HOME_DIR" \
      jwm -reload 2>/dev/null || true
    sleep 0.4
    if ! pgrep -x jwm >/dev/null 2>&1; then
      echo "WARN: jwm died after reload — relaunching"
      sudo -u "$USER_NAME" env DISPLAY="${DISPLAY:-:0}" \
        XAUTHORITY="${XAUTHORITY:-$HOME_DIR/.Xauthority}" HOME="$HOME_DIR" \
        jwm >/dev/null 2>&1 &
    fi
  fi
fi

echo "OK: /usr/local/sbin/ps4-shutdown-with-splash.sh installed; Start Exit uses splash then reboot/poweroff"
