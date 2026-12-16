#!/usr/bin/env python3
"""Make .jwmrc use tray SoT: only ps4-tray-order-lock.sh starts locked icons."""
from __future__ import annotations

import re
import sys
from pathlib import Path

# Individual tray starters — owned by ps4-tray-order-lock.sh now.
DROP_STARTUP = re.compile(
    r"^[ \t]*/(?:usr/local/bin/ps4-pasystray|usr/bin/pasystray|"
    r"usr/local/bin/ps4-nm-applet|usr/bin/nm-applet|"
    r"usr/local/sbin/ps4-blueman-backend\.sh|usr/bin/blueman-tray|usr/bin/blueman-applet|"
    r"usr/local/bin/ps4-lightshot-tray(?:-applet\.py)?|"
    r"usr/local/bin/ps4-kb-tray(?:-applet\.py)?)"
    r"[ \t]*&amp;[ \t]*\n",
    re.M,
)

LOCK_LINE = "       /usr/local/sbin/ps4-tray-order-lock.sh once &amp;\n"
LOCK_MARK = "ps4-tray-order-lock.sh"


def patch(text: str) -> str:
    t = DROP_STARTUP.sub("", text)
    # Keep layout apply (not a tray icon)
    if "ps4-kb-layout.sh apply-default" not in t and "<StartupCommand>" in t:
        t = t.replace(
            "</StartupCommand>",
            "       /usr/local/bin/ps4-kb-layout.sh apply-default &amp;\n    </StartupCommand>",
            1,
        )
    if LOCK_MARK not in t and "<StartupCommand>" in t:
        t = t.replace("</StartupCommand>", LOCK_LINE + "    </StartupCommand>", 1)
    # Normalize any bare lock without once
    t = t.replace(
        "/usr/local/sbin/ps4-tray-order-lock.sh &amp;",
        "/usr/local/sbin/ps4-tray-order-lock.sh once &amp;",
    )
    return t


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: ps4-tray-jwmrc-sot.py <jwmrc>...", file=sys.stderr)
        return 2
    for arg in sys.argv[1:]:
        p = Path(arg)
        if not p.is_file():
            continue
        old = p.read_text(encoding="utf-8", errors="replace")
        new = patch(old)
        if new != old:
            p.write_text(new, encoding="utf-8")
            print("patched", p)
        else:
            print("ok", p)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
