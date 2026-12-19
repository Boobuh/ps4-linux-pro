#!/bin/bash
# Install useful missing packages on psxitarch from a frozen Arch archive.
# NEVER use current mirrors — modern qt6/libgcc breaks glibc 2.33 on this image.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

ARCHIVE_DATE="${PS4_ARCH_ARCHIVE_DATE:-2021/09/07}"
BASE="https://archive.archlinux.org/repos/${ARCHIVE_DATE}"

echo "=== install-missing-packages-ps4 $(date) archive=$ARCHIVE_DATE ==="

cp -a /etc/pacman.d/mirrorlist "/etc/pacman.d/mirrorlist.bak-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
cat >/etc/pacman.d/mirrorlist <<EOF
## PS4 psxitarch — frozen Arch archive only
Server = ${BASE}/\$repo/os/\$arch
EOF

if ! grep -q '^\[community\]' /etc/pacman.conf; then
  cp -a /etc/pacman.conf "/etc/pacman.conf.bak-$(date +%Y%m%d%H%M%S)"
  printf '\n[community]\nInclude = /etc/pacman.d/mirrorlist\n' >>/etc/pacman.conf
fi

if ! grep -q '^IgnorePkg' /etc/pacman.conf; then
  sed -i '/^HoldPkg/a IgnorePkg = glibc gcc-libs filesystem systemd systemd-libs pacman' /etc/pacman.conf
elif ! grep -q 'IgnorePkg.*glibc' /etc/pacman.conf; then
  sed -i 's/^IgnorePkg.*/IgnorePkg = glibc gcc-libs filesystem systemd systemd-libs pacman/' /etc/pacman.conf
fi

echo "=== refresh sync DBs from archive ==="
mkdir -p /var/lib/pacman/sync
for repo in core extra community multilib; do
  curl -fL --retry 3 -o "/var/lib/pacman/sync/${repo}.db.new" \
    "${BASE}/${repo}/os/x86_64/${repo}.db"
  mv -f "/var/lib/pacman/sync/${repo}.db.new" "/var/lib/pacman/sync/${repo}.db"
done

PKGS=(
  chromium freetype2
  xclip imagemagick liblqr wget
  xorg-xwininfo xorg-xdpyinfo xorg-xwd xdotool
  xorg-xsetroot xorg-xrefresh xorg-xlsclients
  noto-fonts ttf-liberation
  vim rsync jq tree strace traceroute nmap
  python-pip python-xlib python-pillow dunst neofetch bash-completion
  scrot giblib
)

INSTALL=()
for p in "${PKGS[@]}"; do
  if pacman -Q "$p" &>/dev/null; then
    echo "HAVE $p"
  elif pacman -Si "$p" &>/dev/null; then
    echo "WILL $p"
    INSTALL+=("$p")
  else
    echo "SKIP $p"
  fi
done

if ((${#INSTALL[@]})); then
  echo "=== installing ${#INSTALL[@]} packages ==="
  pacman -S --noconfirm --needed "${INSTALL[@]}"
else
  echo "=== nothing missing ==="
fi

command -v jwm >/dev/null && jwm -h >/dev/null && echo jwm_ok || echo "WARN: jwm check failed"
command -v chromium >/dev/null && chromium --version | head -1 || true
echo "OK — missing packages pass complete (archive $ARCHIVE_DATE)"
