#!/bin/bash
# Push Cursor User settings/keybindings from this Mac to PS4 (psxita).
# Does NOT touch auth tokens / state.vscdb.
# Usage: bash scripts/linux-postinstall/sync-cursor-settings-from-mac.sh [host]
set -euo pipefail
HOST="${1:-10.0.1.11}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/scripts/lib/repo-path.sh" 2>/dev/null || export PATH="$ROOT/tools/bin:$HOME/.local/bin:$PATH"

MAC_USER="${CURSOR_MAC_USER_DIR:-$HOME/Library/Application Support/Cursor/User}"
SETTINGS_SRC="${CURSOR_SETTINGS_SRC:-$ROOT/tmp/cursor-settings-ps4.json}"
KB_SRC="${CURSOR_KEYBINDINGS_SRC:-$ROOT/tmp/cursor-keybindings-ps4.json}"

if [[ ! -f "$SETTINGS_SRC" ]]; then
  echo "Missing $SETTINGS_SRC — prepare merged settings first" >&2
  exit 1
fi

echo "sync Cursor settings → root@$HOST (psxita)"
# Expect-based push (no sshpass)
B64_S=$(base64 -i "$SETTINGS_SRC" | tr -d '\n')
B64_K=$(base64 -i "$KB_SRC" | tr -d '\n')
export B64_S B64_K HOST
expect <<'EOF'
set timeout 60
set b64s $env(B64_S)
set b64k $env(B64_K)
set host $env(HOST)
spawn ssh -o StrictHostKeyChecking=no -o PreferredAuthentications=password -o PubkeyAuthentication=no -o ConnectTimeout=12 root@$host
expect -re "(?i)password:"
send "changeit\r"
expect -re {# ?$}
proc send_b64 {b64 path} {
  send "base64 -d > $path <<'B64'\r"
  expect -re {> ?$}
  set chunk 3000
  set len [string length $b64]
  set i 0
  while {$i < $len} {
    set end [expr {min($i+$chunk-1,$len-1)}]
    send -- "[string range $b64 $i $end]\r"
    set i [expr {$end+1}]
    expect -re {> ?$}
  }
  send "B64\r"
  expect -re {# ?$}
}
send_b64 $b64s /tmp/cursor-settings-ps4.json
send_b64 $b64k /tmp/cursor-keybindings-ps4.json
send "install -d -o psxita -g psxita /home/psxita/.config/Cursor/User; install -m644 -o psxita -g psxita /tmp/cursor-settings-ps4.json /home/psxita/.config/Cursor/User/settings.json; install -m644 -o psxita -g psxita /tmp/cursor-keybindings-ps4.json /home/psxita/.config/Cursor/User/keybindings.json; python3 -c 'import json; json.load(open(\"/home/psxita/.config/Cursor/User/settings.json\")); print(\"settings_ok\")'; grep -E 'colorTheme|iconTheme' /home/psxita/.config/Cursor/User/settings.json; echo SYNCED\r"
expect -re "SYNCED"
send "exit\r"
expect eof
EOF
echo "done"
