#!/usr/bin/env bash
# Live relative progress for PS4 neocine+MTS kernel build (Mac-side; no `watch` needed).
set -euo pipefail
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
HOST="${PS4_SSH_HOST:-psxita@10.0.1.11}"
INTERVAL="${1:-5}"

ssh_opts=(-o ConnectTimeout=12 -o BatchMode=yes -o StrictHostKeyChecking=accept-new)
[[ -f "$KEY" ]] && ssh_opts+=(-i "$KEY")

remote='bash /tmp/ps4-kbuild-progress.sh 2>/dev/null || bash -s'
remote_fallback=$(cat <<'R'
K=/ps4hdd/build/neocine-mts-kernel
LOG=/ps4hdd/build/neocine-mts-build.log
objs=$(find "$K" -name "*.o" ! -path "*/scripts/*" ! -path "*/tools/*" 2>/dev/null | wc -l)
TARGET=5500
pct=$(( objs * 100 / TARGET )); [[ $pct -gt 99 ]] && pct=99
if grep -q BZIMAGE_DONE "$LOG" 2>/dev/null; then pct=100; stage=DONE
elif [[ -f $K/arch/x86/boot/bzImage ]]; then pct=95; stage=bzImage
elif [[ -f $K/vmlinux ]]; then pct=90; stage=vmlinux
else stage=compile; fi
last=$(tail -1 "$LOG" 2>/dev/null | sed "s/^ *//")
echo "$(date +%H:%M:%S) ~${pct}% objs=$objs/$TARGET stage=$stage | $last"
R
)

# ensure helper exists on PS4
ssh "${ssh_opts[@]}" "$HOST" "test -x /tmp/ps4-kbuild-progress.sh" 2>/dev/null || \
  ssh "${ssh_opts[@]}" "$HOST" "cat > /tmp/ps4-kbuild-progress.sh && chmod +x /tmp/ps4-kbuild-progress.sh" <<<"$remote_fallback"

echo "Polling $HOST every ${INTERVAL}s (Ctrl-C to stop)"
while true; do
  line=$(ssh "${ssh_opts[@]}" "$HOST" 'bash /tmp/ps4-kbuild-progress.sh' 2>/dev/null || echo "$(date +%H:%M:%S) (ssh failed)")
  printf '\r\033[K%s' "$line"
  echo "$line" | grep -q 'stage=DONE' && { echo; echo "Build finished."; exit 0; }
  sleep "$INTERVAL"
done
