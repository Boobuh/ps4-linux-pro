#!/usr/bin/env bash
# NEVER-AGAIN 2026-12-15: missing fi → ash EOF → kill init → Kernel panic.
# Validates overlay snippet + packed initramfs /init with dash -n and if/fi balance.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
IMG="$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz"
DASH=$(command -v dash || true)
[[ -n "$DASH" ]] || DASH=/bin/dash
[[ -x "$DASH" ]] || DASH=/bin/sh
fail=0

balance_py() {
  python3 - "$1" <<'PY'
import re
import sys
from pathlib import Path
path = Path(sys.argv[1])
lines = path.read_text(errors="replace").splitlines()
stack = []
heredoc = None
errors = []
for i, line in enumerate(lines, 1):
    if heredoc is not None:
        if line == heredoc or line.lstrip("\t") == heredoc:
            heredoc = None
        continue
    if "<<" in line and not line.strip().startswith("#"):
        rest = line[line.rfind("<<") + 2 :].strip()
        if rest.startswith("-"):
            rest = rest[1:].strip()
        delim = (rest.split() or [""])[0].strip("'\"")
        if delim and all(c.isalnum() or c in "_-" for c in delim):
            heredoc = delim
            continue
    s = line.strip()
    if not s or s.startswith("#"):
        continue
    if s.startswith("case ") or s == "case":
        # one-liner only when esac keyword appears on same line
        if re.search(r"\besac\b", s):
            continue
        stack.append(("case", i, line[:100]))
    elif s == "esac" or s.startswith("esac;") or s.startswith("esac "):
        while stack and stack[-1][0] != "case":
            errors.append(f"unclosed {stack[-1][0]} before esac at {i} (opened {stack[-1][1]})")
            stack.pop()
        if stack and stack[-1][0] == "case":
            stack.pop()
        else:
            errors.append(f"esac without case at {i}")
    elif s.startswith("if ") or s == "if":
        # one-liner only when both then and fi keywords are on this line
        if re.search(r"\bthen\b", s) and re.search(r"\bfi\b", s):
            continue
        stack.append(("if", i, line[:100]))
    elif s.startswith("elif "):
        if not stack or stack[-1][0] != "if":
            errors.append(f"elif without if at {i}")
    elif s == "else" or s.startswith("else;"):
        if not stack or stack[-1][0] != "if":
            errors.append(f"else without if at {i}")
    elif s == "fi" or s.startswith("fi;") or s.startswith("fi "):
        if not stack or stack[-1][0] != "if":
            errors.append(f"fi without if at {i}")
        else:
            stack.pop()
    elif s.startswith("for ") or s.startswith("while ") or s.startswith("until "):
        if re.search(r"\bdo\b", s) and re.search(r"\bdone\b", s):
            continue
        stack.append(("loop", i, line[:100]))
    elif s == "done" or s.startswith("done;") or s.startswith("done "):
        if not stack or stack[-1][0] != "loop":
            errors.append(f"done without loop at {i}")
        else:
            stack.pop()
for kind, i, l in stack:
    errors.append(f"unclosed {kind} at line {i}: {l}")
if errors:
    print(f"FAIL balance: {path}")
    for e in errors[:30]:
        print(" ", e)
    sys.exit(1)
print(f"OK balance: {path}")
PY
}

check_file() {
  local f=$1 label=$2
  [[ -f "$f" ]] || { echo "SKIP $label (missing $f)"; return 0; }
  echo "=== $label ==="
  if ! "$DASH" -n "$f" 2>/tmp/ps4-ash-n.err; then
    echo "FAIL: $DASH -n ($label)"
    cat /tmp/ps4-ash-n.err
    fail=1
  else
    echo "OK $DASH -n"
  fi
  if ! balance_py "$f"; then
    fail=1
  fi
}

# Snippet must parse as a script body
TMP=$(mktemp)
trap 'rm -f "$TMP" /tmp/ps4-ash-n.err' EXIT
{
  echo '#!/bin/sh'
  cat "$SNIP"
  echo
  echo 'true'
} >"$TMP"
check_file "$TMP" "overlay init-auto-install.snippet"

# Packed init (if present)
if [[ -f "$IMG" ]]; then
  TDIR=$(mktemp -d)
  trap 'rm -rf "$TDIR"; rm -f "$TMP" /tmp/ps4-ash-n.err' EXIT
  gzip -dc "$IMG" | (cd "$TDIR" && cpio -id init 2>/dev/null)
  check_file "$TDIR/init" "initramfs /init"
  # Structural never-again gates
  if ! grep -qE '^emount /proc /sys' "$TDIR/init"; then
    echo "FAIL: /init missing emount /proc /sys"
    fail=1
  fi
  if ! grep -qE '^emount /dev$' "$TDIR/init" && ! grep -qE '^emount /dev ' "$TDIR/init"; then
    echo "FAIL: /init missing emount /dev"
    fail=1
  fi
  if ! grep -q 'InitializeBusybox' "$TDIR/init"; then
    echo "FAIL: /init missing InitializeBusybox (Nazky head truncated)"
    fail=1
  fi
fi

# Critical overlay ash helpers
for f in \
  "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-boot-paths.sh" \
  "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-boot-handler.sh" \
  "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-init-splash.sh" \
  "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-e2fsck-arch.sh" \
  "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-hush-console.sh" \
  "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-boot-watchdog.sh"
do
  [[ -f "$f" ]] || continue
  check_file "$f" "$(basename "$f")"
done

if ((fail)); then
  echo "check-init-ash-syntax FAILED — fix before sync/prepare (would Kernel panic)"
  exit 1
fi
echo "OK — ash syntax + if/fi balance"
