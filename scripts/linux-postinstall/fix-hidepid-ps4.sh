#!/usr/bin/env bash
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# Fix boot/mount error: bad value for 'hidepid'
#
# PS4 neocine kernel is 5.4.x — it only accepts hidepid=0|1|2.
# Newer systemd/units often remount /proc with hidepid=invisible (needs ≥5.8)
# or hidepid=noaccess, which yields: bad value for 'hidepid'.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

echo "=== fix-hidepid $(date) uname=$(uname -r) ==="

# 1) Strip hidepid* from fstab proc lines
if [[ -f /etc/fstab ]]; then
  cp -a /etc/fstab "/etc/fstab.bak-hidepid-$(date +%Y%m%d%H%M%S)"
  # Remove hidepid=… and gid=proc (often paired) from any mount options
  sed -i -E \
    -e 's/(^|[[:space:]])hidepid=[^[:space:],]+,?/\1/g' \
    -e 's/,hidepid=[^[:space:],]+//g' \
    -e 's/(^|[[:space:]])gid=proc,?/\1/g' \
    -e 's/,gid=proc//g' \
    /etc/fstab
  # Ensure a simple /proc line exists (optional; systemd also mounts /proc)
  if ! grep -qE '^[[:space:]]*proc[[:space:]]+/proc[[:space:]]' /etc/fstab; then
    echo 'proc  /proc  proc  nosuid,nodev,noexec  0  0' >>/etc/fstab
  fi
fi

# 2) Disable ProtectProc=invisible on units that remount /proc that way
install -d /etc/systemd/system/user@.service.d
cat >/etc/systemd/system/user@.service.d/00-no-hidepid.conf <<'EOF'
[Service]
# Kernel 5.4 cannot apply hidepid=invisible from ProtectProc=invisible
ProtectProc=default
EOF

for unit in systemd-logind.service systemd-udevd.service systemd-resolved.service \
            systemd-networkd.service systemd-timesyncd.service systemd-hostnamed.service \
            systemd-localed.service systemd-timedated.service systemd-userdbd.service; do
  install -d "/etc/systemd/system/${unit}.d"
  cat >"/etc/systemd/system/${unit}.d/00-no-hidepid.conf" <<'EOF'
[Service]
ProtectProc=default
EOF
done

# Catch-all: every system/user service drop-in (neocine 5.4)
install -d /etc/systemd/system/service.d /etc/systemd/user/service.d
cat >/etc/systemd/system/service.d/00-ps4-no-hidepid.conf <<'EOF'
[Service]
ProtectProc=default
EOF
cat >/etc/systemd/user/service.d/00-ps4-no-hidepid.conf <<'EOF'
[Service]
ProtectProc=default
EOF
chmod 644 /etc/systemd/system/service.d/00-ps4-no-hidepid.conf \
          /etc/systemd/user/service.d/00-ps4-no-hidepid.conf 2>/dev/null || true

# 3) If a custom proc.mount exists with bad options, neutralize it
if [[ -f /etc/systemd/system/proc.mount ]]; then
  cp -a /etc/systemd/system/proc.mount "/etc/systemd/system/proc.mount.bak-hidepid"
  sed -i -E 's/hidepid=[^[:space:],]+/?/g; s/hidepid=\?//g' /etc/systemd/system/proc.mount || true
  if grep -q hidepid /etc/systemd/system/proc.mount; then
    echo "Masking broken /etc/systemd/system/proc.mount"
    systemctl mask proc.mount 2>/dev/null || mv -f /etc/systemd/system/proc.mount /etc/systemd/system/proc.mount.disabled
  fi
fi

# 4) Live remount /proc without hidepid (best-effort)
mount -o remount,nosuid,nodev,noexec /proc 2>/dev/null || \
  mount -o remount /proc 2>/dev/null || true

systemctl daemon-reload 2>/dev/null || true

echo "OK — hidepid cleared for kernel $(uname -r). Reboot once if the message was at boot."
grep -n hidepid /etc/fstab /etc/systemd/system/proc.mount 2>/dev/null || echo "(no hidepid left in fstab/proc.mount)"
