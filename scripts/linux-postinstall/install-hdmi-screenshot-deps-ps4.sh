#!/bin/bash
# HDMI/agent screenshots: ImageMagick import + scrot on psxitarch (archive pacman).
# Installs capture helpers used by ps4-linux-remote.swift screenshot.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root (sudo)" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ARCHIVE_DATE="${PS4_ARCH_ARCHIVE_DATE:-2021/09/07}"
BASE="https://archive.archlinux.org/repos/${ARCHIVE_DATE}"

echo "=== install-hdmi-screenshot-deps-ps4 $(date) ==="

need_pkg() {
  local p="$1"
  pacman -Q "$p" &>/dev/null && return 1
  pacman -Si "$p" &>/dev/null
}

# Frozen mirror (glibc 2.33 safe)
if ! grep -q 'archive.archlinux.org' /etc/pacman.d/mirrorlist 2>/dev/null; then
  cp -a /etc/pacman.d/mirrorlist "/etc/pacman.d/mirrorlist.bak-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
  cat >/etc/pacman.d/mirrorlist <<EOF
## PS4 psxitarch — frozen Arch archive only
Server = ${BASE}/\$repo/os/\$arch
EOF
fi

if ! grep -q '^\[community\]' /etc/pacman.conf; then
  printf '\n[community]\nInclude = /etc/pacman.d/mirrorlist\n' >>/etc/pacman.conf
fi

PKGS=()
for p in imagemagick scrot giblib; do
  if need_pkg "$p"; then
    echo "WILL_INSTALL $p"
    PKGS+=("$p")
  else
    echo "HAVE_OR_SKIP $p"
  fi
done

if ((${#PKGS[@]})); then
  mkdir -p /var/lib/pacman/sync
  for repo in core extra community; do
    curl -fL --retry 3 -o "/var/lib/pacman/sync/${repo}.db.new" \
      "${BASE}/${repo}/os/x86_64/${repo}.db" || true
    [[ -f "/var/lib/pacman/sync/${repo}.db.new" ]] && \
      mv -f "/var/lib/pacman/sync/${repo}.db.new" "/var/lib/pacman/sync/${repo}.db"
  done
  pacman -S --noconfirm --needed "${PKGS[@]}"
fi

install -m755 "$SCRIPT_DIR/ps4-hdmi-screenshot-user.sh" /usr/local/bin/ps4-hdmi-screenshot-user.sh
install -m755 "$SCRIPT_DIR/ps4-hdmi-screenshot.sh" /usr/local/sbin/ps4-hdmi-screenshot.sh
install -m755 "$0" /usr/local/sbin/install-hdmi-screenshot-deps-ps4.sh

for d in /ps4hdd/system/boot /data/linux/boot; do
  [[ -d "$d" ]] || continue
  cp -f /usr/local/bin/ps4-hdmi-screenshot-user.sh "$d/" 2>/dev/null || true
  cp -f /usr/local/sbin/ps4-hdmi-screenshot.sh "$d/" 2>/dev/null || true
  chmod 755 "$d/ps4-hdmi-screenshot-user.sh" "$d/ps4-hdmi-screenshot.sh" 2>/dev/null || true
done

echo "Tools: $(command -v import || echo missing-import) $(command -v scrot || echo missing-scrot)"
sudo -u psxita env DISPLAY=:0 XAUTHORITY=/home/psxita/.Xauthority \
  /usr/local/bin/ps4-hdmi-screenshot-user.sh /tmp/lightshot-now.png || {
  echo "WARN: live capture test failed — is X up?" >&2
}
echo "OK — agent: swift tools/ps4-linux-remote.swift screenshot --host …"