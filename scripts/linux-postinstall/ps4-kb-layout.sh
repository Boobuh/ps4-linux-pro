#!/usr/bin/env bash
# PS4 keyboard layout: English US (default) or Ukrainian only.
# Usage: ps4-kb-layout.sh us|ua|toggle|status|apply-default
#         + quiet aliases (us-quiet|ua-quiet|toggle-quiet) — same path, no JWM touch.
#
# NEVER jwm -reload/-restart here. TrayButton cannot refresh one icon; a full
# tray reload flashes Start/tray. Live EN/UA glyph = ps4-kb-tray StatusIcon.
set -eu

U="${SUDO_USER:-psxita}"
H=$(getent passwd "$U" 2>/dev/null | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
ICONDIR="$H/.icons/jwm"
uid=$(id -u "$U" 2>/dev/null || echo 1000)
STATE=/run/user/$uid/ps4-kb-layout
STAMP=/run/user/$uid/ps4-kb-layout.stamp
mkdir -p "$(dirname "$STATE")" 2>/dev/null || true
# Root may not write /run/user/1000 — fall back
if [[ "$(id -u)" -eq 0 ]]; then
  STATE=/var/tmp/ps4-kb-layout
  STAMP=/var/tmp/ps4-kb-layout.stamp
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
  # Files used by StatusIcon applet + any leftover TrayButton SoT
  cp -f "$src" "$ICONDIR/ps4-kb-tray.png"
  cp -f "$src" "$ICONDIR/ps4-lang-tray.png"
  chown "$U:$U" "$ICONDIR/ps4-kb-tray.png" "$ICONDIR/ps4-lang-tray.png" 2>/dev/null || true
  # Wake applet poll without touching JWM
  printf '%s %s\n' "$label" "$(date +%s)" >"$STAMP" 2>/dev/null || true
}

ensure_kb_tray() {
  # Best-effort: live glyph process (no-op if already running)
  [[ -x /usr/local/bin/ps4-kb-tray ]] || return 0
  if command -v runuser >/dev/null && [[ "$(id -u)" -eq 0 ]]; then
    runuser -u "$U" -- env DISPLAY=:0 HOME="$H" ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
      XDG_RUNTIME_DIR=/run/user/$uid \
      /usr/local/bin/ps4-kb-tray >/dev/null 2>&1 &
  else
    env DISPLAY=:0 HOME="$H" ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
      XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}" \
      /usr/local/bin/ps4-kb-tray >/dev/null 2>&1 &
  fi
}

cmd_set() {
  local lay=$1
  local quiet=${2:-0}
  case "$lay" in
    us|US|en|EN) lay=us; label=EN ;;
    ua|UA|uk|UK) lay=ua; label=UA ;;
    *) echo "usage: $0 us|ua|toggle|status|apply-default" >&2; return 2 ;;
  esac
  setxkbmap -layout "$lay" -option '' 2>/dev/null || setxkbmap -layout "$lay" 2>/dev/null || true
  echo "$lay" >"$STATE" 2>/dev/null || true
  set_tray_icon "$label"
  ensure_kb_tray
  [[ "$quiet" == 1 ]] || echo "OK — keyboard $label ($lay)"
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
  local quiet=${1:-0}
  local cur
  cur=$(cmd_status)
  if [[ "$cur" == "ua" ]]; then
    cmd_set us "$quiet"
  else
    cmd_set ua "$quiet"
  fi
}

case "${1:-}" in
  us|US|en|EN) cmd_set us 0 ;;
  ua|UA|uk|UK) cmd_set ua 0 ;;
  us-quiet|en-quiet) cmd_set us 1 ;;
  ua-quiet|uk-quiet) cmd_set ua 1 ;;
  toggle|cycle) cmd_toggle 0 ;;
  toggle-quiet|cycle-quiet) cmd_toggle 1 ;;
  status) cmd_status ;;
  apply-default)
    setxkbmap -layout us,ua -option grp:alt_shift_toggle,grp_led:scroll 2>/dev/null || setxkbmap -layout us 2>/dev/null || true
    echo us >"$STATE" 2>/dev/null || true
    set_tray_icon EN
    ensure_kb_tray
    echo "OK — default US (Alt+Shift still toggles us↔ua)"
    ;;
  *)
    echo "usage: $0 us|ua|toggle|status|apply-default [|-quiet]" >&2
    exit 2
    ;;
esac
exit 0
