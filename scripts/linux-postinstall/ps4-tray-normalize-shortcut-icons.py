#!/usr/bin/env python3
"""Normalize PS4 tray shortcut PNGs to one canvas + one content scale.

All shortcut icons must be 48×48 RGBA with content fitted to the same
max edge (FILL * 48), centered. Keeps aspect ratio — no stretch.
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    print("Pillow required", file=sys.stderr)
    sys.exit(1)

SIZE = 48
FILL = 0.82  # max content edge ≈ 39px — match LAN/wifi visual weight
ICON_DIR_CANDIDATES = [
    Path.home() / ".icons/jwm",
    Path("/home/psxita/.icons/jwm"),
    Path("/usr/local/share/icons"),
]

# Shortcut SoT filenames (ps4-tray-jwmrc-sot.py DEFAULT_LR)
SHORTCUT_ICONS = (
    "ps4-lightshot.png",
    "ps4-freemem.png",
    "ps4-wifi-tray.png",
    "ps4-lan-tray.png",
    "bluetooth-tray-white.png",
    "ps4-sound-tray.png",
)

# EN/UA are text glyphs — never FILL-normalize (stretch/crush ruins letterforms).
# Same for lang-tray / kb-tray aliases that mirror those PNGs.
TEXT_LANG_ICONS = (
    "ps4-lang-tray.png",
    "ps4-kb-tray.png",
    "ps4-kb-tray-en.png",
    "ps4-kb-tray-ua.png",
    "ps4-kb-tray-v2.png",
    "ps4-kb-tray-ua-v2.png",
)

RESAMPLE = getattr(getattr(Image, "Resampling", Image), "LANCZOS", Image.LANCZOS)


def content_bbox(im: Image.Image):
    im = im.convert("RGBA")
    px = im.load()
    xs, ys = [], []
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if a < 28:
                continue
            if r + g + b < 40 and a < 180:
                continue
            xs.append(x)
            ys.append(y)
    if not xs:
        return None
    return min(xs), min(ys), max(xs) + 1, max(ys) + 1


def normalize(im: Image.Image, size: int = SIZE, fill: float = FILL) -> Image.Image:
    im = im.convert("RGBA")
    box = content_bbox(im)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    if not box:
        return out
    crop = im.crop(box)
    max_edge = max(1, int(size * fill))
    cw, ch = crop.size
    # Scale UP or down so the longer edge hits max_edge (uniform visual weight)
    scale = max_edge / max(cw, ch)
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    if nw > size:
        scale = size / cw
        nw, nh = size, max(1, int(round(ch * scale)))
    if nh > size:
        scale = size / ch
        nw, nh = max(1, int(round(cw * scale))), size
    crop = crop.resize((nw, nh), RESAMPLE)
    ox = (size - crop.size[0]) // 2
    oy = (size - crop.size[1]) // 2
    out.paste(crop, (ox, oy), crop)
    return out


def icon_dirs() -> list[Path]:
    seen: set[str] = set()
    out: list[Path] = []
    for d in ICON_DIR_CANDIDATES:
        if not d.is_dir():
            continue
        key = str(d.resolve()) if d.exists() else str(d)
        if key in seen:
            continue
        seen.add(key)
        out.append(d)
    # Also repo assets when run from Mac
    repo = Path(__file__).resolve().parents[2]
    for rel in ("assets/tray", "scripts/linux-postinstall/assets/tray"):
        p = repo / rel
        if p.is_dir() and str(p) not in seen:
            out.append(p)
            seen.add(str(p))
    return out


def main() -> int:
    # NEVER-AGAIN 2026-12-18: language EN/UA letterforms must NEVER be in
    # SHORTCUT_ICONS. FILL=0.82 crush → shredded StatusIcon after every boot.
    overlap = set(SHORTCUT_ICONS) & set(TEXT_LANG_ICONS)
    langish = {n for n in SHORTCUT_ICONS if "kb-tray" in n or n == "ps4-lang-tray.png"}
    if overlap or langish:
        print(
            f"FATAL: language glyphs in SHORTCUT_ICONS: {sorted(overlap | langish)}",
            file=sys.stderr,
        )
        return 2

    fill = float(os.environ.get("PS4_TRAY_ICON_FILL", FILL))
    changed = 0
    for d in icon_dirs():
        for name in SHORTCUT_ICONS:
            path = d / name
            if not path.is_file():
                continue
            try:
                im = Image.open(path)
            except Exception as e:
                print(f"skip {path}: {e}", file=sys.stderr)
                continue
            before = content_bbox(im.convert("RGBA"))
            out = normalize(im, SIZE, fill)
            after = content_bbox(out)
            # Never overwrite a usable glyph with a near-empty wireframe
            # (re-normalizing already-thin icons was nuking live tray PNGs).
            vis = sum(1 for px in out.getdata() if px[3] > 8)
            if after is None or vis < 120:
                print(f"refuse-empty {path} visible={vis}", file=sys.stderr)
                continue
            out.save(path, format="PNG", compress_level=6)
            changed += 1
            bw = (before[2] - before[0], before[3] - before[1]) if before else None
            aw = (after[2] - after[0], after[3] - after[1]) if after else None
            print(f"ok {path} {bw} -> {aw} visible={vis}")
    print(f"normalized={changed} size={SIZE} fill={fill}")
    return 0 if changed else 1


if __name__ == "__main__":
    raise SystemExit(main())
