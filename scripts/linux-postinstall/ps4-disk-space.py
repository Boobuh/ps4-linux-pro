#!/usr/bin/env python3
"""Show REAL disk capacity (df / Arch.img) — not PCManFM recursive folder sums.

PCManFM "Properties" on / walks every file (sparse/bind/proc noise → 300G+).
This dialog shows what actually matters for grow / free space.
"""
from __future__ import annotations

import os
import subprocess
import sys

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, Pango


def run(cmd: list[str]) -> str:
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL).strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        return ""


def human(n: int) -> str:
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if abs(n) < 1024 or unit == "TiB":
            if unit == "B":
                return f"{n} {unit}"
            return f"{n:.1f} {unit}"
        n /= 1024
    return f"{n:.1f} TiB"


def df_line(path: str) -> dict | None:
    # df -B1 --output=size,used,avail,pcent,target,source
    out = run(["df", "-B1", "--output=size,used,avail,pcent,target,source", path])
    lines = [ln for ln in out.splitlines() if ln.strip()]
    if len(lines) < 2:
        return None
    parts = lines[1].split()
    if len(parts) < 6:
        return None
    size, used, avail, pcent, target, source = parts[0], parts[1], parts[2], parts[3], parts[4], " ".join(parts[5:])
    return {
        "size": int(size),
        "used": int(used),
        "avail": int(avail),
        "pcent": pcent,
        "target": target,
        "source": source,
    }


def arch_img_bytes() -> int | None:
    for p in ("/ps4hdd/home/Arch.img", "/data/linux/home/Arch.img"):
        try:
            return os.stat(p).st_size
        except OSError:
            continue
    return None


def grow_stamp() -> str:
    for p in ("/ps4hdd/system/boot/ps4-arch-grow-gb", "/data/linux/boot/ps4-arch-grow-gb"):
        try:
            return open(p, encoding="utf-8").read().strip()
        except OSError:
            continue
    return ""


def size_sot() -> str:
    for p in (
        "/ps4hdd/system/boot/ps4-arch-size-gb",
        "/data/linux/boot/ps4-arch-size-gb",
        "/ps4hdd/system/boot/ps4-install-gb.txt",
    ):
        try:
            raw = open(p, encoding="utf-8").read().strip()
            digits = "".join(c for c in raw if c.isdigit())
            if digits:
                return digits
        except OSError:
            continue
    return ""


def grow_status() -> dict[str, str]:
    """Read durable grow verdict — NEVER infer from old boot-log cur_mb lines."""
    out: dict[str, str] = {}
    for p in (
        "/ps4hdd/system/boot/ps4-arch-grow-status",
        "/data/linux/boot/ps4-arch-grow-status",
    ):
        try:
            text = open(p, encoding="utf-8").read()
        except OSError:
            continue
        for line in text.splitlines():
            if "=" in line and not line.startswith("VERDICT:"):
                k, _, v = line.partition("=")
                out[k.strip()] = v.strip()
            elif line.startswith("VERDICT:"):
                out["VERDICT"] = line.strip()
        if out:
            return out
    return out


class DiskSpace(Gtk.Dialog):
    def __init__(self) -> None:
        super().__init__(title="Disk space (real capacity)", flags=0)
        self.set_default_size(520, 360)
        self.add_button(Gtk.STOCK_CLOSE, Gtk.ResponseType.CLOSE)
        self.set_border_width(8)

        box = self.get_content_area()
        box.set_spacing(10)

        note = Gtk.Label(
            label="PCManFM folder Properties sums file sizes (often wrong on /).\n"
            "These numbers are from the filesystem (same as the status bar / df)."
        )
        note.set_xalign(0)
        note.set_line_wrap(True)
        box.pack_start(note, False, False, 0)

        grid = Gtk.Grid(column_spacing=16, row_spacing=8)
        grid.set_margin_top(8)
        box.pack_start(grid, True, True, 0)

        rows: list[tuple[str, str]] = []

        root = df_line("/")
        if root:
            rows += [
                ("Arch root (/)", root["source"]),
                ("  Capacity", human(root["size"])),
                ("  Used", f"{human(root['used'])}  ({root['pcent']})"),
                ("  Free", human(root["avail"])),
            ]
        img = arch_img_bytes()
        img_gb = None
        if img is not None:
            rows.append(("Arch.img file on HDD", human(img)))
            img_gb = img // (1024**3)

        sot = size_sot()
        if sot:
            rows.append(("Size SoT (target)", f"{sot}G"))

        st = grow_status()
        if st.get("VERDICT"):
            rows.append(("Grow status", st.get("STATE", "?")))
            _v = st["VERDICT"]
            if _v.startswith("VERDICT:"):
                _v = _v[len("VERDICT:") :].strip()
            rows.append(("  Verdict", _v))
        elif img_gb is not None and sot:
            try:
                tgt = int(sot)
            except ValueError:
                tgt = 0
            if img_gb >= tgt >= 1:
                rows.append(("Grow status", "DONE (at/above target — no pending grow)"))
            else:
                rows.append(
                    (
                        "Grow status",
                        f"NEEDED — img {img_gb}G < target {tgt}G (next Boot or online grow)",
                    )
                )
        elif img_gb is not None:
            rows.append(("Grow status", f"img {img_gb}G (no size SoT yet)"))

        stamp = grow_stamp()
        if stamp:
            rows.append(("Pending grow stamp", f"{stamp}G (applies next Orbis → Boot)"))
        else:
            rows.append(("Pending grow stamp", "(none — not waiting on a grow)"))

        hdd = df_line("/ps4hdd")
        if hdd:
            rows += [
                ("PS4 HDD (/ps4hdd)", hdd["source"]),
                ("  Capacity", human(hdd["size"])),
                ("  Used", f"{human(hdd['used'])}  ({hdd['pcent']})"),
                ("  Free", human(hdd["avail"])),
            ]

        for i, (k, v) in enumerate(rows):
            lk = Gtk.Label(label=k)
            lk.set_xalign(0)
            lv = Gtk.Label(label=v)
            lv.set_xalign(0)
            lv.override_font(Pango.FontDescription("Monospace 11"))
            grid.attach(lk, 0, i, 1, 1)
            grid.attach(lv, 1, i, 1, 1)

        self.show_all()


def main() -> int:
    os.environ.setdefault("DISPLAY", ":0")
    dlg = DiskSpace()
    dlg.run()
    dlg.destroy()
    return 0


if __name__ == "__main__":
    sys.exit(main())
