#!/bin/bash
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# Enable Ethernet + Wi‑Fi profiles for psxitarch — FAIL-SAFE.
# If any global IPv4 already exists: only install unit files / drivers.
# Never pkill dhcpcd, never flush addrs, never nmcli-modify a live profile.
set -u
LOG=/tmp/ps4-dual-net.log
exec >>"$LOG" 2>&1
echo "=== enable-dual-net $(date -Is 2>/dev/null || date) ==="

# shellcheck source=/dev/null
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
for lib in "$SCRIPT_DIR/../lib/ps4-net-failsafe.sh" \
           /usr/local/lib/ps4-net-failsafe.sh \
           /ps4hdd/system/boot/ps4-net-failsafe.sh; do
  [[ -f "$lib" ]] && . "$lib" && break
done

umask 022
mount -o remount,rw,errors=continue / 2>/dev/null || true

install_unit() {
  local do_reload=${1:-1}
  install -d /usr/local/sbin /etc/systemd/system /etc/systemd/system/multi-user.target.wants
  DEST=/usr/local/sbin/enable-dual-net-ps4.sh
  SELF=$(readlink -f "$0" 2>/dev/null || echo "$0")
  DEST_R=$(readlink -f "$DEST" 2>/dev/null || echo "$DEST")
  if [[ -n "$SELF" && "$SELF" != "$DEST_R" ]]; then
    install -m 0755 "$0" "$DEST" 2>/dev/null || cp -f "$0" "$DEST"
    chmod 755 "$DEST"
  fi
  cat >/etc/systemd/system/ps4-dual-net.service <<'EOF'
[Unit]
Description=PS4 enable Ethernet + Wi-Fi on boot (fail-safe)
DefaultDependencies=no
After=local-fs.target
Wants=NetworkManager.service
Before=ps4-early-ssh.service sshd.service
[Service]
Type=oneshot
ExecStart=/usr/bin/sudo -n /usr/local/sbin/enable-dual-net-ps4.sh
RemainAfterExit=yes
TimeoutStartSec=45
SuccessExitStatus=0 1
[Install]
WantedBy=multi-user.target
EOF
  # NEVER-AGAIN: umask 000 → world-writable unit → PID1 HDMI spam
  chmod 644 /etc/systemd/system/ps4-dual-net.service 2>/dev/null || true
  ln -sf ../ps4-dual-net.service /etc/systemd/system/multi-user.target.wants/ps4-dual-net.service
  if [[ "$do_reload" == "1" ]]; then
    systemctl daemon-reload 2>/dev/null || true
    systemctl enable ps4-dual-net.service 2>/dev/null || true
  fi
}

# Boot-speed: already online → no modprobe / NM start / daemon-reload / nmcli.
_ps4_dual_net_online() {
  if command -v ps4_net_online_guard >/dev/null 2>&1 && ps4_net_online_guard; then
    return 0
  fi
  ip -4 -o addr show scope global 2>/dev/null | grep -q .
}
if _ps4_dual_net_online; then
  echo "FAILSAFE: global IPv4 present — unit files only (skip NM start/reload)"
  install_unit 0
  ip -4 -br addr 2>/dev/null || true
  echo "=== enable-dual-net done (failsafe online) ==="
  exit 0
fi

for m in mwifiex_pcie mwifiex cfg80211 mac80211; do
  modprobe "$m" 2>/dev/null || true
done

systemctl enable NetworkManager.service 2>/dev/null || true
systemctl start NetworkManager.service 2>/dev/null || true
# Unit disable for next boots only — NEVER --now / mask / pkill
systemctl disable dhcpcd.service 2>/dev/null || true

install_unit 1

nmcli networking on 2>/dev/null || true
nmcli radio wifi on 2>/dev/null || true

if command -v nmcli >/dev/null 2>&1; then
  # Ethernet profile (safe — usually no cable device on Pro neocine)
  if ! nmcli -t -f NAME connection show 2>/dev/null | grep -qx 'ps4-ethernet'; then
    nmcli connection add type ethernet con-name ps4-ethernet ifname '*' \
      ipv4.method auto ipv6.method ignore \
      connection.autoconnect yes connection.autoconnect-priority 100 \
      2>/dev/null || true
  fi

  while IFS=: read -r dev typ state _; do
    [[ "$typ" == "ethernet" ]] || continue
    [[ "$state" == "connected" || "$state" == "unavailable" ]] && continue
    echo "ethernet bring-up $dev state=$state"
    nmcli device set "$dev" managed yes 2>/dev/null || true
    nmcli device connect "$dev" 2>/dev/null || true
  done < <(nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device 2>/dev/null || true)

  # Wi‑Fi: NEVER nmcli connection modify on connected profiles (reconnects → kills SSH)
  while IFS=: read -r name uuid typ _; do
    [[ "$typ" == "802-11-wireless" || "$typ" == "wifi" ]] || continue
    # Only touch autoconnect flag if this profile is not active
    active=$(nmcli -t -f NAME connection show --active 2>/dev/null | grep -Fx "$name" || true)
    if [[ -n "$active" ]]; then
      echo "wifi profile $name ACTIVE — leave alone"
      continue
    fi
    nmcli connection modify "$uuid" connection.autoconnect yes \
      connection.autoconnect-priority 50 2>/dev/null || true
    echo "wifi profile $name autoconnect on (inactive)"
  done < <(nmcli -t -f NAME,UUID,TYPE connection show 2>/dev/null || true)

  while IFS=: read -r dev typ state _; do
    [[ "$typ" == "wifi" ]] || continue
    if [[ "$state" == "connected" ]]; then
      echo "wifi $dev already connected — leave alone"
      continue
    fi
    nmcli device set "$dev" managed yes 2>/dev/null || true
    nmcli device connect "$dev" 2>/dev/null || true
  done < <(nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device 2>/dev/null || true)
fi

# dhcpcd only if NM missing AND no IPv4 yet
if ! command -v nmcli >/dev/null 2>&1 && command -v dhcpcd >/dev/null 2>&1; then
  if ! ip -4 -o addr show scope global 2>/dev/null | grep -q .; then
    for path in /sys/class/net/*; do
      iface=${path##*/}
      [[ "$iface" == "lo" ]] && continue
      ip link set "$iface" up 2>/dev/null || true
      dhcpcd -b -q "$iface" 2>/dev/null || true
    done
  fi
fi

echo "=== interfaces ==="
ip -br link 2>/dev/null || true
ip -4 -br addr 2>/dev/null || true
nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device 2>/dev/null || true
echo "=== enable-dual-net done ==="
exit 0
