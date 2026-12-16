#!/usr/bin/env bash
# NEVER-AGAIN: blind mkdir on existing paths → HDMI "File exists".
# Unquoted case $* → ash "expecting )" on paint logs with parentheses.
#
# Every mkdir -p in overlays MUST be:
#   - inside ps4_ensure_dir / ps4_mkdir / ps4_mkdir_p, OR
#   - same-line guarded with [ -e / -d / -L ], OR
#   - the single create line inside those helpers ("$_d")
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
ROOT="$REPO/downloads/ps4-linux-baikal/overlays"
fail=0

is_guarded() {
  local line=$1
  # Same-line existence / helper guard
  [[ "$line" == *'[ -e '* ]] && return 0
  [[ "$line" == *'[ -d '* ]] && return 0
  [[ "$line" == *'[ -L '* ]] && return 0
  [[ "$line" == *'[[ -e '* ]] && return 0
  [[ "$line" == *'[[ -d '* ]] && return 0
  [[ "$line" == *'ps4_ensure_dir'* ]] && return 0
  [[ "$line" == *'ps4_mkdir'* ]] && return 0
  [[ "$line" == *'ps4_mkdir_p'* ]] && return 0
  [[ "$line" == *'ps4_ensure_file'* ]] && return 0
  [[ "$line" == *'ps4_ensure_node'* ]] && return 0
  [[ "$line" == *'ps4_ensure_parent'* ]] && return 0
  [[ "$line" == *'ps4_ensure_boot_tree'* ]] && return 0
  [[ "$line" == *'ps4_ensure_display_tree'* ]] && return 0
  # Canonical create inside ensure helper / fallback loop
  [[ "$line" == *'mkdir -p "$_d"'* ]] && return 0
  # Literal pattern — must not expand $_d under set -u
  [[ "$line" == *'mkdir -p '\''$_d'\'''* ]] && return 0
  return 1
}

scan_file() {
  local f=$1
  local lineno=0 line
  while IFS= read -r line || [[ -n "$line" ]]; do
    lineno=$((lineno + 1))
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ "$line" == *mkdir* ]] || continue

    # Bare mkdir /ps4hdd (Nazky) — HDMI "File exists" — always fail unless exist-guarded
    if echo "$line" | grep -qE 'mkdir([[:space:]]+-p)?[[:space:]]+/ps4hdd([[:space:]]|$)'; then
      if is_guarded "$line"; then
        continue
      fi
      echo "FAIL: $f:$lineno bare mkdir /ps4hdd (HDMI File exists):"
      echo "  $line"
      fail=1
      continue
    fi

    # mkdir -p or mkdir -m NNN -p
    echo "$line" | grep -qE 'mkdir([[:space:]]+-m[[:space:]]+[0-9]+)?[[:space:]]+-p' || continue

    if is_guarded "$line"; then
      continue
    fi

    echo "FAIL: $f:$lineno unguarded mkdir (use ps4_ensure_dir / [ -e ] || mkdir):"
    echo "  $line"
    fail=1
  done <"$f"
}

scan_case() {
  local f=$1
  local hits
  hits=$(grep -nE 'case[[:space:]]+\$\*[[:space:]]+in' "$f" 2>/dev/null || true)
  [[ -z "$hits" ]] && return 0
  while IFS= read -r h; do
    [[ -z "$h" ]] && continue
    if [[ "$h" != *'case "$*"'* ]]; then
      echo "FAIL: unquoted case \$* in $f:"
      echo "  $h"
      fail=1
    fi
  done <<<"$hits"
}

while IFS= read -r -d '' f; do
  scan_file "$f"
  scan_case "$f"
done < <(find "$ROOT/bin" -name '*.sh' -print0; find "$ROOT" -maxdepth 1 -name '*.snippet' -print0)

BP="$ROOT/bin/ps4-boot-paths.sh"
for need in 'ps4_ensure_dir()' 'ps4_mkdir()' 'ps4_ensure_file()' 'ps4_ensure_node()' '[ -e "$_d" ]'; do
  if ! grep -Fq "$need" "$BP"; then
    echo "FAIL: $BP missing: $need"
    fail=1
  fi
done

SPL="$ROOT/bin/ps4-init-splash.sh"
if ! grep -Fq 'case "$*" in' "$SPL"; then
  echo "FAIL: splash must use case \"\$*\" in"
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "FAIL — guardrails incomplete"
  exit 1
fi
echo "OK — exist-before-create + quoted case \$*"
exit 0
