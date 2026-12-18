#!/usr/bin/env bash
# Desktop + Start shortcut: root Xfce Terminal (passwordless sudo).
# Usage: sudo bash enable-sudo-terminal-ps4.sh [user]
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

echo "=== enable-sudo-terminal-ps4 $(date -Is 2>/dev/null || date) ==="

TERM_BIN=/usr/bin/xfce4-terminal
[[ -x "$TERM_BIN" ]] || { echo "ERROR: $TERM_BIN missing" >&2; exit 1; }

install -d /usr/local/bin /usr/local/share/applications \
  /etc/sudoers.d \
  "$H/.local/share/applications" "$H/Desktop"

# Launch root terminal with user X auth (needed over sudo).
cat >/usr/local/bin/ps4-sudo-terminal <<EOF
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
exec sudo -n env DISPLAY="\$DISPLAY" XAUTHORITY="\$XAUTHORITY" \\
  XDG_RUNTIME_DIR="\$XDG_RUNTIME_DIR" HOME=/root \\
  $TERM_BIN --title="Sudo Terminal" --working-directory=/root "\$@"
EOF
chmod 755 /usr/local/bin/ps4-sudo-terminal

cat >/etc/sudoers.d/ps4-sudo-terminal <<EOF
# PS4: desktop Sudo Terminal (root xfce4-terminal)
$U ALL=(root) NOPASSWD: $TERM_BIN
EOF
chmod 440 /etc/sudoers.d/ps4-sudo-terminal
visudo -cf /etc/sudoers.d/ps4-sudo-terminal

ICON=org.xfce.terminal
[[ -f /usr/share/icons/hicolor/48x48/apps/org.xfce.terminal.png ]] || ICON=utilities-terminal

DESKTOP_NAME="Sudo Terminal.desktop"
for dest in /usr/local/share/applications/ps4-sudo-terminal.desktop \
            "$H/.local/share/applications/ps4-sudo-terminal.desktop" \
            "$H/Desktop/$DESKTOP_NAME"; do
  cat >"$dest" <<EOF
[Desktop Entry]
Name=Sudo Terminal
Comment=Root Xfce Terminal (passwordless sudo)
Exec=/usr/local/bin/ps4-sudo-terminal
Icon=$ICON
Terminal=false
Type=Application
Categories=System;TerminalEmulator;
Keywords=root;sudo;shell;console;
StartupNotify=true
EOF
  chmod 755 "$dest" 2>/dev/null || true
done
chown -R "$U:$U" "$H/.local/share/applications" "$H/Desktop/$DESKTOP_NAME" 2>/dev/null || true
gio set "$H/Desktop/$DESKTOP_NAME" metadata::trusted true 2>/dev/null || true

# Place on desktop grid (right column under Task Manager) without remapping others.
ITEMS="$H/.config/pcmanfm/default/desktop-items-0.conf"
GRIDSTATE="$H/.config/pcmanfm/default/ps4-desktop-grid.state"
if [[ -f "$ITEMS" ]] && ! grep -qF "[$DESKTOP_NAME]" "$ITEMS"; then
  # suppress snap watcher while we append one section
  uid=$(id -u "$U")
  mkdir -p "/run/user/$uid"
  touch "/run/user/$uid/ps4-desktop-snap-suppress"
  chown "$U:$U" "/run/user/$uid/ps4-desktop-snap-suppress" 2>/dev/null || true
  # Task Manager is at 1720,280 → next cell on 240×224 lattice ≈ 1720,504
  X=1720
  Y=504
  if grep -qF '[Task Manager.desktop]' "$ITEMS"; then
    tx=$(awk '/^\[Task Manager\.desktop\]/{f=1;next} f&&/^x=/{print $0;exit}' "$ITEMS" | cut -d= -f2)
    ty=$(awk '/^\[Task Manager\.desktop\]/{f=1;next} f&&/^y=/{print $0;exit}' "$ITEMS" | cut -d= -f2)
    [[ -n "${tx:-}" ]] && X=$tx
    [[ -n "${ty:-}" ]] && Y=$((ty + 224))
  fi
  printf '\n[%s]\nx=%s\ny=%s\n' "$DESKTOP_NAME" "$X" "$Y" >>"$ITEMS"
  chown "$U:$U" "$ITEMS"
  # register cell in grid state if present (best-effort)
  if [[ -f "$GRIDSTATE" ]] && command -v python3 >/dev/null; then
    python3 - "$GRIDSTATE" "$DESKTOP_NAME" "$X" "$Y" <<'PY' || true
import json, sys
from pathlib import Path
p, name, x, y = Path(sys.argv[1]), sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
st = json.loads(p.read_text())
cw, ch = st.get("cell") or [240, 224]
ml, mt = (st.get("margin") or [12, 56, 12, 40])[:2]
iw = (st.get("icon") or [64, 96])[0]
# cell from centered snap: col ≈ (x - ml) / cw
col = max(0, int(round((x - ml) / float(cw))))
row = max(0, int(round((y - mt) / float(ch))))
st.setdefault("cells", {})[name] = [col, row]
p.write_text(json.dumps(st, indent=0) + "\n")
PY
    chown "$U:$U" "$GRIDSTATE"
  fi
  rm -f "/run/user/$uid/ps4-desktop-snap-suppress" 2>/dev/null || true
fi

# Let pcmanfm notice the new .desktop (no refresh-ui / no pcmanfm kill — wallpaper-safe)
touch "$H/Desktop" 2>/dev/null || true

echo "OK — Sudo Terminal desktop shortcut + /usr/local/bin/ps4-sudo-terminal"
