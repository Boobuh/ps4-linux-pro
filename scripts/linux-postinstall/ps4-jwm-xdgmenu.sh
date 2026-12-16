#!/bin/bash
# Safe Applications menu for JWM RootMenu Include.
# Stock used: <Include>exec: xdgmenumaker -n -i -f jwm</Include>
# That was disabled because (1) bare & broke JWM XML and (2) without DISPLAY
# xdgmenumaker crashes on GTK icon lookup → empty menu.
# This wrapper forces a display, strips <?xml>, escapes bare &, prints fragment only.
set -euo pipefail

export DISPLAY="${DISPLAY:-:0}"
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in "${HOME}/.Xauthority" /home/psxita/.Xauthority; do
    [[ -f "$a" ]] && export XAUTHORITY="$a" && break
  done
fi

if ! command -v xdgmenumaker >/dev/null 2>&1; then
  echo '<!-- xdgmenumaker missing -->'
  exit 0
fi

raw=$(xdgmenumaker -n -i -f jwm 2>/dev/null || true)
[[ -n "$raw" ]] || { echo '<!-- xdgmenumaker produced no menu -->'; exit 0; }

python3 -c '
import re, sys
t = sys.stdin.read()
t = re.sub(r"<\?xml[^?]*\?>\s*", "", t)
t = re.sub(r"&(?!(amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)", "&amp;", t)
sys.stdout.write(t)
' <<<"$raw"
