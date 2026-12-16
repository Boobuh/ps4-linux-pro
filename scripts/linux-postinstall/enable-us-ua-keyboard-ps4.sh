#!/usr/bin/env bash
# Only US + Ukrainian keyboard layouts (toggle: Alt+Shift).
# Applies to console (vconsole), X11 (localectl + setxkbmap), JWM session, Onboard.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

U="${1:-${SUDO_USER:-psxita}}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
HOME_DIR="${HOME_DIR:-/home/$U}"

echo "=== us+ua keyboard $(date) ==="

# Console TTY
cat >/etc/vconsole.conf <<'EOF'
KEYMAP=us
FONT=latarcyrheb-sun16
EOF

# X11 system default: us,ua — Alt+Shift switches
mkdir -p /etc/X11/xorg.conf.d
cat >/etc/X11/xorg.conf.d/00-keyboard.conf <<'EOF'
Section "InputClass"
    Identifier "system-keyboard"
    MatchIsKeyboard "on"
    Option "XkbLayout" "us,ua"
    Option "XkbVariant" ","
    Option "XkbOptions" "grp:alt_shift_toggle,grp_led:scroll"
EndSection
EOF

if command -v localectl >/dev/null 2>&1; then
  localectl set-keymap us || true
  localectl set-x11-keymap us,ua pc105 "" grp:alt_shift_toggle,grp_led:scroll || true
fi

# Session autostart for psxita
mkdir -p "$HOME_DIR/.config/autostart"
cat >"$HOME_DIR/.config/autostart/ps4-us-ua-keyboard.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=US + Ukrainian keyboard
Exec=setxkbmap -layout us,ua -option grp:alt_shift_toggle,grp_led:scroll
X-GNOME-Autostart-enabled=true
Hidden=false
DESK

# xprofile / xinitrc snippet (idempotent)
for rc in "$HOME_DIR/.xprofile" "$HOME_DIR/.xinitrc"; do
  touch "$rc"
  if ! grep -q 'us,ua' "$rc" 2>/dev/null; then
    printf '\n# PS4: US + Ukrainian only (Alt+Shift)\nsetxkbmap -layout us,ua -option grp:alt_shift_toggle,grp_led:scroll\n' >>"$rc"
  else
    sed -i 's/setxkbmap .*/setxkbmap -layout us,ua -option grp:alt_shift_toggle,grp_led:scroll/' "$rc" 2>/dev/null || true
  fi
done

# JWM startup (if present)
if [[ -f "$HOME_DIR/.jwmrc" ]] && ! grep -q 'us,ua' "$HOME_DIR/.jwmrc"; then
  sed -i '/<StartupCommand>/a\       setxkbmap -layout us,ua -option grp:alt_shift_toggle,grp_led:scroll &' "$HOME_DIR/.jwmrc" 2>/dev/null || true
fi

# Onboard OSK: only eng + ukr layouts if onboard installed
if command -v gsettings >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 \
    XAUTHORITY="$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || echo "$HOME_DIR/.Xauthority")" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$U")/bus" \
    bash -c '
      gsettings set org.onboard.system-dependencies keyboard-layout-dependent true 2>/dev/null || true
      # Prefer system xkb (us,ua) rather than onboard-only layouts
      gsettings set org.onboard use-system-defaults true 2>/dev/null || true
    ' 2>/dev/null || true
fi

chown -R "$U:$U" "$HOME_DIR/.config/autostart" "$HOME_DIR/.xprofile" "$HOME_DIR/.xinitrc" 2>/dev/null || true
chown -h "$U:$U" "$HOME_DIR/.jwmrc" 2>/dev/null || true

# Apply live if X is up
AUTH="$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)"
if [[ -z "$AUTH" && -f "$HOME_DIR/.Xauthority" ]]; then AUTH="$HOME_DIR/.Xauthority"; fi
if [[ -n "${AUTH:-}" ]] && [[ -S /tmp/.X11-unix/X0 ]]; then
  runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" \
    setxkbmap -layout us,ua -option grp:alt_shift_toggle,grp_led:scroll || true
  runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" setxkbmap -query || true
fi

echo "OK — layouts: us,ua — toggle: Alt+Shift"
