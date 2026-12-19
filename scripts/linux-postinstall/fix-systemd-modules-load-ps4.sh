#!/bin/bash
# Fix "Failed to start Load Kernel Modules" on psxitarch. Root only.
# Cause: /etc/modules-load.d lists modules the PS4 kernel does not ship, or modules.dep is stale/corrupt.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

install -m755 "$0" /usr/local/sbin/ps4-fix-systemd-modules-load.sh 2>/dev/null || \
  cp -f "$0" /usr/local/sbin/ps4-fix-systemd-modules-load.sh 2>/dev/null || true

echo "=== fix-systemd-modules-load-ps4 $(date) ==="

mkdir -p /etc/modules-load.d /var/lib/ps4-linux-pro
BACKUP="/var/lib/ps4-linux-pro/modules-load.d.bak.$(date +%Y%m%d%H%M%S)"
mkdir -p "$BACKUP"

if compgen -G '/etc/modules-load.d/*' >/dev/null 2>&1; then
  cp -a /etc/modules-load.d/. "$BACKUP/" || true
  echo "backed up configs → $BACKUP"
fi

# Collect every requested module name (skip comments/empty).
mapfile -t WANTED < <(
  for f in /etc/modules-load.d/* /usr/lib/modules-load.d/*; do
    [[ -f "$f" ]] || continue
    awk '!/^[[:space:]]*(#|$)/ {print $1}' "$f" 2>/dev/null || true
  done | sort -u
)

KVER="$(uname -r)"
MODDIR="/lib/modules/$KVER"
echo "kernel=$KVER moddir=$MODDIR"

if [[ ! -d "$MODDIR" ]]; then
  echo "WARN: no $MODDIR — this kernel has no module tree; disable modules-load unit"
  mkdir -p /etc/systemd/system
  ln -sf /dev/null /etc/systemd/system/systemd-modules-load.service
  systemctl daemon-reload
  systemctl reset-failed systemd-modules-load.service 2>/dev/null || true
  echo "OK — systemd-modules-load masked (no modules for this bzImage)"
  exit 0
fi

# Refresh modules.dep if missing/empty (common after I/O corruption).
if [[ ! -s "$MODDIR/modules.dep" ]]; then
  echo "regenerating modules.dep…"
  depmod -a "$KVER" 2>&1 || true
fi

# Disable known-bad PS4 snippets (often request modules not in bzImage).
# Stock psxitarch: cryptmount.conf → dm-crypt+loop; bluez.conf → crypto_user.
for f in /etc/modules-load.d/cryptmount.conf \
         /usr/lib/modules-load.d/bluez.conf \
         /etc/modules-load.d/*.conf; do
  [[ -f "$f" ]] || continue
  base="$(basename "$f")"
  [[ "$base" == "zz-ps4-safe.conf" ]] && continue
  case "$f" in
    *.disabled-by-ps4-linux-pro) continue ;;
  esac
  mv -f "$f" "${f}.disabled-by-ps4-linux-pro" 2>/dev/null || true
  echo "disabled $f"
done

# Build a safe override: only keep modules that exist for this kernel.
SAFE="/etc/modules-load.d/zz-ps4-safe.conf"
: >"$SAFE"

loaded=0
skipped=0
for m in "${WANTED[@]:-}"; do
  [[ -n "$m" ]] || continue
  if modprobe -n -q "$m" 2>/dev/null; then
    echo "$m" >>"$SAFE"
    if modprobe "$m" 2>/dev/null; then
      echo "  load OK: $m"
      loaded=$((loaded + 1))
    else
      echo "  skip (modprobe fail): $m"
      # remove from safe list
      grep -vxF "$m" "$SAFE" >"${SAFE}.tmp" && mv "${SAFE}.tmp" "$SAFE" || true
      skipped=$((skipped + 1))
    fi
  else
    echo "  skip (not in this kernel): $m"
    skipped=$((skipped + 1))
  fi
done

systemctl daemon-reload
systemctl reset-failed systemd-modules-load.service 2>/dev/null || true
if systemctl start systemd-modules-load.service; then
  echo "OK — systemd-modules-load started (kept=$loaded skipped=$skipped)"
  systemctl status systemd-modules-load.service --no-pager -l | head -20
else
  echo "still failing — masking unit so boot is clean"
  systemctl status systemd-modules-load.service --no-pager -l | head -30 || true
  ln -sf /dev/null /etc/systemd/system/systemd-modules-load.service
  systemctl daemon-reload
  systemctl reset-failed systemd-modules-load.service 2>/dev/null || true
  echo "OK — unit masked; boot will no longer red-fail on Load Kernel Modules"
fi

echo "Backup of old configs: $BACKUP"
echo "Safe list: $SAFE"
echo "Reboot optional: systemctl reboot"
