#!/usr/bin/env bash
# Unit tests for check-no-bare-sysrq.sh (fixture pass + fail).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
CHECK="$REPO/scripts/check-no-bare-sysrq.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# --- fixture: BAD (must fail) ---
cat >"$TMP/bad.sh" <<'EOF'
#!/bin/sh
sync
echo 1 >/proc/sys/kernel/sysrq 2>/dev/null || true
echo b >/proc/sysrq-trigger 2>/dev/null || true
EOF

if bash "$CHECK" "$TMP/bad.sh"; then
  echo "TEST FAIL: expected check to reject bad.sh"
  exit 1
fi
echo "OK: rejects bare echo >/proc/sysrq*"

# --- fixture: GOOD (must pass) ---
cat >"$TMP/good.sh" <<'EOF'
#!/bin/sh
[ -e /proc/sys/kernel/sysrq ] && printf '1' >/proc/sys/kernel/sysrq || true
[ -e /proc/sysrq-trigger ] && printf 'b' >/proc/sysrq-trigger || true
[ -x /bin/ps4-orbis-reboot.sh ] && /bin/ps4-orbis-reboot.sh || true
EOF

if ! bash "$CHECK" "$TMP/good.sh"; then
  echo "TEST FAIL: expected check to accept good.sh"
  exit 1
fi
echo "OK: accepts guarded redirects + helper"

# --- fixture: comment-only mention (must pass) ---
cat >"$TMP/comment.sh" <<'EOF'
#!/bin/sh
# NEVER: echo b >/proc/sysrq-trigger
true
EOF
if ! bash "$CHECK" "$TMP/comment.sh"; then
  echo "TEST FAIL: comments should be ignored"
  exit 1
fi
echo "OK: ignores comments"

echo "ALL test-no-bare-sysrq PASSED"
exit 0
