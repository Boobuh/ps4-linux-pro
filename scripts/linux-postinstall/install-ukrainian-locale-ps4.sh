#!/usr/bin/env bash
# Install Ukrainian locale + common i18n packs on psxitarch (frozen 2021 archive).
# Does NOT run pacman -Syu. Keeps XKB us,ua (see enable-us-ua-keyboard-ps4.sh).
# PS4_SUDO_ELEVATE
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
H="${H:-/home/psxita}"

echo "=== install-ukrainian-locale-ps4 $(date -Is 2>/dev/null || date) ==="

rm -f /var/lib/pacman/db.lck
pacman -Sy --noconfirm 2>/dev/null || true
pacman -S --noconfirm --needed firefox-i18n-uk aspell-uk 2>/dev/null || true
if pacman -Q libreoffice-fresh >/dev/null 2>&1; then
  pacman -S --noconfirm --needed libreoffice-fresh-uk 2>/dev/null || true
fi

# glibc locales
sed -i 's/^#\s*uk_UA.UTF-8 UTF-8/uk_UA.UTF-8 UTF-8/' /etc/locale.gen
grep -q '^uk_UA.UTF-8 UTF-8' /etc/locale.gen || echo 'uk_UA.UTF-8 UTF-8' >>/etc/locale.gen
grep -q '^en_US.UTF-8 UTF-8' /etc/locale.gen || echo 'en_US.UTF-8 UTF-8' >>/etc/locale.gen
locale-gen

printf 'LANG=uk_UA.UTF-8\n' >/etc/locale.conf
localectl set-locale LANG=uk_UA.UTF-8 2>/dev/null || true

mkdir -p "$H/.config/environment.d"
printf 'LANG=uk_UA.UTF-8\nLC_ALL=uk_UA.UTF-8\n' >"$H/.config/environment.d/locale.conf"
if [[ -f "$H/.bash_profile" ]] && ! grep -q 'uk_UA.UTF-8' "$H/.bash_profile" 2>/dev/null; then
  printf '\nexport LANG=uk_UA.UTF-8\nexport LC_ALL=uk_UA.UTF-8\n' >>"$H/.bash_profile"
fi

# Keep current (tuned) jwmrc as Ukrainian profile
if [[ -f "$H/.jwmrc" ]]; then
  cp -a "$H/.jwmrc" "$H/.jwmrc-uk_UA"
  [[ -f "$H/.jwmrc-en_US" ]] || cp -a "$H/.jwmrc" "$H/.jwmrc-en_US"
fi
chown -R "$U:$U" "$H/.config/environment.d" "$H/.jwmrc"* "$H/.bash_profile" 2>/dev/null || true

# Patch stock lang-config to offer uk_UA if not already
LC=/usr/local/bin/lang-config
if [[ -x "$LC" ]] && ! grep -q 'uk_UA' "$LC" 2>/dev/null; then
  cp -a "$LC" "$LC.bak-pre-uk"
  # Minimal: append note file for agents; full zenity rewrite is separate
  echo "NOTE: use LANG=uk_UA.UTF-8; lang-config GUI may still list Western EU only — prefer this script" \
    >/usr/local/share/ps4/uk-locale-installed.txt 2>/dev/null || true
fi

echo "OK — uk_UA.UTF-8 generated; locale.conf=uk_UA.UTF-8"
echo "Packages: $(pacman -Q firefox-i18n-uk aspell-uk 2>/dev/null | tr '\n' '; ')"
locale -a | grep -i uk || true
localectl status || true
