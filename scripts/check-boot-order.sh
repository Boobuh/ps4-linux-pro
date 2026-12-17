#!/usr/bin/env bash
# Enforce overlays/PS4-BOOT-ORDER as the ONLY boot-order definition.
# Consumers (sync sanitize, snippet, Arch units, launcher P0) must cite markers —
# never invent a parallel phase list in comments/docs/linters.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SOT="$REPO/downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER"
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
SYNC="$REPO/tools/ps4-linux-sync.swift"
LAUNCH="$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxBootConfig.cpp"
LAUNCH_LITE="$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxBootConfigLite.cpp"
CPIO=${1:-"$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz"}
fail=0

die() { echo "FAIL: $*"; fail=1; }
ok() { echo "OK: $*"; }

[[ -f "$SOT" ]] || { echo "FAIL: missing SoT $SOT"; exit 1; }

# Parse phase IDs from SoT (lines starting with P[0-9]) — no mapfile (macOS bash 3.2)
PHASES=()
while IFS= read -r _ph; do
  [[ -n "$_ph" ]] && PHASES+=("$_ph")
done < <(grep -E '^P[0-9]+[[:space:]]*\|' "$SOT" | sed -E 's/^([^|]+).*/\1/' | tr -d ' ')
((${#PHASES[@]} >= 8)) || die "SoT must define P0–P7 (got ${#PHASES[@]}: ${PHASES[*]})"
ok "SoT phases: ${PHASES[*]}"

# Sync must point at SoT and inject P1/P2/P3 markers
grep -q 'overlays/PS4-BOOT-ORDER' "$SYNC" || die "sync.swift missing pointer to overlays/PS4-BOOT-ORDER"
grep -q 'PS4_BOOT_ORDER:P1' "$SYNC" || die "sync.swift missing PS4_BOOT_ORDER:P1 inject"
grep -q 'PS4_BOOT_ORDER:P2' "$SYNC" || die "sync.swift missing PS4_BOOT_ORDER:P2 inject"
grep -q 'PS4_BOOT_ORDER:P3' "$SYNC" || die "sync.swift missing PS4_BOOT_ORDER:P3 unlock marker"
ok "sync.swift cites SoT + injects P1–P3"

# Snippet: P4 (post-UFS) + P5 (heal/switch_root) + Arch P6 After= chain
grep -q 'PS4_BOOT_ORDER:P4' "$SNIP" || die "snippet missing PS4_BOOT_ORDER:P4"
grep -q 'PS4_BOOT_ORDER:P5' "$SNIP" || die "snippet missing PS4_BOOT_ORDER:P5"
grep -q 'PS4_BOOT_ORDER:P6' "$SNIP" || die "snippet missing PS4_BOOT_ORDER:P6 (Arch early)"
grep -q 'PS4_BOOT_ORDER:P7' "$SNIP" || die "snippet missing PS4_BOOT_ORDER:P7 (desktop)"
# Arch unit dependency order: ensure-ttys → hush → (splash anim | prep) → desktop
if ! grep -A8 'ps4-hush-console.service <<' "$SNIP" | grep -q 'After=.*ps4-ensure-ttys'; then
  die "ps4-hush-console.service must After=ps4-ensure-ttys (P6)"
fi
# Splash may be masked in logs; when written, must After=hush
if grep -q "ps4-boot-splash.service <<" "$SNIP"; then
  if ! grep -A8 'ps4-boot-splash.service <<' "$SNIP" | grep -q 'After=.*ps4-hush-console'; then
    die "ps4-boot-splash.service must After=ps4-hush-console (P6)"
  fi
fi
# Current SoT: desktop.service often masked; prep + getty/launch owns X+WM
if grep -q "ps4-desktop-prep.service <<" "$SNIP"; then
  if ! grep -A8 'ps4-desktop-prep.service <<' "$SNIP" | grep -q 'After=.*ps4-ensure-ttys'; then
    die "ps4-desktop-prep.service must After=ps4-ensure-ttys (P6/P7)"
  fi
  if ! grep -A8 'ps4-desktop-prep.service <<' "$SNIP" | grep -q 'After=.*ps4-hush-console'; then
    die "ps4-desktop-prep.service must After=ps4-hush-console (P6/P7)"
  fi
elif grep -q "ps4-desktop.service <<" "$SNIP"; then
  if ! grep -A6 'ps4-desktop.service <<' "$SNIP" | grep -q 'After=.*ps4-ensure-ttys'; then
    die "ps4-desktop.service must After=ps4-ensure-ttys (P6/P7)"
  fi
  if ! grep -A6 'ps4-desktop.service <<' "$SNIP" | grep -q 'After=.*ps4-hush-console'; then
    die "ps4-desktop.service must After=ps4-hush-console (P6/P7)"
  fi
else
  die "snippet missing ps4-desktop-prep.service or ps4-desktop.service (P7)"
fi
ok "snippet P4–P7 + Arch After= chain"

# Launcher P0: BootDisplayMode owns bootargs; LinuxBootConfig must cite SoT + not embed acpi=off
BDM="$REPO/ps4-linux-launcher-app/linux-loader/src/BootDisplayMode.cpp"
[[ -f "$BDM" ]] || die "missing BootDisplayMode.cpp (P0 bootargs SoT)"
grep -q 'acpi=noirq' "$BDM" || die "BootDisplayMode.cpp missing acpi=noirq (P0 MUST)"
if grep -nE '"[^"]*acpi=off|"[^"]*pci=noacpi' "$BDM" >/dev/null 2>&1; then
  die "BootDisplayMode.cpp still embeds acpi=off/pci=noacpi in bootargs string"
fi
for f in "$LAUNCH" "$LAUNCH_LITE"; do
  [[ -f "$f" ]] || continue
  grep -qE 'PS4-BOOT-ORDER|PS4_BOOT_ORDER|BootDisplayMode' "$f" \
    || die "$(basename "$f") missing SoT pointer (P0 — cite PS4-BOOT-ORDER or BootDisplayMode)"
  if grep -nE '"[^"]*acpi=off|"[^"]*pci=noacpi' "$f" >/dev/null 2>&1; then
    die "$(basename "$f") still embeds acpi=off/pci=noacpi in bootargs string"
  fi
done
ok "launcher BuildBootargs P0 cites SoT"

# Dual-slot bootargs must never diverge on required HDMI tokens (FTP live check optional)
if grep -q 'Dual-slot identical bootargs' "$SYNC" || grep -q 'ftp-dual-slot' "$SYNC"; then
  ok "sync forces dual-slot identical bootargs"
else
  die "sync.swift missing dual-slot identical bootargs writer ( /data vs /user diverge )"
fi

# check-initramfs must defer to SoT (no parallel "Canonical order" as authority)
if grep -q 'Canonical order' "$REPO/scripts/check-initramfs-no-sys-spam.sh"; then
  grep -q 'PS4-BOOT-ORDER' "$REPO/scripts/check-initramfs-no-sys-spam.sh" \
    || die "check-initramfs still has Canonical order without pointing at PS4-BOOT-ORDER"
fi
ok "initramfs checker references SoT"

# Packed initramfs (if present): markers must appear in ascending phase order
if [[ -f "$CPIO" ]]; then
  BOTMP=$(mktemp -d)
  gzip -dc "$CPIO" | (cd "$BOTMP" && cpio -id init 2>/dev/null) || true
  if [[ -f "$BOTMP/init" ]]; then
    export CHECK_BOOT_ORDER_INIT="$BOTMP/init"
    python3 - <<'PY' || fail=1
import os, re, sys
from pathlib import Path
text = Path(os.environ["CHECK_BOOT_ORDER_INIT"]).read_text()
want = ["P1", "P2", "P3", "P4", "P5"]
pos = {}
for p in want:
    m = re.search(rf"PS4_BOOT_ORDER:{p}\b", text)
    if not m:
        print(f"FAIL: packed /init missing # PS4_BOOT_ORDER:{p}")
        sys.exit(1)
    pos[p] = m.start()
ordered = sorted(want, key=lambda p: pos[p])
if ordered != want:
    print(f"FAIL: packed /init marker order {ordered} != {want}")
    sys.exit(1)
print(f"OK: packed /init markers in order {[f'{p}@{pos[p]}' for p in want]}")
PY
  else
    die "could not extract /init from $CPIO"
  fi
  rm -rf "$BOTMP"
else
  echo "SKIP: no packed initramfs at $CPIO (markers checked in sources only)"
fi

# Docs postmortem must point at SoT (not be a second authority)
POST="$REPO/docs/PS4-NOSIGNAL-POSTMORTEM-2026-12-15.md"
if [[ -f "$POST" ]]; then
  grep -q 'PS4-BOOT-ORDER' "$POST" || die "postmortem missing pointer to overlays/PS4-BOOT-ORDER"
  ok "postmortem cites SoT"
fi

if ((fail)); then
  echo "BOOT-ORDER REGRESSION FAILED — update overlays/PS4-BOOT-ORDER then consumers"
  exit 1
fi
echo "OK — single boot-order SoT enforced"
exit 0
