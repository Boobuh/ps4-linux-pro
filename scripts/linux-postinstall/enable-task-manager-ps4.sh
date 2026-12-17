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

# User launcher → root xfce4-taskmanager (can End/Kill any PID)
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
exec sudo -n env DISPLAY="\$DISPLAY" XAUTHORITY="\$XAUTHORITY" \
  XDG_RUNTIME_DIR="\$XDG_RUNTIME_DIR" HOME="\$HOME" \
  /usr/bin/xfce4-taskmanager "\$@"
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
  chown "$U:$U" "$H/.jwmrc"
fi

echo "OK — /usr/local/bin/ps4-task-manager (sudo root) + Desktop/Task Manager.desktop"
