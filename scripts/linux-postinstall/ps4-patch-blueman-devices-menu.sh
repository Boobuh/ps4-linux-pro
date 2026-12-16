#!/bin/bash
# Make tray "Devices…" always open/present the manager (stock startstop toggles Quit).
set -euo pipefail
PY=$(python3 - <<'PY'
import blueman.main.DBusProxies as m
print(m.__file__)
PY
)
[[ -f "$PY" ]] || { echo "DBusProxies not found" >&2; exit 1; }
# Idempotent: replace startstop body to always Activate
python3 - <<PY
from pathlib import Path
p = Path("$PY")
t = p.read_text()
old = '''    def startstop(self) -> None:
        if self.get_name_owner() is None:
            self._call_action("Activate")
        else:
            self._call_action("Quit")'''
new = '''    def startstop(self) -> None:
        # PS4/JWM: tray Devices must open the window, not toggle Quit.
        self._call_action("Activate")'''
if 'PS4/JWM: tray Devices' in t:
    print('already patched', p)
elif old not in t:
    raise SystemExit(f'startstop pattern not found in {p}')
else:
    p.write_text(t.replace(old, new, 1))
    print('patched', p)
PY
