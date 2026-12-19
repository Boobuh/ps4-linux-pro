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

# Self-install restore helper (skip no-op when already the live path)
if [[ "$(readlink -f "$0" 2>/dev/null || echo "$0")" != "$(readlink -f /usr/local/sbin/restore-jwm-safe-default-ps4.sh 2>/dev/null || echo /usr/local/sbin/restore-jwm-safe-default-ps4.sh)" ]]; then
  install -m755 "$0" /usr/local/sbin/restore-jwm-safe-default-ps4.sh
fi
cp -f "$0" "$HDD/restore-jwm-safe-default-ps4.sh" 2>/dev/null || true

# Reinstall tray/KB/clock/egg helpers — prefer golden snapshot bin, then repo/HDD
HELPER_DIR=""
for d in \
  "$SAFE_HOME/bin" \
  /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall \
  "$SCRIPT_DIR" \
  "$HDD"
do
  [[ -f "$d/ps4-tray-order-lock.sh" || -f "$d/ps4-tray-clock.py" ]] && HELPER_DIR=$d && break
done
if [[ -n "$HELPER_DIR" ]]; then
  echo "helpers from: $HELPER_DIR"
  [[ -f "$HELPER_DIR/ps4-kb-layout.sh" ]] && install -m755 "$HELPER_DIR/ps4-kb-layout.sh" /usr/local/bin/ps4-kb-layout.sh
  # Language StatusIcon — applet + real wrapper (never symlink wrap→py).
  if [[ -f "$HELPER_DIR/ps4-kb-tray-applet.py" ]]; then
    install -m755 "$HELPER_DIR/ps4-kb-tray-applet.py" /usr/local/bin/ps4-kb-tray-applet.py
    rm -f /usr/local/bin/ps4-kb-tray
    if [[ -f "$HELPER_DIR/ps4-kb-tray" && ! -L "$HELPER_DIR/ps4-kb-tray" ]]; then
      install -m755 "$HELPER_DIR/ps4-kb-tray" /usr/local/bin/ps4-kb-tray
    elif [[ -f "$HELPER_DIR/ps4-kb-tray.sh" ]]; then
      install -m755 "$HELPER_DIR/ps4-kb-tray.sh" /usr/local/bin/ps4-kb-tray
    else
      printf '%s\n' '#!/bin/sh' 'exec /usr/bin/python3 -u /usr/local/bin/ps4-kb-tray-applet.py "$@"' \
        >/usr/local/bin/ps4-kb-tray
      chmod 755 /usr/local/bin/ps4-kb-tray
    fi
  fi
  # NEVER symlink wrap→py: writing a #!/bin/sh launcher through the link
  # overwrites the Python file (SyntaxError → no datetime after reboot).
  if [[ -f "$HELPER_DIR/ps4-tray-clock.py" ]]; then
    install -m755 "$HELPER_DIR/ps4-tray-clock.py" /usr/local/bin/ps4-tray-clock.py
    rm -f /usr/local/bin/ps4-tray-clock
    if [[ -f "$HELPER_DIR/ps4-tray-clock" && ! -L "$HELPER_DIR/ps4-tray-clock" ]]; then
      install -m755 "$HELPER_DIR/ps4-tray-clock" /usr/local/bin/ps4-tray-clock
    elif [[ -f "$HELPER_DIR/ps4-tray-clock.sh" ]]; then
      install -m755 "$HELPER_DIR/ps4-tray-clock.sh" /usr/local/bin/ps4-tray-clock
    else
      printf '%s\n' '#!/bin/sh' 'exec /usr/bin/python3 -u /usr/local/bin/ps4-tray-clock.py "$@"' \
        >/usr/local/bin/ps4-tray-clock
      chmod 755 /usr/local/bin/ps4-tray-clock
    fi
  fi
  [[ -f "$HELPER_DIR/ps4-lightshot-tray-applet.py" ]] && install -m755 "$HELPER_DIR/ps4-lightshot-tray-applet.py" /usr/local/bin/ps4-lightshot-tray-applet.py
  [[ -f "$HELPER_DIR/ps4-tray-order-lock.sh" ]] && install -m755 "$HELPER_DIR/ps4-tray-order-lock.sh" /usr/local/sbin/ps4-tray-order-lock.sh
  [[ -f "$HELPER_DIR/ps4-desktop-refresh-ui.sh" ]] && install -m755 "$HELPER_DIR/ps4-desktop-refresh-ui.sh" /usr/local/sbin/ps4-desktop-refresh-ui.sh
  [[ -f "$HELPER_DIR/ps4-blueman-backend.sh" ]] && install -m755 "$HELPER_DIR/ps4-blueman-backend.sh" /usr/local/sbin/ps4-blueman-backend.sh
  [[ -f "$HELPER_DIR/ps4-ui-boot-heal.sh" ]] && install -m755 "$HELPER_DIR/ps4-ui-boot-heal.sh" /usr/local/sbin/ps4-ui-boot-heal.sh
  # Start mushroom → PS logo while root menu open (overlay; no jwm reload)
  if [[ -f "$HELPER_DIR/ps4-start-easter-egg.py" ]]; then
    if ! pacman -Q python-xlib &>/dev/null 2>&1; then
      pacman -S --needed --noconfirm python-xlib 2>/dev/null || \
        echo "warn: python-xlib missing — Start PS easter egg needs it" >&2
    fi
    install -m755 "$HELPER_DIR/ps4-start-easter-egg.py" /usr/local/bin/ps4-start-easter-egg.py
    rm -f /usr/local/bin/ps4-start-easter-egg
    if [[ -f "$HELPER_DIR/ps4-start-easter-egg" && ! -L "$HELPER_DIR/ps4-start-easter-egg" ]]; then
      install -m755 "$HELPER_DIR/ps4-start-easter-egg" /usr/local/bin/ps4-start-easter-egg
    elif [[ -f "$HELPER_DIR/ps4-start-easter-egg.sh" ]]; then
      install -m755 "$HELPER_DIR/ps4-start-easter-egg.sh" /usr/local/bin/ps4-start-easter-egg
    else
      printf '%s\n' '#!/bin/sh' 'exec /usr/bin/python3 -u /usr/local/bin/ps4-start-easter-egg.py "$@"' \
        >/usr/local/bin/ps4-start-easter-egg
      chmod 755 /usr/local/bin/ps4-start-easter-egg
    fi
  fi
fi

# Restore golden tray PNGs (refuse empty wireframes)
restore_tray_icons() {
  local src_dir= dest=
  for src_dir in \
    "$SAFE_HOME/tray-icons" \
    "$HDD/tray-icons" \
    /usr/local/share/ps4-linux-pro/tray-icons \
    "${SCRIPT_DIR}/assets/psxitarch-safe-default/tray-icons"
  do
    [[ -d "$src_dir" ]] || continue
    mkdir -p "$H/.icons/jwm" /usr/local/share/icons
    local n=0 f
    for f in "$src_dir"/*.png; do
      [[ -f "$f" ]] || continue
      # skip near-empty glyphs
      local sz
      sz=$(wc -c <"$f" | tr -d ' ')
      [[ "$sz" -ge 400 ]] || continue
      cp -f "$f" "$H/.icons/jwm/$(basename "$f")"
      cp -f "$f" "/usr/local/share/icons/$(basename "$f")" 2>/dev/null || true
      n=$((n + 1))
    done
    [[ "$n" -gt 0 ]] && echo "tray-icons: restored $n from $src_dir" && return 0
  done
  echo "warn: no golden tray-icons found" >&2
  return 1
}
restore_tray_icons || true
chown -R "$U:$U" "$H/.icons/jwm" 2>/dev/null || true

# Restore desktop conf (positions + wallpaper + sort=none) + RMB actions
restore_desktop_ui() {
  local src_dir= cfg="$H/.config/pcmanfm/default"
  mkdir -p "$cfg" "$H/.config/libfm" "$H/.local/share/file-manager/actions"
  for src_dir in \
    "$SAFE_HOME/desktop-ui" \
    "$HDD/desktop-ui" \
    /usr/local/share/ps4-linux-pro/desktop-ui \
    "${SCRIPT_DIR}/assets/psxitarch-safe-default/desktop-ui"
  do
    [[ -d "$src_dir" ]] || continue
    [[ -f "$src_dir/desktop-items-0.conf" ]] && cp -a "$src_dir/desktop-items-0.conf" "$cfg/"
    [[ -f "$src_dir/pcmanfm.conf" ]] && cp -a "$src_dir/pcmanfm.conf" "$cfg/"
    [[ -f "$src_dir/libfm.conf" ]] && cp -a "$src_dir/libfm.conf" "$H/.config/libfm/libfm.conf"
    # Apple SF clock font conf (pager fonts come from golden jwmrc)
    if [[ -f "$src_dir/tray-clock.conf" ]]; then
      install -d "$H/.config/ps4"
      cp -a "$src_dir/tray-clock.conf" "$H/.config/ps4/tray-clock.conf"
      install -m644 "$src_dir/tray-clock.conf" /usr/local/share/ps4/tray-clock.conf 2>/dev/null || true
    fi
    echo "desktop-ui: restored from $src_dir"
    break
  done
  for src_dir in \
    "$SAFE_HOME/file-manager-actions" \
    "$HDD/file-manager-actions" \
    /usr/local/share/ps4-linux-pro/file-manager-actions \
    "${SCRIPT_DIR}/assets/file-manager-actions"
  do
    [[ -d "$src_dir" ]] || continue
    cp -a "$src_dir"/. "$H/.local/share/file-manager/actions/" 2>/dev/null || true
    cp -a "$src_dir"/. /usr/local/share/file-manager/actions/ 2>/dev/null || true
    echo "fm-actions: restored from $src_dir"
    break
  done
  # Enforce Windows-like refresh invariants
  if [[ -f "$cfg/desktop-items-0.conf" ]]; then
    sed -i 's/^sort=.*/sort=none;/' "$cfg/desktop-items-0.conf" 2>/dev/null || true
    grep -q '^sort=' "$cfg/desktop-items-0.conf" || sed -i '/^\[\*\]/a sort=none;' "$cfg/desktop-items-0.conf"
  fi
  chown -R "$U:$U" "$H/.config/pcmanfm" "$H/.config/libfm" "$H/.local/share/file-manager" 2>/dev/null || true
}
restore_desktop_ui || true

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
  # After JWM is up, ensure tray order lock + KB applet + clock + soft desktop
  runuser -u "$U" -- env DISPLAY="${DISPLAY:-:0}" HOME="$H" \
    XAUTHORITY="${H}/.Xauthority" \
    XDG_RUNTIME_DIR="/run/user/$(id -u "$U")" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$U")/bus" \
    bash -c 'pkill -f ps4-tray-order-lock 2>/dev/null || true; sleep 0.3;
      nohup /usr/local/sbin/ps4-tray-order-lock.sh watch >/tmp/ps4-tray-order-lock.log 2>&1 &
      pgrep -f ps4-kb-tray-applet >/dev/null || nohup /usr/local/bin/ps4-kb-tray >/dev/null 2>&1 &
      # ALWAYS invoke clock wrapper — it kills IsUnmapped zombies (NEVER-AGAIN 2026-12-18)
      nohup /usr/local/bin/ps4-tray-clock >/dev/null 2>&1 &
      pgrep -f ps4-start-easter-egg >/dev/null || nohup /usr/local/bin/ps4-start-easter-egg >/dev/null 2>&1 &
      /usr/local/bin/ps4-kb-layout.sh apply-default >/dev/null 2>&1 || true
      /usr/local/sbin/ps4-tray-order-lock.sh once >/dev/null 2>&1 || true' || true
  # Soft desktop refresh (Windows view revalidate) — never jwm -restart again
  if [[ -x /usr/local/sbin/ps4-desktop-icons-failsafe.sh ]]; then
    /usr/local/sbin/ps4-desktop-icons-failsafe.sh once >/tmp/ps4-desktop-icons-failsafe.log 2>&1 || true
  fi
fi

cat <<EOF
OK — safe-default desktop+Start+tray restored for $U
  live:     $H/.jwmrc
  snapshot: $SAFE_HOME/ (.jwmrc + tray-icons + desktop-ui + fm-actions)
  hdd:      $HDD/jwmrc-safe-default.xml (+ tray-icons/ desktop-ui/)
Re-run anytime: sudo restore-jwm-safe-default-ps4.sh
Re-snapshot:    sudo snapshot-jwm-tray-safe-ps4.sh
EOF
