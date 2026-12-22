#!/usr/bin/env bash
# Repo check: stock tray (2026-12-22). JWM <Clock> in the tray, overlay clock retired,
# no Pager, failsafe accepts it. Was: overlay-clock viewable checks (overlay hid under tray).
# Usage: bash scripts/check-tray-clock-viewable.sh
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
P="$REPO/scripts/linux-postinstall"
fail=0
need() { if grep -qE "$2" "$1"; then echo "OK: $3"; else echo "FAIL: $3"; fail=1; fi; }
deny() { if grep -qE "$2" "$1"; then echo "FAIL: $3"; fail=1; else echo "OK: $3"; fi; }
echo "=== check stock tray clock ==="
need "$P/ps4-tray-jwmrc-sot.py" 'CLOCK_XML = .*<Clock format=' 'sot writes JWM <Clock>'
deny "$P/ps4-tray-jwmrc-sot.py" 'CLOCK_LINE \+' 'sot never adds overlay clock startup line'
need "$P/ps4-jwmrc-failsafe.sh" '"<Clock" not in _tray' 'failsafe requires <Clock> in <Tray>'
deny "$P/ps4-jwmrc-failsafe.sh" '"ps4-tray-clock",' 'failsafe does not require overlay clock'
need "$P/ps4-tray-clock.sh" '^# RETIRED' 'clock wrapper is a retired stub'
need "$P/ps4-tray-clock.py" 'RETIRED' 'clock .py is a retired stub'
if [[ $(wc -c <"$P/ps4-tray-clock.py") -ge 500 ]]; then echo "OK: .py stub >= 500B (ui-boot-heal)"; else echo "FAIL: .py stub < 500B"; fail=1; fi
for f in ps4-tray-jwmrc-sot.py ps4-jwmrc-failsafe.sh ps4-tray-order-lock.sh snapshot-jwm-tray-safe-ps4.sh ps4-tray.conf; do
  a="$P/$f"; b="$P/assets/psxitarch-safe-default/bin/$f"
  [[ $f == ps4-tray.conf ]] && b="$P/assets/psxitarch-safe-default/ps4-tray.conf"
  if cmp -s "$a" "$b"; then echo "OK: asset copy matches $f"; else echo "FAIL: asset copy differs $f"; fail=1; fi
done
G="$P/assets/psxitarch-safe-default/jwmrc-default.xml"
python3 - "$G" <<'PY' || fail=1
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
tray = re.search(r"<Tray\b[^>]*>.*?</Tray>", t, re.S).group(0)
ok = "<Clock" in tray and "<Pager" not in tray and "PS4-TRAY-CLOCK" not in t
print(("OK" if ok else "FAIL") + ": golden jwmrc-default.xml = stock tray")
sys.exit(0 if ok else 1)
PY
exit $fail
