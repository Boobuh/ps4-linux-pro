#!/usr/bin/env bash
# Arch-only GUI app store for this console's frozen Archive mirror.
# Installs GNOME Software + AppStream data + PackageKit (no Flatpak required).
# Usage: sudo bash enable-arch-software-store-ps4.sh [user]
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

echo "=== enable-arch-software-store $(date -Is 2>/dev/null || date) ==="

# Do NOT -Syu — only install from already-configured archive mirrors
pacman -S --needed --noconfirm \
  gnome-software \
  gnome-software-packagekit-plugin \
  archlinux-appstream-data \
  packagekit \
  libpackagekit-glib

install -d /etc/polkit-1/rules.d
cat >/etc/polkit-1/rules.d/49-ps4-packagekit.rules <<'EOF'
polkit.addRule(function(action, subject) {
    if ((action.id.indexOf("org.freedesktop.packagekit.") === 0) &&
        subject.isInGroup("wheel")) {
        return polkit.Result.YES;
    }
});
EOF

systemctl enable packagekit.service 2>/dev/null || true
systemctl start packagekit.service 2>/dev/null || true

install -d "$H/.local/share/applications"
cat >"$H/.local/share/applications/ps4-arch-software.desktop" <<'EOF'
[Desktop Entry]
Name=Software (Arch apps)
Comment=Browse and install Arch Linux packages (official repos)
Exec=env XDG_RUNTIME_DIR=/run/user/$(id -u) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus gnome-software
Icon=system-software-install
Terminal=false
Type=Application
Categories=System;PackageManager;
Keywords=arch;pacman;install;apps;store;
EOF
chown -R "$U:$U" "$H/.local/share/applications"

for j in "$H/.jwmrc" "$H"/.jwmrc-*; do
  [[ -f "$j" ]] || continue
  grep -q 'Software (Arch apps)\|gnome-software' "$j" && continue
  grep -q 'PS4-START-FAVORITES-END' "$j" || continue
  sed -i 's|<!-- PS4-START-FAVORITES-END -->|        <Program icon="system-software-install" label="Software (Arch apps)">gnome-software</Program>\n    <!-- PS4-START-FAVORITES-END -->|' "$j"
done
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

echo "OK — Start → Software (Arch apps). Catalog = frozen Arch archive + AppStream (not Flatpak)."
exit 0
