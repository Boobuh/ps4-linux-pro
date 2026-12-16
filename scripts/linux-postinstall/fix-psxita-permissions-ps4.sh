#!/bin/bash
# Repair psxita ownership/perms — TARGETED only.
# NEVER find-walk or chown -R home (corrupt dirents → EXT4-fs error spam).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo root only >&2; exit 1; }

U=psxita
HOME_DIR=/home/$U

echo "=== fix-psxita-permissions-ps4 ==="

if ! id "$U" &>/dev/null; then
  echo "user $U missing" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
if [[ -x "$SCRIPT_DIR/ps4-fix-permissions.sh" ]]; then
  bash "$SCRIPT_DIR/ps4-fix-permissions.sh" "$U" || true
elif [[ -x /usr/local/sbin/ps4-fix-permissions.sh ]]; then
  /usr/local/sbin/ps4-fix-permissions.sh "$U" || true
fi

# Extra shallow owns for UI files (still no recursion)
for p in \
  "$HOME_DIR" \
  "$HOME_DIR/.config" \
  "$HOME_DIR/.local" \
  "$HOME_DIR/.local/share" \
  "$HOME_DIR/Applications" \
  "$HOME_DIR/wallpapers" \
  "$HOME_DIR/.xinitrc" \
  "$HOME_DIR/.xserverrc" \
  "$HOME_DIR/.Xauthority" \
  "$HOME_DIR/.jwmrc" \
  "$HOME_DIR/.jwmrc-en_US" \
  "$HOME_DIR/.bash_profile" \
  "$HOME_DIR/.profile" \
  "$HOME_DIR/.ps4-startx-once"
do
  [[ -e "$p" || -L "$p" ]] || continue
  chown "$U:$U" "$p" 2>/dev/null || true
done
# Locale jwmrc variants (glob, not find -L tree)
for p in "$HOME_DIR"/.jwmrc-*; do
  [[ -e "$p" ]] || continue
  chown "$U:$U" "$p" 2>/dev/null || true
  chmod 644 "$p" 2>/dev/null || true
done

for dir in "$HOME_DIR" "$HOME_DIR/.config" "$HOME_DIR/.local" "$HOME_DIR/Applications" "$HOME_DIR/wallpapers"; do
  [[ -d "$dir" ]] && chmod 755 "$dir" 2>/dev/null || true
done
for sec in .ssh .gnupg; do
  [[ -d "$HOME_DIR/$sec" ]] && chmod 700 "$HOME_DIR/$sec" 2>/dev/null || true
done
chmod +x "$HOME_DIR/.xinitrc" "$HOME_DIR/.ps4-startx-once" 2>/dev/null || true

mkdir -p "$HOME_DIR/wallpapers" /usr/share/backgrounds/ubuntu
chmod 755 "$HOME_DIR/wallpapers" /usr/share/backgrounds/ubuntu
chown "$U:$U" "$HOME_DIR/wallpapers" 2>/dev/null || true

echo "done — targeted only (no tree walk)"
