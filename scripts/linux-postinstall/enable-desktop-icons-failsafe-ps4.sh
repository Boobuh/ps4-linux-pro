#!/usr/bin/env bash
# Install desktop icons failsafe: always keep pcmanfm --desktop mapped + trusted icons.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot

echo "=== enable-desktop-icons-failsafe $(date -Is 2>/dev/null || date) ==="

install -d /usr/local/sbin "$HDD" /etc/xdg/systemd/user "$H/.config/systemd/user"
install -m755 "$SCRIPT_DIR/ps4-desktop-icons-failsafe.sh" /usr/local/sbin/ps4-desktop-icons-failsafe.sh
install -m755 "$0" /usr/local/sbin/enable-desktop-icons-failsafe-ps4.sh 2>/dev/null || true
cp -f /usr/local/sbin/ps4-desktop-icons-failsafe.sh "$HDD/" 2>/dev/null || true

UNIT=/etc/xdg/systemd/user/ps4-desktop-icons-failsafe.service
cat >"$UNIT" <<'EOF'
[Unit]
Description=PS4 desktop icons failsafe (pcmanfm mapped + trusted)
After=graphical-session.target
Wants=graphical-session.target

[Service]
Type=simple
Environment=DISPLAY=:0
Environment=XAUTHORITY=%h/.Xauthority
ExecStart=/usr/local/sbin/ps4-desktop-icons-failsafe.sh watch
Restart=always
RestartSec=3
StartLimitIntervalSec=120
StartLimitBurst=30
OOMScoreAdjust=-400

[Install]
WantedBy=default.target
EOF
install -D -m644 "$UNIT" "$H/.config/systemd/user/ps4-desktop-icons-failsafe.service"
chown -R "$U:$U" "$H/.config/systemd/user" 2>/dev/null || true

# JWM StartupCommand: once then watch (after pcmanfm line)
for j in "$H/.jwmrc" "$H"/.jwmrc-{en_US,uk_UA,de_DE,es_ES,fr_FR,it_IT}; do
  [[ -f "$j" ]] || continue
  # drop old lines
  sed -i '/ps4-desktop-icons-failsafe\.sh/d' "$j" || true
  if grep -q '</StartupCommand>' "$j"; then
    sed -i 's|</StartupCommand>|       /usr/local/sbin/ps4-desktop-icons-failsafe.sh once \&amp;\n       /usr/local/sbin/ps4-desktop-icons-failsafe.sh watch \&amp;\n    </StartupCommand>|' "$j"
  fi
done
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Also keep RootMenu off mouse 1/2/3 so RMB stays with pcmanfm
if [[ -x /usr/local/sbin/fix-desktop-rightclick-ps4.sh ]]; then
  /usr/local/sbin/fix-desktop-rightclick-ps4.sh "$U" >/tmp/ps4-fix-desktop-rightclick.log 2>&1 || true
elif [[ -f "$SCRIPT_DIR/fix-desktop-rightclick-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-desktop-rightclick-ps4.sh" "$U" >/tmp/ps4-fix-desktop-rightclick.log 2>&1 || true
fi

export DISPLAY=:0
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
pkill -u "$(id -u "$U")" -f 'ps4-desktop-icons-failsafe.sh' 2>/dev/null || true
rm -f /run/user/"$(id -u "$U")"/ps4-desktop-icons-failsafe.lock
runuser -u "$U" -- systemctl --user daemon-reload 2>/dev/null || true
runuser -u "$U" -- systemctl --user enable ps4-desktop-icons-failsafe.service 2>/dev/null || true
runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
  XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
  DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$(id -u "$U")"/bus \
  /usr/local/sbin/ps4-desktop-icons-failsafe.sh once >/tmp/ps4-desktop-icons-failsafe.log 2>&1 || true
runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
  XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
  DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$(id -u "$U")"/bus \
  nohup /usr/local/sbin/ps4-desktop-icons-failsafe.sh watch >/tmp/ps4-desktop-icons-failsafe-watch.log 2>&1 &

if [[ -x "$SCRIPT_DIR/enable-pcmanfm-desktop-keepalive-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/enable-pcmanfm-desktop-keepalive-ps4.sh" || true
elif [[ -x /usr/local/sbin/enable-pcmanfm-desktop-keepalive-ps4.sh ]]; then
  /usr/local/sbin/enable-pcmanfm-desktop-keepalive-ps4.sh || true
fi

echo "OK — desktop icons failsafe installed (watch + keepalive timer); pcmanfm must stay mapped"
exit 0
