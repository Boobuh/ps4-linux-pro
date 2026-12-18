#!/usr/bin/env python3
"""Inject tray icons from ps4-tray.conf.

Most icons = instant JWM <TrayButton> shortcuts (no Dock race).
Language = live StatusIcon in <Dock/> so EN↔UA updates without jwm -reload
(which otherwise flashes the whole Start/tray bar).
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

CONF_CANDIDATES = [
    Path("/usr/local/share/ps4/ps4-tray.conf"),
    Path("/ps4hdd/system/boot/ps4-tray.conf"),
]

# L→R visual order (conf stores R→L). language is Dock applet, not TrayButton.
DEFAULT_LR = [
    ("language", "ps4-lang-tray.png", "language"),
    ("lightshot", "ps4-lightshot.png", "lightshot"),
    ("wifi", "ps4-wifi-tray.png", "wifi"),
    ("lan", "ps4-lan-tray.png", "lan"),
    ("bluetooth", "bluetooth-tray-white.png", "bluetooth"),
    ("sound", "ps4-sound-tray.png", "sound"),
]

# ids that must NOT be TrayButtons (live StatusIcon instead)
DOCK_LIVE = frozenset({"language"})

ICON_FALLBACK = {
    "sound": "audio-volume-high.png",
    "bluetooth": "blueman.png",
}

# Strip non-language Dock applets from StartupCommand — keep ps4-kb-tray
DROP_STARTUP = re.compile(
    r"^[ \t]*/(?:usr/local/bin/ps4-pasystray|usr/bin/pasystray|"
    r"usr/local/bin/ps4-nm-applet|usr/bin/nm-applet|"
    r"usr/local/sbin/ps4-blueman-backend\.sh|usr/bin/blueman-tray|usr/bin/blueman-applet|"
    r"usr/local/bin/ps4-lightshot-tray(?:-applet\.py)?|"
    r"usr/local/bin/ps4-lan-tray(?:-applet\.py)?|"
    r"usr/local/bin/ps4-wifi-tray(?:-applet\.py)?|"
    r"usr/local/bin/ps4-blueman-tray)"
    r"[ \t]*&amp;[ \t]*\n",
    re.M,
)

BUTTONS_BEGIN = "<!-- PS4-TRAY-SHORTCUTS-BEGIN -->"
BUTTONS_END = "<!-- PS4-TRAY-SHORTCUTS-END -->"
LOCK_LINE = "       /usr/local/sbin/ps4-tray-order-lock.sh once &amp;\n"
KB_TRAY_LINE = "       /usr/local/bin/ps4-kb-tray &amp;\n"
CLOCK_LINE = "       /usr/local/bin/ps4-tray-clock &amp;\n"
START_EASTER_LINE = "       /usr/local/bin/ps4-start-easter-egg &amp;\n"


def load_enabled_lr() -> list[tuple[str, str, str]]:
    conf = next((c for c in CONF_CANDIDATES if c.is_file()), None)
    by_id = {i: (ic, sid) for i, ic, sid in DEFAULT_LR}
    order_rl: list[str] = []
    enabled: dict[str, bool] = {i: True for i, _, _ in DEFAULT_LR}
    if conf:
        for line in conf.read_text(encoding="utf-8", errors="replace").splitlines():
            line = line.split("#", 1)[0].strip()
            if not line or "|" not in line or line.count("|") < 2:
                continue
            parts = line.split("|")
            tid = parts[0].strip()
            en = True
            if len(parts) >= 4:
                en = parts[3].strip().lower() not in ("0", "false", "off", "no", "disabled")
            if tid in by_id:
                order_rl.append(tid)
                enabled[tid] = en
    if not order_rl:
        order_rl = [i for i, _, _ in DEFAULT_LR]
    out: list[tuple[str, str, str]] = []
    for tid in reversed(order_rl):
        if not enabled.get(tid, True):
            continue
        ic, sid = by_id.get(tid, (f"{tid}.png", tid))
        out.append((tid, ic, sid))
    return out


def buttons_xml(items: list[tuple[str, str, str]]) -> str:
    """TrayButtons only (no language). Dock for language is injected separately."""
    lines = ["        " + BUTTONS_BEGIN]
    for tid, icon, sid in items:
        if tid in DOCK_LIVE:
            continue
        # Fixed 48×48 so a fat mid-tray clock Spacer cannot squeeze glyphs
        lines.append(
            f'        <TrayButton width="48" height="48" icon="{icon}">'
            f"exec:/usr/local/bin/ps4-tray-shortcut.sh {sid}</TrayButton>"
        )
    lines.append("        " + BUTTONS_END)
    return "\n".join(lines) + "\n"


def language_enabled(items: list[tuple[str, str, str]]) -> bool:
    return any(tid == "language" for tid, _, _ in items)


def patch(text: str) -> str:
    t = DROP_STARTUP.sub("", text)
    t = re.sub(
        r"<!-- PS4-KB-BEGIN -->.*?<!-- PS4-KB-END -->\s*",
        "",
        t,
        flags=re.S,
    )
    t = re.sub(
        r"<!-- PS4-LIGHTSHOT-BEGIN -->.*?<!-- PS4-LIGHTSHOT-END -->\s*",
        "",
        t,
        flags=re.S,
    )
    t = re.sub(
        re.escape(BUTTONS_BEGIN) + r".*?" + re.escape(BUTTONS_END) + r"\s*",
        "",
        t,
        flags=re.S,
    )
    # Drop standalone language TrayButtons left over from older SoT
    # (duplicate with Dock StatusIcon → distorted tray / double EN)
    t = re.sub(
        r"[ \t]*<TrayButton[^>]*icon=\"ps4-(?:lang|kb)-tray[^\"]*\"[^>]*>.*?</TrayButton>\s*",
        "",
        t,
        flags=re.S,
    )
    t = re.sub(
        r"[ \t]*<TrayButton[^>]*>\s*exec:/usr/local/bin/ps4-tray-shortcut\.sh\s+language\s*</TrayButton>\s*",
        "",
        t,
        flags=re.S,
    )

    items = load_enabled_lr()
    block = buttons_xml(items)
    # JWM packs <Dock/> toward the tray end; put shortcuts then Dock so the
    # live language StatusIcon sits immediately after the shortcut cluster
    # (rightmost). Reloading only that glyph — never the whole tray — is why
    # language is a StatusIcon instead of a TrayButton.
    shortcuts_then_dock = block + "        <Dock/>\n"
    t = re.sub(r"[ \t]*<Dock\s*/>\s*", "", t)
    t = re.sub(r"[ \t]*<Dock\b[^>]*>\s*</Dock>\s*", "", t)
    # Drop orphan TrayButtons/Dock pasted after </JWM> (old sot bug when no <Clock>)
    t = re.sub(r"</JWM>\s*.*$", "</JWM>\n", t, count=1, flags=re.S)

    # Prefer insert after overlay-clock spacer, else after JWM Clock, else before </Tray>
    inserted = False
    if "PS4-TRAY-CLOCK-END" in t:
        t2, n = re.subn(
            r"(<!-- PS4-TRAY-CLOCK-END -->\s*(?:<Spacer\s*/>\s*)?)",
            r"\1" + shortcuts_then_dock,
            t,
            count=1,
        )
        if n:
            t, inserted = t2, True
    if not inserted and re.search(r"</Clock>", t):
        if re.search(r"</Clock>\s*<Spacer\s*/>", t):
            t, n = re.subn(
                r"(</Clock>\s*<Spacer\s*/>)",
                r"\1\n" + shortcuts_then_dock.rstrip("\n"),
                t,
                count=1,
            )
        else:
            t, n = re.subn(
                r"(</Clock>)",
                r"\1\n" + shortcuts_then_dock.rstrip("\n"),
                t,
                count=1,
            )
        inserted = n > 0
    if not inserted:
        t2, n = re.subn(
            r"(</Tray>)",
            shortcuts_then_dock + r"\1",
            t,
            count=1,
        )
        if n:
            t = t2
        else:
            # last resort — still never after </JWM>
            t = t.replace("</JWM>", shortcuts_then_dock + "</JWM>", 1)

    # Startup: order-lock + language StatusIcon + overlay clock
    if "ps4-tray-order-lock.sh" not in t and "<StartupCommand>" in t:
        t = t.replace("</StartupCommand>", LOCK_LINE + "    </StartupCommand>", 1)
    t = re.sub(
        r"[^\n]*/usr/local/sbin/ps4-tray-order-lock\.sh[^\n]*&amp;",
        "       /usr/local/sbin/ps4-tray-order-lock.sh once &amp;",
        t,
    )
    # Ensure kb-tray launcher (not applet.py directly)
    t = re.sub(
        r"[ \t]*/usr/local/bin/ps4-kb-tray(?:-applet\.py)?[ \t]*&amp;[ \t]*\n",
        "",
        t,
    )
    if language_enabled(items) and "<StartupCommand>" in t and "ps4-kb-tray &amp;" not in t:
        t = t.replace("</StartupCommand>", KB_TRAY_LINE + "    </StartupCommand>", 1)
    t = re.sub(
        r"[ \t]*/usr/local/bin/ps4-tray-clock(?:\.py)?[ \t]*&amp;[ \t]*\n",
        "",
        t,
    )
    if "<StartupCommand>" in t and "ps4-tray-clock &amp;" not in t:
        t = t.replace("</StartupCommand>", CLOCK_LINE + "    </StartupCommand>", 1)
    t = re.sub(
        r"[ \t]*/usr/local/bin/ps4-start-easter-egg(?:\.py)?[ \t]*&amp;[ \t]*\n",
        "",
        t,
    )
    if "<StartupCommand>" in t and "ps4-start-easter-egg &amp;" not in t:
        t = t.replace("</StartupCommand>", START_EASTER_LINE + "    </StartupCommand>", 1)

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
