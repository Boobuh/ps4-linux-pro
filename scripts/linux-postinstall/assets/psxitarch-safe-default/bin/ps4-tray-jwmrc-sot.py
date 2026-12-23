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
    ("freemem", "ps4-freemem.png", "freemem"),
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
BT_MENU_BEGIN = "<!-- PS4-BT-TRAY-MENU-BEGIN -->"
BT_MENU_END = "<!-- PS4-BT-TRAY-MENU-END -->"
LOCK_LINE = "       /usr/local/sbin/ps4-tray-order-lock.sh once &amp;\n"
KB_TRAY_LINE = "       /usr/local/bin/ps4-kb-tray &amp;\n"
# 2026-12-22 (user): tray back to STOCK psxitarch layout — menu | TaskList | freemem |
# Dock(language) | JWM <Clock>. No Pager (1-4), no overlay clock window (it hid under the
# tray: mapped but covered, keep-alive only checked Map State; and its flat 48 px box never
# matched the tray outline). Seconds (%S) wanted by the user 2026-12-22: JWM repaints only the clock.
CLOCK_XML = '        <Clock format="%a %d %b  %H:%M:%S"/>\n'
# Stock psxitarch tray applets (user 2026-12-22): Wi-Fi/LAN, sound. Bluetooth icon comes
# from blueman-applet (ps4-blueman-backend) launching the real blueman-tray.
# NEVER-AGAIN 2026-12-23: a bare `pasystray &` here raced `ps4-tray-order-lock.sh once` (same
# StartupCommand, started in parallel) → two sound icons after boot. Every starter now goes through the
# same per-applet flock (held for the applet's lifetime), so a second start exits at once.
APPLET_LOCK = "/tmp/.ps4-applet-{}.lock"
STOCK_APPLETS = ("nm-applet", "pasystray")
STOCK_APPLET_LINES = tuple(
    f"       flock -n {APPLET_LOCK.format(n)} {n} &amp;\n" for n in STOCK_APPLETS
)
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
        # Fixed 48×48 so TaskList cannot squeeze glyphs
        if tid == "bluetooth":
            lines.append(
                f'        <TrayButton width="48" height="48" icon="{icon}" '
                f'popup="ps4-bluetooth-tray">'
                f"exec:/usr/local/bin/ps4-tray-shortcut.sh {sid}</TrayButton>"
            )
        else:
            lines.append(
                f'        <TrayButton width="48" height="48" icon="{icon}">'
                f"exec:/usr/local/bin/ps4-tray-shortcut.sh {sid}</TrayButton>"
            )
    lines.append("        " + BUTTONS_END)
    return "\n".join(lines) + "\n"


def language_enabled(items: list[tuple[str, str, str]]) -> bool:
    return any(tid == "language" for tid, _, _ in items)


def bt_tray_rootmenu_xml() -> str:
    return f"""    {BT_MENU_BEGIN}
    <RootMenu name="ps4-bluetooth-tray" height="24">
        <Include>exec:/usr/local/bin/ps4-bluetooth-tray-jwm-menu</Include>
        <Separator/>
        <Program icon="blueman.svg" label="Bluetooth settings">exec:/usr/local/bin/ps4-bluetooth-gui</Program>
        <Program label="Pair DualShock 4 / DualSense">exec:/usr/local/sbin/ps4-dualshock-fix.sh</Program>
        <Program label="Add a device (discoverable)">exec:/usr/local/bin/ps4-bt-adapter.sh discoverable</Program>
        <Program label="Turn Bluetooth on">exec:/usr/local/bin/ps4-bt-adapter.sh on</Program>
        <Program label="Turn Bluetooth off">exec:/usr/local/bin/ps4-bt-adapter.sh off</Program>
    </RootMenu>
    {BT_MENU_END}

"""


def ensure_bt_tray_menu(text: str) -> str:
    block = bt_tray_rootmenu_xml()
    t = re.sub(
        r"[ \t]*" + re.escape(BT_MENU_BEGIN) + r".*?" + re.escape(BT_MENU_END) + r"\s*",
        "",
        text,
        flags=re.S,
    )
    t = re.sub(
        r'<RootMenu\s+name="ps4-bluetooth-tray"[^>]*>.*?</RootMenu>\s*',
        "",
        t,
        flags=re.S,
    )
    return t.replace("</JWM>", block + "</JWM>", 1)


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

    # Stock layout: strip overlay-clock slot, Pager, old Clock and flexible Spacers inside
    # <Tray>, then append shortcuts + Dock + Clock right before </Tray>.
    t = re.sub(r"[ \t]*<!-- PS4-TRAY-CLOCK-BEGIN -->.*?<!-- PS4-TRAY-CLOCK-END -->\s*", "", t, flags=re.S)

    def _stock_tray(m: "re.Match[str]") -> str:
        body = m.group(2)
        body = re.sub(r"[ \t]*<Pager\b[^>]*/>\s*", "", body)
        body = re.sub(r"[ \t]*<Pager\b[^>]*>.*?</Pager>\s*", "", body, flags=re.S)
        body = re.sub(r"[ \t]*<Clock\b[^>]*/>\s*", "", body)
        body = re.sub(r"[ \t]*<Clock\b[^>]*>.*?</Clock>\s*", "", body, flags=re.S)
        body = re.sub(r"[ \t]*<Spacer\s*/>\s*", "", body)
        body = re.sub(r"[ \t]*<Spacer\s+width=\"(?:[3-9]\d|\d{3,})\"\s*/>\s*", "", body)
        body = body.rstrip() + "\n" + shortcuts_then_dock + CLOCK_XML
        return m.group(1) + body + m.group(3)

    t, n = re.subn(r"(<Tray\b[^>]*>)(.*?)(</Tray>)", _stock_tray, t, count=1, flags=re.S)
    if not n:
        t = t.replace("</JWM>", shortcuts_then_dock + CLOCK_XML + "</JWM>", 1)
    # One desktop: with no Pager, windows sent to desktops 2-4 would be unreachable.
    t = re.sub(r'<Desktops\s+width="\d+"\s+height="\d+"', '<Desktops width="1" height="1"', t)

    # Startup: order-lock + language StatusIcon (overlay clock retired 2026-12-22)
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
    t = re.sub(
        r"[ \t]*/usr/local/bin/ps4-start-easter-egg(?:\.py)?[ \t]*&amp;[ \t]*\n",
        "",
        t,
    )
    if "<StartupCommand>" in t and "ps4-start-easter-egg &amp;" not in t:
        t = t.replace("</StartupCommand>", START_EASTER_LINE + "    </StartupCommand>", 1)

    for name, line in zip(STOCK_APPLETS, STOCK_APPLET_LINES):
        if "<StartupCommand>" not in t:
            break
        bare = re.compile(r"^[ \t]*" + re.escape(name) + r"[ \t]*&amp;[ \t]*\n", re.M)
        if bare.search(t):
            t = bare.sub(line, t, count=1)            # migrate the racy bare line
        elif not re.search(r"<StartupCommand>.*?\b" + re.escape(name) + r"[ \t]*&amp;.*?</StartupCommand>",
                           t, re.S):
            t = t.replace("</StartupCommand>", line + "    </StartupCommand>", 1)

    # JWM restart does not re-run StartupCommand: re-dock applets / language via order-lock.
    if "<RestartCommand>" not in t:
        t = t.replace(
            "</StartupCommand>",
            "</StartupCommand>\n    <RestartCommand>/usr/local/sbin/ps4-tray-order-lock.sh once</RestartCommand>",
            1,
        )

    t = normalize_startup_tray_order(t)
    t = ensure_bt_tray_menu(t)
    return t


def normalize_startup_tray_order(text: str) -> str:
    """ps4-kb-tray MUST run before ps4-tray-order-lock.sh once.

    order-lock can jwm -reload; if kb-tray is not in <Dock/> yet the first painted
    tray bar is shortcuts-only (language switcher missing — NEVER-AGAIN 2026-12-18).
    """
    m = re.search(r"(<StartupCommand>)(.*?)(</StartupCommand>)", text, re.S)
    if not m:
        return text

    body = m.group(2)
    lines = [ln for ln in body.splitlines(keepends=True) if ln.strip()]
    kb_re = re.compile(r"/usr/local/bin/ps4-kb-tray\s*&amp;")
    lock_re = re.compile(r"ps4-tray-order-lock\.sh\s+once\s*&amp;")

    kb = [ln for ln in lines if kb_re.search(ln) and "applet" not in ln]
    lock = [ln for ln in lines if lock_re.search(ln)]
    rest = [ln for ln in lines if ln not in kb and ln not in lock]

    if not language_enabled(load_enabled_lr()):
        return text

    kb_out = kb if kb else [KB_TRAY_LINE]
    lock_out = lock if lock else [LOCK_LINE]

    out: list[str] = []
    inserted = False
    for ln in rest:
        out.append(ln)
        if not inserted and "ps4-kb-layout.sh apply-default" in ln:
            out.extend(kb_out)
            out.extend(lock_out)
            inserted = True
    if not inserted:
        out.extend(kb_out)
        out.extend(lock_out)
    body_new = "".join(out)
    return text[: m.start(2)] + body_new + text[m.end(2) :]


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
