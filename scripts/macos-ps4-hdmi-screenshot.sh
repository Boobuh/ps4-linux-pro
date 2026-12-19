#!/usr/bin/env bash
# Pull an HDMI/desktop PNG from PS4 Arch via SSH (no manual scp path).
#
# Usage:
#   bash scripts/macos-ps4-hdmi-screenshot.sh [host] [out.png]
#
# One-time on console (SSH as root):
#   sudo bash /usr/local/sbin/install-hdmi-screenshot-deps-ps4.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/scripts/lib/repo-path.sh" 2>/dev/null || export PATH="$ROOT/tools/bin:$HOME/.local/bin:$PATH"

HOST="${1:-${PS4_SSH_HOST:-10.0.1.7}}"
OUT="${2:-$ROOT/tmp/ps4-hdmi-screenshot.png}"
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
export PS4_SSH_USER="${PS4_SSH_USER:-psxita}"
SSH=(ssh -i "$KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=15)

if ! "${SSH[@]}" "psxita@$HOST" 'test -x /usr/local/bin/ps4-hdmi-screenshot-user.sh || command -v import || command -v scrot' 2>/dev/null; then
  echo "Console missing screenshot tools — installing (needs sudo on PS4)…" >&2
  scp -i "$KEY" -o StrictHostKeyChecking=no \
    "$ROOT/scripts/linux-postinstall/install-hdmi-screenshot-deps-ps4.sh" \
    "$ROOT/scripts/linux-postinstall/ps4-hdmi-screenshot-user.sh" \
    "$ROOT/scripts/linux-postinstall/ps4-hdmi-screenshot.sh" \
    "psxita@$HOST:/tmp/" 
  "${SSH[@]}" "psxita@$HOST" 'sudo bash /tmp/install-hdmi-screenshot-deps-ps4.sh'
fi

swift "$ROOT/tools/ps4-linux-remote.swift" screenshot --host "$HOST" "$OUT"
ls -la "$OUT"
echo "saved: $OUT"