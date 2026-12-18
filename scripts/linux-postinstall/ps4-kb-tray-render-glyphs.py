#!/usr/bin/env python3
"""Render crisp 48×48 EN/UA language tray glyphs (StatusIcon SoT).

NEVER-AGAIN: do not run these through FILL=0.82 shortcut normalize — that
crushes letterforms. Write only via this script (or checked hand assets).

Usage:
  python3 scripts/linux-postinstall/ps4-kb-tray-render-glyphs.py
  python3 … --out-dir assets/tray
"""
from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = 48
MAX_EDGE = 36


def _font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    # Prefer Apple SF (same family as tray clock). Never FILL-normalize the PNGs.
    cands = [
        "/usr/local/share/fonts/ps4-tray-clock/SFNS.ttf",
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/SFNSMono.ttf",
        str(Path.home() / "Library/Fonts/SF-Pro-Text-Bold.otf"),
        str(Path.home() / "Library/Fonts/SF-Pro-Text-Regular.otf"),
        "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
        "/usr/share/fonts/TTF/DejaVuSans.ttf",
    ]
    for p in cands:
        if Path(p).is_file():
            try:
                return ImageFont.truetype(p, size=size)
            except OSError:
                continue
    return ImageFont.load_default()


def render(text: str) -> Image.Image:
    for fsize in range(34, 20, -1):
        scale = 4
        big = Image.new("L", (SIZE * scale, SIZE * scale), 0)
        dr = ImageDraw.Draw(big)
        font4 = _font(fsize * scale)
        bbox = dr.textbbox((0, 0), text, font=font4)
        tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
        if tw <= 0 or th <= 0:
            continue
        if th / scale > MAX_EDGE or tw / scale > MAX_EDGE + 4:
            continue
        x = (SIZE * scale - tw) // 2 - bbox[0]
        y = (SIZE * scale - th) // 2 - bbox[1]
        dr.text((x, y), text, font=font4, fill=255)
        small = big.resize((SIZE, SIZE), Image.LANCZOS)
        small = small.point(lambda p: min(255, int(p * 1.15)) if p > 20 else 0)
        return Image.merge(
            "RGBA",
            (
                Image.new("L", (SIZE, SIZE), 255),
                Image.new("L", (SIZE, SIZE), 255),
                Image.new("L", (SIZE, SIZE), 255),
                small,
            ),
        )
    raise SystemExit(f"failed to fit glyph: {text}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--out-dir",
        type=Path,
        default=Path(__file__).resolve().parents[2] / "assets" / "tray",
    )
    args = ap.parse_args()
    out: Path = args.out_dir
    out.mkdir(parents=True, exist_ok=True)
    en = render("EN")
    ua = render("UA")
    en.save(out / "ps4-kb-tray-en.png")
    ua.save(out / "ps4-kb-tray-ua.png")
    en.save(out / "ps4-kb-tray.png")
    en.save(out / "ps4-lang-tray.png")
    print(f"OK wrote EN/UA glyphs → {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
