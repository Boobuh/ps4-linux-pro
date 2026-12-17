#!/usr/bin/env bash
# Windows-like GUI Task Manager (xfce4-taskmanager) with root kill powers.
# Frozen Arch mirror only — no -Syu.
# Usage: sudo bash enable-task-manager-ps4.sh [user]
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

echo "=== enable-task-manager-ps4 $(date -Is 2>/dev/null || date) ==="

pacman -S --needed --noconfirm xfce4-taskmanager libwnck3

install -d /usr/local/bin /usr/local/share/applications \
  /etc/polkit-1/rules.d /etc/sudoers.d \
  "$H/.local/share/applications" "$H/Desktop"

# User launcher → root xfce4-taskmanager (can End/Kill any PID).
# Ctrl+Shift+Esc: raise existing, else start and force above (Wine desktop covers otherwise).
cat >/usr/local/bin/ps4-task-manager <<EOF
#!/bin/bash
set -euo pipefail
uid=\$(id -u)
export DISPLAY="\${DISPLAY:-:0}"
if [[ -z "\${XAUTHORITY:-}" ]]; then
  for a in "\$HOME/.Xauthority" /tmp/serverauth.*; do
    [[ -e \$a ]] && export XAUTHORITY=\$a && break
  done
fi
export XDG_RUNTIME_DIR="\${XDG_RUNTIME_DIR:-/run/user/\$uid}"
export HOME="\${HOME:-$H}"

raise_tm() {
  local wid
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    wid=\$(xdotool search --name 'Task Manager' 2>/dev/null | tail -1 || true)
    [[ -z "\${wid:-}" ]] && wid=\$(xdotool search --class Xfce4-taskmanager 2>/dev/null | tail -1 || true)
    if [[ -n "\${wid:-}" ]]; then
      wmctrl -i -r "\$wid" -b add,above,sticky 2>/dev/null || true
      xdotool windowmap "\$wid" windowactivate "\$wid" windowraise "\$wid" 2>/dev/null || true
      xdotool windowsize "\$wid" 900 600 2>/dev/null || true
      xdotool windowmove "\$wid" 120 80 2>/dev/null || true
      return 0
    fi
    sleep 0.2
  done
  return 1
}

if pgrep -x xfce4-taskmanager >/dev/null 2>&1; then
  raise_tm && exit 0
fi

sudo -n env DISPLAY="\$DISPLAY" XAUTHORITY="\$XAUTHORITY" \\
  XDG_RUNTIME_DIR="\$XDG_RUNTIME_DIR" HOME="\$HOME" \\
  /usr/bin/xfce4-taskmanager "\$@" >/dev/null 2>&1 &
raise_tm || true
exit 0
EOF
chmod 755 /usr/local/bin/ps4-task-manager

cat >/etc/sudoers.d/ps4-task-manager <<EOF
# PS4: GUI Task Manager may kill any process
$U ALL=(root) NOPASSWD: /usr/bin/xfce4-taskmanager
EOF
chmod 440 /etc/sudoers.d/ps4-task-manager
visudo -cf /etc/sudoers.d/ps4-task-manager

cat >/etc/polkit-1/rules.d/49-ps4-task-manager.rules <<'EOF'
polkit.addRule(function(action, subject) {
    if (action.id == "org.freedesktop.policykit.exec" &&
        subject.isInGroup("wheel")) {
        var prog = action.lookup("program");
        if (prog == "/usr/bin/xfce4-taskmanager") {
            return polkit.Result.YES;
        }
    }
});
EOF

ICON=utilities-system-monitor
[[ -f /usr/share/icons/hicolor/48x48/apps/org.xfce.taskmanager.png ]] && ICON=org.xfce.taskmanager
[[ -f /usr/share/icons/hicolor/48x48/apps/xfce4-taskmanager.png ]] && ICON=xfce4-taskmanager

for dest in /usr/local/share/applications/ps4-task-manager.desktop \
            "$H/.local/share/applications/ps4-task-manager.desktop" \
            "$H/Desktop/Task Manager.desktop"; do
  cat >"$dest" <<EOF
[Desktop Entry]
Name=Task Manager
Comment=View and kill processes (full root permissions)
Exec=/usr/local/bin/ps4-task-manager
Icon=$ICON
Terminal=false
Type=Application
Categories=System;Monitor;
Keywords=process;kill;taskmgr;htop;
StartupNotify=true
EOF
  chmod 755 "$dest" 2>/dev/null || true
done
chown -R "$U:$U" "$H/.local/share/applications" "$H/Desktop/Task Manager.desktop" 2>/dev/null || true
gio set "$H/Desktop/Task Manager.desktop" metadata::trusted true 2>/dev/null || true

# JWM Start favorites
if [[ -f "$H/.jwmrc" ]] && ! grep -q 'ps4-task-manager' "$H/.jwmrc"; then
  if grep -q 'label="Battle.net"' "$H/.jwmrc"; then
    sed -i '/label="Battle.net"/a\        <Program icon="'"$ICON"'" label="Task Manager">/usr/local/bin/ps4-task-manager</Program>' "$H/.jwmrc"
  elif grep -q '<RootMenu' "$H/.jwmrc"; then
    sed -i '/<RootMenu/a\        <Program icon="'"$ICON"'" label="Task Manager">/usr/local/bin/ps4-task-manager</Program>' "$H/.jwmrc"
  fi
fi

# Ctrl+Shift+Esc → Task Manager (Windows-like)
if [[ -f "$H/.jwmrc" ]]; then
  if grep -q 'PS4-TASKMGR-HOTKEY' "$H/.jwmrc"; then
    sed -i 's#<!-- PS4-TASKMGR-HOTKEY -->.*<!-- /PS4-TASKMGR-HOTKEY -->#<!-- PS4-TASKMGR-HOTKEY --><Key mask="CS" key="Escape">exec:/usr/local/bin/ps4-task-manager</Key><!-- /PS4-TASKMGR-HOTKEY -->#' "$H/.jwmrc"
  elif grep -q 'PS4-KB-HOTKEY' "$H/.jwmrc"; then
    sed -i '/PS4-KB-HOTKEY/a\    <!-- PS4-TASKMGR-HOTKEY --><Key mask="CS" key="Escape">exec:/usr/local/bin/ps4-task-manager</Key><!-- /PS4-TASKMGR-HOTKEY -->' "$H/.jwmrc"
  else
    # before closing </JWM> if present
    if grep -q '</JWM>' "$H/.jwmrc"; then
      sed -i 's#</JWM>#    <!-- PS4-TASKMGR-HOTKEY --><Key mask="CS" key="Escape">exec:/usr/local/bin/ps4-task-manager</Key><!-- /PS4-TASKMGR-HOTKEY -->\n</JWM>#' "$H/.jwmrc"
    else
      echo '    <!-- PS4-TASKMGR-HOTKEY --><Key mask="CS" key="Escape">exec:/usr/local/bin/ps4-task-manager</Key><!-- /PS4-TASKMGR-HOTKEY -->' >>"$H/.jwmrc"
    fi
  fi
  chown "$U:$U" "$H/.jwmrc"
fi

echo "OK — /usr/local/bin/ps4-task-manager (sudo root) + Desktop + Ctrl+Shift+Esc"
