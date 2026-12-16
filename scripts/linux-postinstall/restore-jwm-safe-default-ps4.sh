#!/usr/bin/env bash
# Restore the known-good JWM tray/start-menu config (safe default).
# Use when .jwmrc is truncated or the start button / tray icons disappear.
#
# Sources (first hit wins):
#   1) ~/.ps4-linux-pro-ui-safe/.jwmrc
#   2) /ps4hdd/system/boot/jwmrc-safe-default.xml
#   3) repo assets/psxitarch-safe-default/jwmrc-default.xml
#   4) /usr/local/share/ps4-linux-pro/jwmrc-safe-default.xml
#
# Usage:
#   sudo bash restore-jwm-safe-default-ps4.sh [user]
#   RESTART_JWM=0 sudo bash …   # install only, don't bounce JWM
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot
SAFE_HOME="$H/.ps4-linux-pro-ui-safe"
MIN_BYTES=10000
RESTART_JWM="${RESTART_JWM:-1}"

echo "=== restore-jwm-safe-default $(date -Is 2>/dev/null || date) ==="

is_good_jwmrc() {
  local f=$1
  [[ -f "$f" ]] || return 1
  local sz
  sz=$(wc -c <"$f" | tr -d ' ')
  [[ "$sz" -ge "$MIN_BYTES" ]] || return 1
  grep -q '</Tray>' "$f" || return 1
  grep -q '</JWM>' "$f" || return 1
  grep -q 'psxita-tray\|TrayButton' "$f" || return 1
  return 0
}

pick_source() {
  local c
  for c in \
    "$SAFE_HOME/.jwmrc" \
    "$HDD/jwmrc-safe-default.xml" \
    "${SCRIPT_DIR}/assets/psxitarch-safe-default/jwmrc-default.xml" \
    /usr/local/share/ps4-linux-pro/jwmrc-safe-default.xml
  do
    if is_good_jwmrc "$c"; then
      echo "$c"
      return 0
    fi
  done
  return 1
}

SRC=$(pick_source) || {
  echo "ERROR: no valid safe-default jwmrc found (need ≥${MIN_BYTES}B, </Tray>, </JWM>)" >&2
  exit 1
}
echo "source: $SRC ($(wc -c <"$SRC" | tr -d ' ') bytes)"

# Backup whatever is broken/current
stamp=$(date +%Y%m%d%H%M%S)
mkdir -p "$SAFE_HOME"
for f in "$H/.jwmrc" "$H"/.jwmrc-*; do
  [[ -f "$f" ]] || continue
  base=$(basename "$f")
  # skip our own safe copies and prior .bak-*
  case "$base" in
    *.bak-*|*.broken*) continue ;;
  esac
  if ! is_good_jwmrc "$f"; then
    cp -a "$f" "$f.broken-$stamp" 2>/dev/null || true
  else
    cp -a "$f" "$f.bak-before-safe-$stamp" 2>/dev/null || true
  fi
done

# Install canonical copies (skip no-op when SRC is already the snapshot)
install -d /usr/local/share/ps4-linux-pro /usr/local/sbin
install -m644 "$SRC" /usr/local/share/ps4-linux-pro/jwmrc-safe-default.xml
safe_cp() {
  local src=$1 dst=$2
  [[ -f "$src" ]] || return 0
  if [[ "$(readlink -f "$src" 2>/dev/null || echo "$src")" == "$(readlink -f "$dst" 2>/dev/null || echo "$dst")" ]]; then
    return 0
  fi
  cp -a "$src" "$dst"
}
safe_cp "$SRC" "$SAFE_HOME/.jwmrc"
safe_cp "$SRC" "$SAFE_HOME/.jwmrc-en_US"
safe_cp "$SRC" "$HDD/jwmrc-safe-default.xml" 2>/dev/null || true
safe_cp "$SRC" "$HDD/jwmrc-psxita-live.xml" 2>/dev/null || true
safe_cp "$SRC" "$HDD/jwmrc-en_US.xml" 2>/dev/null || true

# Live user configs
cp -a "$SRC" "$H/.jwmrc"
# Locale variants used by lang-config / layout helpers
for loc in en_US uk_UA de_DE es_ES fr_FR it_IT; do
  if [[ -e "$H/.jwmrc-$loc" ]] || [[ "$loc" == en_US || "$loc" == uk_UA ]]; then
    cp -a "$SRC" "$H/.jwmrc-$loc"
  fi
done
chown -R "$U:$U" "$H/.jwmrc" "$H"/.jwmrc-* "$SAFE_HOME" 2>/dev/null || true
chown -h "$U:$U" "$H/.jwmrc" 2>/dev/null || true

# Self-install restore helper
install -m755 "$0" /usr/local/sbin/restore-jwm-safe-default-ps4.sh
cp -f "$0" "$HDD/restore-jwm-safe-default-ps4.sh" 2>/dev/null || true

# Reinstall tray/KB helpers from repo or HDD so restore brings binaries too
HELPER_DIR=""
for d in \
  /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall \
  "$SCRIPT_DIR" \
  "$HDD"
do
  [[ -f "$d/ps4-tray-order-lock.sh" ]] && HELPER_DIR=$d && break
done
if [[ -n "$HELPER_DIR" ]]; then
  echo "helpers from: $HELPER_DIR"
  [[ -f "$HELPER_DIR/ps4-kb-layout.sh" ]] && install -m755 "$HELPER_DIR/ps4-kb-layout.sh" /usr/local/bin/ps4-kb-layout.sh
  [[ -f "$HELPER_DIR/ps4-kb-tray-applet.py" ]] && install -m755 "$HELPER_DIR/ps4-kb-tray-applet.py" /usr/local/bin/ps4-kb-tray-applet.py
  [[ -f "$HELPER_DIR/ps4-lightshot-tray-applet.py" ]] && install -m755 "$HELPER_DIR/ps4-lightshot-tray-applet.py" /usr/local/bin/ps4-lightshot-tray-applet.py
  [[ -f "$HELPER_DIR/ps4-tray-order-lock.sh" ]] && install -m755 "$HELPER_DIR/ps4-tray-order-lock.sh" /usr/local/sbin/ps4-tray-order-lock.sh
  [[ -f "$HELPER_DIR/ps4-blueman-backend.sh" ]] && install -m755 "$HELPER_DIR/ps4-blueman-backend.sh" /usr/local/sbin/ps4-blueman-backend.sh
fi

# Validate
if command -v jwm >/dev/null 2>&1; then
  if ! jwm -p -f "$H/.jwmrc" >/tmp/jwm-safe-parse.log 2>&1; then
    echo "warn: jwm -p reported issues (see /tmp/jwm-safe-parse.log)" >&2
    head -20 /tmp/jwm-safe-parse.log >&2 || true
  else
    echo "jwm -p: OK"
  fi
fi

if [[ "$RESTART_JWM" == "1" ]]; then
  if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
    echo "restarting JWM…"
    runuser -u "$U" -- env DISPLAY="${DISPLAY:-:0}" HOME="$H" \
      XAUTHORITY="${H}/.Xauthority" jwm -restart 2>/dev/null || true
    sleep 1
    # Fallback hard relaunch if tray still missing
    if ! pgrep -u "$U" -x jwm >/dev/null 2>&1; then
      runuser -u "$U" -- env DISPLAY="${DISPLAY:-:0}" HOME="$H" USER="$U" \
        XDG_RUNTIME_DIR="/run/user/$(id -u "$U")" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$U")/bus" \
        XDG_CURRENT_DESKTOP=LXDE jwm >/tmp/jwm-session.log 2>&1 &
    fi
  fi
  # After JWM is up, ensure tray order lock + KB applet are running
  runuser -u "$U" -- env DISPLAY="${DISPLAY:-:0}" HOME="$H" \
    XAUTHORITY="${H}/.Xauthority" \
    XDG_RUNTIME_DIR="/run/user/$(id -u "$U")" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$U")/bus" \
    bash -c 'pkill -f ps4-tray-order-lock 2>/dev/null || true; sleep 0.3;
      nohup /usr/local/sbin/ps4-tray-order-lock.sh >/tmp/ps4-tray-order-lock.log 2>&1 &
      pgrep -f ps4-kb-tray-applet >/dev/null || nohup /usr/local/bin/ps4-kb-tray-applet.py >/dev/null 2>&1 &
      /usr/local/bin/ps4-kb-layout.sh apply-default >/dev/null 2>&1 || true' || true
fi

cat <<EOF
OK — safe-default JWM restored for $U
  live:   $H/.jwmrc
  snapshot: $SAFE_HOME/.jwmrc
  hdd:    $HDD/jwmrc-safe-default.xml
Re-run anytime: sudo restore-jwm-safe-default-ps4.sh
Re-snapshot:    sudo snapshot-jwm-tray-safe-ps4.sh
EOF
