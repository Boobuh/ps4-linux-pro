#!/usr/bin/env python3
"""PS4 tray SoT helper — read/write ps4-tray.conf item enable flags + apply order.

Single source of truth: /usr/local/share/ps4/ps4-tray.conf
  (mirrors: /ps4hdd/system/boot/ps4-tray.conf, ~/.ps4-linux-pro-ui-safe/)

Usage:
  ps4-tray-sot list
  ps4-tray-sot status
  ps4-tray-sot enable <id>
  ps4-tray-sot disable <id>
  ps4-tray-sot toggle <id>
  ps4-tray-sot apply
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path

CONF_CANDIDATES = [
    Path("/usr/local/share/ps4/ps4-tray.conf"),
    Path("/ps4hdd/system/boot/ps4-tray.conf"),
    Path(__file__).resolve().parent / "ps4-tray.conf",
]

# Friendly labels for menus (L→R display order)
LABELS = {
    "language": "Language",
    "freemem": "Free memory",
    "lightshot": "Lightshot",
    "wifi": "Wi-Fi",
    "lan": "LAN",
    "bluetooth": "Bluetooth",
    "sound": "Sound",
}

# L→R order for menus (independent of conf R→L storage)
MENU_ORDER = ["language", "freemem", "lightshot", "wifi", "lan", "bluetooth", "sound"]


def find_conf() -> Path:
    for p in CONF_CANDIDATES:
        if p.is_file():
            return p
    return CONF_CANDIDATES[0]


def parse_conf(path: Path) -> tuple[list[str], list[dict]]:
    """Return (header_lines_including_blanks_comments_geom, icon_rows)."""
    text = path.read_text(encoding="utf-8", errors="replace") if path.is_file() else ""
    header: list[str] = []
    icons: list[dict] = []
    for line in text.splitlines():
        raw = line
        s = line.strip()
        if not s or s.startswith("#") or "|" not in s:
            # geometry keys also have no pipes
            header.append(raw)
            continue
        parts = [p.strip() for p in s.split("|")]
        if len(parts) < 3:
            header.append(raw)
            continue
        # Once we see first icon line, remaining non-icon lines still go header only if before icons;
        # keep simple: icon lines collected; non-matching after icons appended as header trail — rare.
        enabled = True
        if len(parts) >= 4:
            enabled = parts[3] not in ("0", "false", "off", "no", "disabled")
        icons.append(
            {
                "id": parts[0],
                "match": parts[1],
                "cmd": parts[2],
                "enabled": enabled,
            }
        )
    # Split header: everything before first icon in original file
    # Rebuild header as all non-icon lines in order
    header = []
    for line in text.splitlines():
        s = line.strip()
        if s and not s.startswith("#") and s.count("|") >= 2:
            continue
        header.append(line)
    return header, icons


def write_conf(path: Path, header: list[str], icons: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = list(header)
    # Ensure trailing blank before icons
    if lines and lines[-1].strip() != "":
        lines.append("")
    for ic in icons:
        en = "1" if ic["enabled"] else "0"
        lines.append(f'{ic["id"]}|{ic["match"]}|{ic["cmd"]}|{en}')
    data = "\n".join(lines) + "\n"
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(data, encoding="utf-8")
    tmp.replace(path)
    # Mirror to HDD + user safe if present
    for mirror in (
        Path("/ps4hdd/system/boot/ps4-tray.conf"),
        Path.home() / ".ps4-linux-pro-ui-safe" / "ps4-tray.conf",
    ):
        try:
            if mirror.parent.is_dir() or mirror == Path("/ps4hdd/system/boot/ps4-tray.conf"):
                mirror.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path, mirror)
        except OSError:
            pass


def apply_order() -> int:
    lock = "/usr/local/sbin/ps4-tray-order-lock.sh"
    if not os.path.isfile(lock):
        return 1
    env = os.environ.copy()
    env.setdefault("DISPLAY", ":0")
    uid = os.getuid()
    env.setdefault("XDG_RUNTIME_DIR", f"/run/user/{uid}")
    env.setdefault("DBUS_SESSION_BUS_ADDRESS", f"unix:path=/run/user/{uid}/bus")
    # Clear stale once lock holders if any
    try:
        subprocess.run(
            ["fuser", "-k", f"/run/user/{uid}/ps4-tray-order-once.lock"],
            capture_output=True,
            timeout=2,
        )
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        pass
    try:
        r = subprocess.run(
            ["timeout", "55", lock, "once"],
            env=env,
            capture_output=True,
            text=True,
            timeout=60,
        )
        return r.returncode
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        try:
            r = subprocess.run([lock, "once"], env=env, timeout=60)
            return r.returncode
        except Exception:
            return 1


def set_enabled(item_id: str, enabled: bool, do_apply: bool = True) -> int:
    conf = find_conf()
    header, icons = parse_conf(conf)
    found = False
    for ic in icons:
        if ic["id"] == item_id:
            ic["enabled"] = enabled
            found = True
            break
    if not found:
        print(f"unknown tray id: {item_id}", file=sys.stderr)
        print("known:", " ".join(i["id"] for i in icons), file=sys.stderr)
        return 2
    write_conf(conf, header, icons)
    print(f"{item_id}={'on' if enabled else 'off'} → {conf}")
    if do_apply:
        rc = apply_order()
        print(f"apply rc={rc}")
        return 0 if rc in (0, 124) else rc  # 124 = timeout but may have progressed
    return 0


def cmd_list() -> int:
    conf = find_conf()
    _, icons = parse_conf(conf)
    by_id = {i["id"]: i for i in icons}
    print(f"conf={conf}")
    for iid in MENU_ORDER:
        ic = by_id.get(iid)
        if not ic:
            continue
        mark = "ON " if ic["enabled"] else "OFF"
        print(f"  {mark}  {iid:10}  {LABELS.get(iid, iid)}")
    # any extras
    for ic in icons:
        if ic["id"] not in MENU_ORDER:
            mark = "ON " if ic["enabled"] else "OFF"
            print(f"  {mark}  {ic['id']:10}")
    return 0


def main(argv: list[str]) -> int:
    if len(argv) < 2 or argv[1] in ("-h", "--help", "help"):
        print(__doc__.strip())
        return 0
    op = argv[1]
    if op == "list" or op == "status":
        return cmd_list()
    if op == "apply":
        rc = apply_order()
        print(f"apply rc={rc}")
        return 0 if rc in (0, 124) else rc
    if op in ("enable", "disable", "toggle") and len(argv) >= 3:
        item = argv[2]
        conf = find_conf()
        _, icons = parse_conf(conf)
        cur = next((i for i in icons if i["id"] == item), None)
        if not cur:
            print(f"unknown tray id: {item}", file=sys.stderr)
            return 2
        if op == "enable":
            want = True
        elif op == "disable":
            want = False
        else:
            want = not cur["enabled"]
        return set_enabled(item, want, do_apply=True)
    print("usage: ps4-tray-sot list|apply|enable|disable|toggle <id>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
