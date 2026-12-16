#!/bin/bash
# Restore psxita's original psxitarch JWM (~7kB menu, cyan tray, pcmanfm desktop). Root only.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root (sudo -i)" >&2; exit 1; }

U="${DESKTOP_USER:-psxita}"
HOME_DIR="/home/$U"
SCRIPT_DIR="${PS4_SCRIPT_DIR:-}"
if [[ -z "$SCRIPT_DIR" ]]; then
  _self="${BASH_SOURCE[0]:-$0}"
  SCRIPT_DIR="$(cd "$(dirname "$_self")" && pwd)" 2>/dev/null || SCRIPT_DIR=/tmp
fi
STOCK="${PS4_STOCK_UI_DIR:-${SCRIPT_DIR}/assets/psxitarch-stock}"
FULL_RESTART="${FULL_RESTART:-1}"

echo "=== restore-psxitarch-ui-stock-ps4 $(date) ==="

if [[ ! -f "${STOCK}/jwmrc-en_US.xml" ]]; then
  echo "missing stock assets in $STOCK (jwmrc-en_US.xml)" >&2
  exit 1
fi

systemctl disable ps4-ubuntu-gui-install.service 2>/dev/null || true
systemctl stop ps4-ubuntu-gui-install.service 2>/dev/null || true

cp -a "${STOCK}/jwmrc-en_US.xml" "$HOME_DIR/.jwmrc-en_US"
cp -a "${STOCK}/jwmrc-en_US.xml" "$HOME_DIR/.jwmrc"
for loc in de_DE es_ES fr_FR it_IT; do
  src="${STOCK}/jwmrc-${loc}.xml"
  [[ -f "$src" ]] && cp -a "$src" "$HOME_DIR/.jwmrc-${loc}" || cp -a "${STOCK}/jwmrc-en_US.xml" "$HOME_DIR/.jwmrc-${loc}"
done

locale_lang="en_US"
if [[ -r /etc/locale.conf ]]; then
  locale_lang="$(awk -F= '/^LANG=/{print $2}' /etc/locale.conf 2>/dev/null | tr -d '"' | cut -d. -f1 | tr '-' '_')" || true
fi
locale_lang="${locale_lang:-en_US}"
if [[ -f "$HOME_DIR/.jwmrc-${locale_lang}" ]]; then
  ln -sf "$HOME_DIR/.jwmrc-${locale_lang}" "$HOME_DIR/.jwmrc"
else
  ln -sf "$HOME_DIR/.jwmrc-en_US" "$HOME_DIR/.jwmrc"
fi

if [[ -f "${STOCK}/xinitrc" ]]; then
  cp -a "${STOCK}/xinitrc" "$HOME_DIR/.xinitrc"
else
  printf '%s\n' 'exec /usr/bin/jwm' >"$HOME_DIR/.xinitrc"
fi
chmod +x "$HOME_DIR/.xinitrc"

if [[ -f "$HOME_DIR/.config/gtk-3.0/settings.ini" ]]; then
  mv -f "$HOME_DIR/.config/gtk-3.0/settings.ini" \
    "$HOME_DIR/.config/gtk-3.0/settings.ini.ps4-linux-pro.bak" 2>/dev/null || true
fi

chown -R "$U:$U" "$HOME_DIR/.jwmrc"* "$HOME_DIR/.xinitrc" 2>/dev/null || true
chown -h "$U:$U" "$HOME_DIR/.jwmrc" 2>/dev/null || true

jwm -p -f "$HOME_DIR/.jwmrc-en_US" 2>&1 || true

if [[ "$FULL_RESTART" == "1" ]]; then
  pkill -9 -u "$U" jwm Xorg startx 2>/dev/null || true
  sleep 1
  rm -f /tmp/.X0-lock 2>/dev/null || true
  systemctl restart getty@tty1.service
fi

echo "OK — psxitarch stock UI (PSXITA menu, tray, StartupCommand). Assets from repo psxitarch-stock."