#!/bin/bash
# Roll back PS4-Linux-Pro Ubuntu/JWM UI tweaks to stock psxitarch defaults. Root only.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root (sudo -i)" >&2; exit 1; }

U="${DESKTOP_USER:-psxita}"
HOME_DIR="/home/$U"
BACKUP_DIR="${HOME_DIR}/.ps4-linux-pro-ui-backup"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || SCRIPT_DIR="${PS4_SCRIPT_DIR:-/tmp}"
STOCK_DIR="${PS4_STOCK_UI_DIR:-${SCRIPT_DIR}/assets/psxitarch-stock}"
FULL_RESTART="${FULL_RESTART:-1}"
MIN_STOCK_JWM_BYTES=5000

echo "=== rollback-psxitarch-ui-defaults-ps4 $(date) ==="

systemctl disable ps4-ubuntu-gui-install.service 2>/dev/null || true
systemctl stop ps4-ubuntu-gui-install.service 2>/dev/null || true
rm -f /var/lib/ps4-ubuntu-gui-installed /var/lib/pacman/db.lck 2>/dev/null || true

# --- JWM: pre-tweak snapshot (full-size only), else repo psxitarch-stock (not /etc/system.jwmrc) ---
restored=0
if [[ -f "$BACKUP_DIR/.jwmrc-en_US" ]]; then
  sz="$(wc -c <"$BACKUP_DIR/.jwmrc-en_US" | tr -d ' ')"
  if [[ "$sz" -ge "$MIN_STOCK_JWM_BYTES" ]]; then
    echo "restore JWM from $BACKUP_DIR"
    for f in "$BACKUP_DIR"/.jwmrc-* "$BACKUP_DIR"/.jwmrc; do
      [[ -e "$f" ]] || continue
      base="$(basename "$f")"
      cp -a "$f" "$HOME_DIR/$base"
    done
    restored=1
  fi
fi
if [[ "$restored" -eq 0 ]]; then
  if [[ -f "${STOCK_DIR}/jwmrc-en_US.xml" ]] && [[ -f "${SCRIPT_DIR}/restore-psxitarch-ui-stock-ps4.sh" ]]; then
    PS4_STOCK_UI_DIR="$STOCK_DIR" PS4_SCRIPT_DIR="$SCRIPT_DIR" FULL_RESTART=0 \
      bash "${SCRIPT_DIR}/restore-psxitarch-ui-stock-ps4.sh"
    restored=1
  else
    echo "missing stock assets — run from repo with assets/psxitarch-stock" >&2
    exit 1
  fi
fi

# --- xinitrc: backup from XFCE install path, else minimal stock ---
if [[ -f "$HOME_DIR/.xinitrc.jwm-backup" ]]; then
  cp -a "$HOME_DIR/.xinitrc.jwm-backup" "$HOME_DIR/.xinitrc"
elif [[ -f "$BACKUP_DIR/.xinitrc" ]]; then
  cp -a "$BACKUP_DIR/.xinitrc" "$HOME_DIR/.xinitrc"
else
  cat >"$HOME_DIR/.xinitrc" <<'EOF'
#!/bin/sh
exec /usr/bin/jwm
EOF
fi
chmod +x "$HOME_DIR/.xinitrc"

# --- GTK theme overrides we added (ubuntu-jwm-look / ubuntu-look-arch) ---
if [[ -f "$BACKUP_DIR/gtk-3.0-settings.ini" ]]; then
  mkdir -p "$HOME_DIR/.config/gtk-3.0"
  cp -a "$BACKUP_DIR/gtk-3.0-settings.ini" "$HOME_DIR/.config/gtk-3.0/settings.ini"
elif [[ -f "$HOME_DIR/.config/gtk-3.0/settings.ini" ]]; then
  mv -f "$HOME_DIR/.config/gtk-3.0/settings.ini" \
    "$HOME_DIR/.config/gtk-3.0/settings.ini.ps4-linux-pro.bak" 2>/dev/null || true
fi

chown -R "$U:$U" "$HOME_DIR/.jwmrc"* "$HOME_DIR/.xinitrc" "$HOME_DIR/.config" 2>/dev/null || true
chown -h "$U:$U" "$HOME_DIR/.jwmrc" 2>/dev/null || true

if ! jwm -p -f "$HOME_DIR/.jwmrc-en_US" 2>/dev/null; then
  echo "warn: jwm -p reported issues — still restarting session"
fi

if [[ "$FULL_RESTART" == "1" ]]; then
  pkill -9 -u "$U" jwm Xorg startx 2>/dev/null || true
  sleep 1
  rm -f /tmp/.X0-lock 2>/dev/null || true
  systemctl restart getty@tty1.service
fi

cat <<'EOF'

OK — psxitarch stock JWM UI (PSXITA ~7kB jwmrc, not generic system.jwmrc).
Custom wallpaper under ~/wallpapers and /usr/share/backgrounds/ubuntu are left in place (delete manually if unwanted).
Re-apply Ubuntu look: bash ubuntu-jwm-look-ps4.sh
Re-apply full stack: bash apply-psxitarch-best-practices-ps4.sh

EOF