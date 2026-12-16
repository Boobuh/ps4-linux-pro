#!/usr/bin/env bash
# PS4 keyboard layout: English US (default) or Ukrainian only.
# Usage: ps4-kb-layout.sh us|ua|toggle|status|apply-default
# Tray uses same-size EN/UA text icons (no TrayButton label — that oversized the cell).
set -eu

U="${SUDO_USER:-psxita}"
H=$(getent passwd "$U" 2>/dev/null | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
JWMRC="$H/.jwmrc"
ICONDIR="$H/.icons/jwm"
STATE=/run/user/$(id -u "$U" 2>/dev/null || echo 1000)/ps4-kb-layout
mkdir -p "$(dirname "$STATE")" 2>/dev/null || true
# Root may not write /run/user/1000 — fall back
if [[ "$(id -u)" -eq 0 ]]; then
  STATE=/var/tmp/ps4-kb-layout
fi

export DISPLAY="${DISPLAY:-:0}"
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in "$H/.Xauthority" /root/.Xauthority; do
    [[ -f "$a" ]] && export XAUTHORITY="$a" && break
  done
fi

set_tray_icon() {
  local label=$1  # EN|UA
  local src="$ICONDIR/ps4-kb-tray-${label,,}.png"
  [[ -f "$src" ]] || src="/usr/local/share/icons/ps4-kb-tray-${label,,}.png"
  [[ -f "$src" ]] || return 0
  mkdir -p "$ICONDIR"
  cp -f "$src" "$ICONDIR/ps4-kb-tray.png"
  chown "$U:$U" "$ICONDIR/ps4-kb-tray.png" 2>/dev/null || true
  if [[ -f "$JWMRC" ]] && grep -q 'PS4-KB-BEGIN' "$JWMRC" 2>/dev/null; then
    # Icon only — never add label= (JWM pads labeled buttons and they look huge)
    sed -i 's|<!-- PS4-KB-BEGIN -->.*<!-- PS4-KB-END -->|<!-- PS4-KB-BEGIN --><TrayButton icon="ps4-kb-tray.png" popup="Language">root:9</TrayButton><!-- PS4-KB-END -->|' "$JWMRC" 2>/dev/null || true
  fi
}

jwm_soft_restart() {
  [[ -f "$JWMRC" ]] || return 0
  pgrep -u "$U" -x jwm >/dev/null 2>&1 || return 0
  if command -v runuser >/dev/null && [[ "$(id -u)" -eq 0 ]]; then
    runuser -u "$U" -- env DISPLAY=:0 HOME="$H" ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
      jwm -restart >/dev/null 2>&1 || true
  else
    jwm -restart >/dev/null 2>&1 || true
  fi
}

cmd_set() {
  local lay=$1
  case "$lay" in
    us|US|en|EN) lay=us; label=EN ;;
    ua|UA|uk|UK) lay=ua; label=UA ;;
    *) echo "usage: $0 us|ua|toggle|status|apply-default" >&2; return 2 ;;
  esac
  setxkbmap -layout "$lay" -option '' 2>/dev/null || setxkbmap -layout "$lay" 2>/dev/null || true
  echo "$lay" >"$STATE" 2>/dev/null || true
  set_tray_icon "$label"
  jwm_soft_restart
  echo "OK — keyboard $label ($lay)"
}

cmd_status() {
  local cur
  cur=$(setxkbmap -query 2>/dev/null | awk '/^layout:/{print $2; exit}')
  cur=${cur%%,*}
  case "$cur" in
    ua*) echo ua ;;
    *) echo us ;;
  esac
}

cmd_toggle() {
  local cur
  cur=$(cmd_status)
  if [[ "$cur" == "ua" ]]; then
    cmd_set us
  else
    cmd_set ua
  fi
}

case "${1:-}" in
  us|US|en|EN) cmd_set us ;;
  ua|UA|uk|UK) cmd_set ua ;;
  toggle) cmd_toggle ;;
  status) cmd_status ;;
  apply-default)
    setxkbmap -layout us,ua -option grp:alt_shift_toggle,grp_led:scroll 2>/dev/null || setxkbmap -layout us 2>/dev/null || true
    echo us >"$STATE" 2>/dev/null || true
    set_tray_icon EN
    echo "OK — default US (Alt+Shift still toggles us↔ua)"
    ;;
  *)
    echo "usage: $0 us|ua|toggle|status|apply-default" >&2
    exit 2
    ;;
esac
exit 0
