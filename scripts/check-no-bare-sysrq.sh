#!/usr/bin/env bash
# Never-again: bare >/proc/sysrq* or >/proc/sys/kernel/sysrq causes HDMI
# "can't create … nonexistent directory" (ash ignores 2>/dev/null for that).
#
# Usage:
#   bash scripts/check-no-bare-sysrq.sh [path…]
#   bash scripts/check-no-bare-sysrq.sh   # overlays + postinstall + built init
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)

paths=("$@")
TMP=""
cleanup() {
  if [[ -n "${TMP:-}" && -d "$TMP" ]]; then
    rm -rf "$TMP"
  fi
  return 0
}
trap cleanup EXIT

if [[ ${#paths[@]} -eq 0 ]]; then
  paths=(
    "$REPO/downloads/ps4-linux-baikal/overlays/bin"
    "$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
    "$REPO/scripts/linux-postinstall"
  )
  if [[ -f "$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz" ]]; then
    TMP=$(mktemp -d)
    gzip -dc "$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz" \
      | (cd "$TMP" && cpio -id init 'bin/ps4-*.sh' 2>/dev/null || true)
    paths+=("$TMP/init" "$TMP/bin")
  fi
fi

fail=0
hits=0

scan_file() {
  local f=$1
  [[ -f "$f" ]] || return 0
  local base
  base=$(basename "$f")
  [[ "$base" == "ps4-orbis-reboot.sh" ]] && return 0
  [[ "$base" == "check-no-bare-sysrq.sh" ]] && return 0

  local line num body trimmed
  while IFS= read -r line; do
    num=${line%%:*}
    body=${line#*:}
    trimmed=${body#"${body%%[![:space:]]*}"}
    [[ "$trimmed" == \#* ]] && continue
    if ! echo "$body" | grep -qE '>/proc/sysrq-trigger|>/proc/sys/kernel/sysrq'; then
      continue
    fi
    # Same-line existence guard is OK
    if echo "$body" | grep -qE '\[\[?[[:space:]]+-e[[:space:]]+/proc/(sysrq-trigger|sys/kernel/sysrq)'; then
      continue
    fi
    if echo "$body" | grep -q 'ps4-orbis-reboot'; then
      continue
    fi
    echo "FAIL: unguarded sysrq redirect $f:$num"
    echo "  $body"
    fail=1
    hits=$((hits + 1))
  done < <(grep -nE '>/proc/sysrq-trigger|>/proc/sys/kernel/sysrq' "$f" 2>/dev/null || true)
}

for p in "${paths[@]}"; do
  if [[ -f "$p" ]]; then
    scan_file "$p"
  elif [[ -d "$p" ]]; then
    while IFS= read -r -d '' f; do
      scan_file "$f"
    done < <(find "$p" -type f \( -name '*.sh' -o -name 'init' -o -name '*.snippet' \) -print0 2>/dev/null)
  fi
done

if [[ "$fail" -ne 0 ]]; then
  echo "BARE SYSRQ REGRESSION FAILED ($hits hits) — use ps4-orbis-reboot.sh or [ -e path ] && printf"
  exit 1
fi
echo "OK — no unguarded /proc/sysrq redirects in scanned paths"
exit 0
