#!/usr/bin/env bash
# Regression: initramfs boot ORDER + no bare /proc|/sys redirects (HDMI ash spam).
#
# Boot order authority: downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER
# (P1→P2→P3→P4). This script verifies packed init matches that SoT — do not
# redefine phases here. Also see scripts/check-boot-order.sh.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
CPIO=${1:-"$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz"}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
gzip -dc "$CPIO" | (cd "$TMP" && cpio -id init 'bin/ps4-*.sh' etc/ps4-splash 'lib/firmware/edid/*' 'lib/firmware/regulatory.db*' 2>/dev/null)

fail=0
export CHECK_INIT_TMP="$TMP"
python3 - <<'PY'
from pathlib import Path
import os, sys
t = Path(os.environ["CHECK_INIT_TMP"]).joinpath("init").read_text().splitlines()

def first(pred):
    for i, line in enumerate(t, 1):
        s = line.strip()
        if s.startswith("#"):
            continue
        if pred(s):
            return i
    return None

em_proc = first(lambda s: s.startswith("emount /proc"))
em_dev = first(lambda s: s.startswith("emount /dev"))
ufs = first(lambda s: "mount -t ufs" in s and "ps4hdd" in s)
hush = [i for i, l in enumerate(t, 1) if "ps4-hush-console.sh" in l and not l.strip().startswith("#")
        and "/bin/ps4-hush-console.sh" in l and "cat >" not in l and "ExecStart" not in l and "chmod" not in l and "ln -sf" not in l]
fill = [i for i, l in enumerate(t, 1) if "ps4-init-splash.sh" in l and " fill" in l and not l.strip().startswith("#")]
once = [i for i, l in enumerate(t, 1) if "ps4-init-splash.sh" in l and " once" in l and not l.strip().startswith("#")]
anim = [i for i, l in enumerate(t, 1) if "ps4-init-splash.sh" in l and " animate" in l and not l.strip().startswith("#")]
ssh  = [i for i, l in enumerate(t, 1) if "ps4-initramfs-ssh.sh" in l and not l.strip().startswith("#")
        and "/bin/ps4-initramfs-ssh.sh" in l and "echo $!" not in l and "if [" not in l]
clears = [i for i, l in enumerate(t, 1) if l.strip() == "clear"]

fails = []
if not em_proc:
    fails.append("no emount /proc /sys")
if not em_dev:
    fails.append("no emount /dev")
if not ufs:
    fails.append("no UFS /ps4hdd mount")

# No hush/splash before emount /proc
for i, line in enumerate(t, 1):
    s = line.strip()
    if s.startswith("#") or not em_proc or i >= em_proc:
        continue
    if "ps4-hush-console.sh" in s or "ps4-init-splash.sh" in s:
        fails.append(f"pre-emount invoke @{i}: {s}")

# fill only after emount /dev, before UFS
if not fill:
    fails.append("missing splash fill")
elif em_dev and fill[0] < em_dev:
    fails.append(f"fill @{fill[0]} before emount /dev @{em_dev}")
elif ufs and fill[0] > ufs:
    fails.append(f"fill @{fill[0]} after UFS @{ufs} (must paint before HDD)")

# animate must start BEFORE UFS (display-first during sleep/cryptsetup)
early_anim = [i for i in anim if ufs and i < ufs]
if not early_anim:
    fails.append("missing early animate after emount /dev (before UFS)")
elif fill and early_anim[0] < fill[0]:
    fails.append(f"early animate @{early_anim[0]} before fill @{fill[0]}")

# once+animate also after UFS (restart with HDD frames)
post_once = [i for i in once if ufs and i > ufs]
post_anim = [i for i in anim if ufs and i > ufs]
if not post_once:
    fails.append("missing splash once after UFS")
if not post_anim:
    fails.append("missing splash animate restart after UFS")

# Baked splash assets required in initramfs
splash_dir = Path(os.environ["CHECK_INIT_TMP"]) / "etc" / "ps4-splash"
baked = list(splash_dir.glob("*.fbraw")) if splash_dir.is_dir() else []
if len(baked) < 2:
    fails.append(f"missing baked /etc/ps4-splash fbraw (found {len(baked)}) — display-first requires blue+frames")

# NEVER start initramfs SSH/dropbear during boot
if ssh:
    fails.append(f"FORBIDDEN initramfs-ssh invoke @{ssh[0]} — no SSH during boot")

# hush must exist after emount /proc and before UFS
if not any(em_proc and i > em_proc and (not ufs or i < ufs) for i in hush):
    fails.append("no hush between emount /proc and UFS")

# Exactly one fill in the early (pre-UFS) window
early_fills = [i for i in fill if ufs and i < ufs]
if len(early_fills) != 1:
    fails.append(f"expected exactly 1 pre-UFS fill, got {early_fills}")

# Duplicate early printk-quiet markers (leftover double-inject)
markers = [i for i, l in enumerate(t, 1) if "ps4-linux: post-emount printk" in l]
if len(markers) > 1:
    fails.append(f"duplicate post-emount printk markers @{markers}")

# Early hush must be printk-only (full vtcon unbind blanks Baikal HDMI)
early_full_hush = [i for i in hush if em_dev and i < em_dev
                   and "printk" not in t[i-1]]
if early_full_hush:
    fails.append(f"full hush before emount /dev @{early_full_hush} (use printk mode)")

if clears:
    fails.append(f"bare clear (black flash) @{clears}")

# No splash/animate/watchdog helpers before emount /proc (broken if/fi races)
pre = "\n".join(t[:em_proc]) if em_proc else ""
for needle in ("ps4_splash_start_animate", "ps4-init-splash.sh", "ps4-boot-watchdog.sh", "ps4_watchdog_start"):
    if needle in pre:
        fails.append(f"{needle} appears BEFORE emount /proc /sys (corrupt inject)")

print(f"order: emount/proc@{em_proc} → quiet → emount/dev@{em_dev} → fill@{fill[:1]} → UFS@{ufs} → once@{once[:1]} animate@{anim[:1]} ssh@{ssh[:1]}")
if fails:
    print("FAIL:")
    for f in fails:
        print(" -", f)
    sys.exit(1)
print("OK: boot order + no pre-emount hush/splash")
PY

# hush/splash must not contain unguarded echo >/sys or >/proc/sys
for f in "$TMP/bin/ps4-hush-console.sh" "$TMP/bin/ps4-init-splash.sh"; do
  if grep -nE 'echo[[:space:]]+[^;]*>/sys/|echo[[:space:]]+[^;]*>/proc/sys/' "$f" 2>/dev/null; then
    echo "FAIL: unguarded echo redirect in $f"
    fail=1
  fi
  if ! grep -q 'sysw\|\[ -e ' "$f"; then
    echo "FAIL: $f missing existence guard"
    fail=1
  fi
done

# Must contain post-emount marker (printk / Boot logs aware)
grep -qE 'ps4-linux: post-emount printk' "$TMP/init" || {
  echo "FAIL: missing post-emount printk marker in init"
  fail=1
}
grep -q 'ps4_bootdisp=logs' "$TMP/init" || {
  echo "FAIL: missing ps4_bootdisp=logs handling (Boot logs menu)"
  fail=1
}
grep -q 'ps4-hush-console.sh printk' "$TMP/init" || {
  echo "FAIL: early hush must use printk mode (no vtcon unbind before paint)"
  fail=1
}
# Never zero the framebuffer on error (pure black if console fails)
if grep -n 'dd if=/dev/zero of=/dev/fb0' "$TMP/bin/ps4-init-splash.sh" 2>/dev/null; then
  echo "FAIL: splash zeros fb0 (black HDMI on error)"
  fail=1
fi
grep -q 'fast_paint' "$TMP/bin/ps4-init-splash.sh" || {
  echo "FAIL: missing fast_paint for instant first pixels"
  fail=1
}
grep -qE 'ps4-linux: post-emount display \(ONE-LINERS ONLY' "$TMP/init" || {
  echo "FAIL: missing post-emount display one-liners marker in init"
  fail=1
}
# SoT phase markers (overlays/PS4-BOOT-ORDER) — full SoT gate is check-boot-order.sh
for _ph in P1 P2 P3 P4 P5; do
  grep -q "PS4_BOOT_ORDER:${_ph}" "$TMP/init" || {
    echo "FAIL: packed /init missing PS4_BOOT_ORDER:${_ph} (see overlays/PS4-BOOT-ORDER)"
    fail=1
  }
done
# Display-first: baked frames must exist
baked_n=$(find "$TMP/etc/ps4-splash" -name '*.fbraw' 2>/dev/null | wc -l | tr -d ' ')
if [[ "${baked_n:-0}" -lt 2 ]]; then
  echo "FAIL: need baked /etc/ps4-splash/*.fbraw (got ${baked_n:-0})"
  fail=1
fi
# Forced drm.edid_firmware blanked HDMI — must NOT appear in packed /init cmdline helpers
if grep -n 'drm.edid_firmware=' "$TMP/init" 2>/dev/null | grep -v '^[^:]*:#' >/dev/null 2>&1; then
  echo "FAIL: packed /init references drm.edid_firmware= (forbidden on neocine)"
  fail=1
else
  echo "OK packed /init has no drm.edid_firmware="
fi
# logs mode must not full-hush / printk=0 right after e2fsck (blanks HDMI)
POST_E2=$(sed -n '/e2fsck Arch\|ps4-e2fsck-arch/,/PS4_BOOT_ORDER:P5/p' "$TMP/init" | head -40)
if echo "$POST_E2" | grep -E 'ps4-hush-console\.sh[[:space:]]*$' >/dev/null 2>&1; then
  echo "FAIL: after e2fsck still calls full hush (no printk mode) — blanks logs HDMI"
  fail=1
elif echo "$POST_E2" | grep -E "printf '0' >/proc/sys/kernel/printk|printf \"%s\" '0' >/proc/sys/kernel/printk|printf '%s' '0' >/proc/sys/kernel/printk" >/dev/null 2>&1; then
  if ! echo "$POST_E2" | grep -q 'PS4_BOOT_DISPLAY.*=.*"logs"'; then
    echo "FAIL: after e2fsck unconditional printk=0 without logs branch"
    fail=1
  else
    echo "OK post-e2fsck hush is mode-aware"
  fi
else
  echo "OK post-e2fsck hush is mode-aware"
fi

# Photo-regression: old hush line 3 must NOT be bare echo >/proc
line3=$(sed -n '3p' "$TMP/bin/ps4-hush-console.sh")
if echo "$line3" | grep -q 'echo .*>/proc'; then
  echo "FAIL: hush line 3 still bare echo (old buggy script): $line3"
  fail=1
fi

# Also reject unguarded Magic SysRq redirects (HDMI "can't create" spam)
if ! bash "$REPO/scripts/check-no-bare-sysrq.sh" "$TMP/init" "$TMP/bin"; then
  echo "FAIL: unguarded sysrq redirects in initramfs"
  fail=1
fi
# NEVER bare Nazky mkdir /ps4hdd (HDMI "File exists")
if grep -nE '^[[:space:]]*mkdir([[:space:]]+-p)?[[:space:]]+/ps4hdd([[:space:]]|$)' "$TMP/init" \
  | grep -vE '\[ -e |\[ -d |ps4_ensure' >/dev/null 2>&1; then
  echo "FAIL: packed /init still has bare mkdir /ps4hdd:"
  grep -nE 'mkdir.*/ps4hdd' "$TMP/init" | head -10
  fail=1
fi
# NEVER halt/poweroff in orbis-reboot (prints "System halted")
if awk '
  /^[[:space:]]*#/ { next }
  /^[[:space:]]*(_log|echo|printf)/ { next }
  /(^|[[:space:]])(halt|poweroff)([[:space:]]|-|$)/ { found=1 }
  END { exit found ? 0 : 1 }
' "$TMP/bin/ps4-orbis-reboot.sh" 2>/dev/null; then
  echo "FAIL: ps4-orbis-reboot.sh still calls halt/poweroff (System halted)"
  fail=1
fi

# Helper must be present for LKG / watchdog reboot
if [[ ! -f "$TMP/bin/ps4-orbis-reboot.sh" ]]; then
  echo "FAIL: missing /bin/ps4-orbis-reboot.sh in initramfs"
  fail=1
fi
# Full-perm path ensure helper required
if [[ ! -f "$TMP/bin/ps4-boot-paths.sh" ]]; then
  echo "FAIL: missing /bin/ps4-boot-paths.sh in initramfs"
  fail=1
fi
if ! grep -q 'ps4_ensure_boot_tree' "$TMP/init" 2>/dev/null; then
  echo "FAIL: init missing ps4_ensure_boot_tree (boot dirs must be created)"
  fail=1
fi

# Exist-before-create + quoted case $*
if ! bash "$REPO/scripts/check-no-blind-mkdir.sh"; then
  echo "FAIL: blind mkdir / unquoted case guardrail"
  fail=1
fi

# Boot race guardrails
if ! bash "$REPO/scripts/check-boot-races.sh"; then
  echo "FAIL: boot race guardrails"
  fail=1
fi

# Watchdog handoff (no false TIMEOUT after switch_root)
if ! bash "$REPO/scripts/check-boot-watchdog-handoff.sh"; then
  echo "FAIL: watchdog handoff guardrails"
  fail=1
fi

# Baked WD must not call busybox sleep in hot path
if grep -nE '/bin/busybox[[:space:]]+(sleep|usleep)' "$TMP/bin/ps4-boot-watchdog.sh" 2>/dev/null \
  | grep -vE '^[0-9]+:[[:space:]]*#' | grep -q .; then
  echo "FAIL: baked WD still calls /bin/busybox sleep|usleep"
  fail=1
fi
if ! grep -q 'ps4_wd_should_handoff' "$TMP/bin/ps4-boot-watchdog.sh" 2>/dev/null; then
  echo "FAIL: baked WD missing self-handoff"
  fail=1
fi
if ! grep -q 'ps4_watchdog_handoff_kill' "$TMP/init" 2>/dev/null; then
  echo "FAIL: baked init missing ps4_watchdog_handoff_kill before switch_root"
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "INITRAMFS REGRESSION FAILED"
  exit 1
fi
echo "OK — initramfs clean of /sys|/proc create spam + handoff guardrails"
exit 0
