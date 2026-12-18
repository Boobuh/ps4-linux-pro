#!/bin/sh
# NEVER-AGAIN (2026-12-18): auto LD_PRELOAD of libllvm_oldctor.so into Xorg
# wedged Xorg (xset q hang -> desktop-ensure 60s kill/relaunch loop on 3 boots).
# Any Xorg preload of libllvm_oldctor.so MUST stay gated behind explicit opt-in
# (ps4-want-llvm-oldctor-xorg) or be absent.
set -eu

REPO=$(cd "$(dirname "$0")/.." && pwd)
LAUNCH="$REPO/scripts/linux-postinstall/ps4-desktop-launch.sh"

if [ ! -f "$LAUNCH" ]; then
  echo "FAIL: missing $LAUNCH"
  exit 1
fi

# 1) If ps4-desktop-launch.sh mentions libllvm_oldctor.so, it must be gated by ps4-want-llvm-oldctor-xorg
if grep -q 'libllvm_oldctor\.so' "$LAUNCH"; then
  if ! grep -q 'ps4-want-llvm-oldctor-xorg' "$LAUNCH"; then
    echo "FAIL: $LAUNCH preloads libllvm_oldctor.so without ps4-want-llvm-oldctor-xorg opt-in guard"
    exit 1
  fi
  if grep -E '^[[:space:]]*if[[:space:]]+\[[[:space:]]+-f[[:space:]]+/usr/local/lib/libllvm_oldctor\.so[[:space:]]*\];' "$LAUNCH" >/dev/null 2>&1; then
    echo "FAIL: $LAUNCH still has unconditional [ -f /usr/local/lib/libllvm_oldctor.so ] check"
    exit 1
  fi
fi

# 2) Golden/failsafe copies must not unconditionally preload libllvm_oldctor.so into Xorg
for f in "$REPO"/assets/psxitarch-safe-default/sbin/ps4-desktop-launch.sh \
         "$REPO"/assets/psxitarch-safe-default/bin/ps4-desktop-launch.sh; do
  [ -f "$f" ] || continue
  if grep -q 'libllvm_oldctor\.so' "$f" && ! grep -q 'ps4-want-llvm-oldctor-xorg' "$f"; then
    echo "FAIL: $f preloads libllvm_oldctor.so without opt-in guard"
    exit 1
  fi
done

echo "OK — Xorg does not auto-preload libllvm_oldctor.so"
