#!/usr/bin/env bash
# Enable Windows-like snap-to-grid for PCManFM desktop icons.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot

echo "=== enable-desktop-icon-snap $(date -Is 2>/dev/null || date) ==="

install -d /usr/local/sbin "$HDD"
if [[ -f "$SCRIPT_DIR/ps4-desktop-icon-snap.sh" ]]; then
  install -m755 "$SCRIPT_DIR/ps4-desktop-icon-snap.sh" /usr/local/sbin/ps4-desktop-icon-snap.sh
fi
cp -f /usr/local/sbin/ps4-desktop-icon-snap.sh "$HDD/" 2>/dev/null || true
install -m755 "$0" /usr/local/sbin/enable-desktop-icon-snap-ps4.sh 2>/dev/null || true
cp -f /usr/local/sbin/enable-desktop-icon-snap-ps4.sh "$HDD/" 2>/dev/null || true

# Ensure StartupCommand runs the watcher (with tray SoT lock)
for j in "$H/.jwmrc" "$H"/.jwmrc-{en_US,uk_UA,de_DE,es_ES,fr_FR,it_IT}; do
  [[ -f "$j" ]] || continue
  if ! grep -q 'ps4-desktop-icon-snap.sh' "$j"; then
    if grep -q '</StartupCommand>' "$j"; then
      sed -i 's|</StartupCommand>|       /usr/local/sbin/ps4-desktop-icon-snap.sh watch \&amp;\n    </StartupCommand>|' "$j"
    fi
  fi
done
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Align menu: add Snap now
for j in "$H/.jwmrc" "$H"/.jwmrc-en_US "$H"/.jwmrc-uk_UA; do
  [[ -f "$j" ]] || continue
  if grep -q 'PS4-ALIGN-SUBMENU-BEGIN' "$j" && ! grep -q 'ps4-desktop-icon-snap.sh align-grid' "$j"; then
    sed -i '/PS4-ALIGN-SUBMENU-BEGIN/a\        <Program icon="view-grid.svg" label="Snap to grid now">/usr/local/sbin/ps4-desktop-icon-snap.sh align-grid</Program>' "$j" || true
  fi
done

# Start watcher now
export DISPLAY=:0
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
# stop old
for p in /proc/[0-9]*; do
  [[ -r "$p/cmdline" ]] || continue
  cmd=$(tr '\0' ' ' <"$p/cmdline" 2>/dev/null || true)
  case "$cmd" in
    */usr/local/sbin/ps4-desktop-icon-snap.sh\ watch*) kill "${p#/proc/}" 2>/dev/null || true ;;
  esac
done
rm -f /run/user/"$(id -u "$U")"/ps4-desktop-icon-snap.lock
runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
  XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
  /usr/local/sbin/ps4-desktop-icon-snap.sh once >/tmp/ps4-desktop-icon-snap.log 2>&1 || true
runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
  XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
  nohup /usr/local/sbin/ps4-desktop-icon-snap.sh watch >/tmp/ps4-desktop-icon-snap-watch.log 2>&1 &

echo "OK — desktop icons snap to grid on move"
exit 0
