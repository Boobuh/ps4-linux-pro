#!/bin/bash
# PS4 net fail-safe helpers — source from boot/heal scripts.
# RULE: never drop a working IPv4 / Wi‑Fi / SSH path. Config-only when online.
#
# Forbidden (caused outages Dec 2026):
#   pkill/killall dhcpcd|NetworkManager|wpa_supplicant|dhclient
#   systemctl mask dhcpcd|NetworkManager
#   systemctl stop NetworkManager|wpa_supplicant|dhcpcd  (while online)
#   ip addr flush … on an iface that already has global IPv4
#   nmcli connection modify … on a profile that is currently connected
#     (ipv6.method / method changes force reconnect → SSH dies)
#   nmcli device disconnect / networking off / radio wifi off
#   pacman -Sy / -Syu inside heal or early boot units

ps4_net_has_global_v4() {
  ip -4 -o addr show scope global 2>/dev/null | grep -q .
}

ps4_net_iface_has_v4() {
  local iface=$1
  [[ -n "$iface" ]] || return 1
  ip -4 -o addr show dev "$iface" scope global 2>/dev/null | grep -q .
}

# True if we should NOT touch live networking (already online).
ps4_net_online_guard() {
  ps4_net_has_global_v4
}

ps4_net_refuse_destructive() {
  # No-op markers for greppable policy in scripts
  :
}
