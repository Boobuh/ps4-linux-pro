#!/usr/bin/env python3
"""Render crisp 48×48 EN/UA language tray glyphs (StatusIcon SoT).

NEVER-AGAIN: do not run these through FILL=0.82 shortcut normalize — that
crushes letterforms. Write only via this script (or checked hand assets).

Boot distortion (2026-12-18): thin SF strokes → Dock/HDMI shreds into a
barcode. Render bold + 1px dilate so StatusIcon stays readable at 46–48px.

Usage:
  python3 scripts/linux-postinstall/ps4-kb-tray-render-glyphs.py
  python3 … --out-dir assets/tray
"""
from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

SIZE = 48
MAX_EDGE = 38
# Match JWM tray fill — NEVER alpha-only glyphs (Dock StatusIcon shreds AA into
# barcode / junk icons over HDMI). Opaque bg + white ink is the durable SoT.
TRAY_BG = (41, 53, 59, 255)
REPO = Path(__file__).resolve().parents[2]


def _font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    # Prefer Apple SF (same family as tray clock). Never FILL-normalize the PNGs.
    cands = [
        str(REPO / "assets/fonts/tray-clock/SFNS.ttf"),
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


def _draw_bold_text(
    dr: ImageDraw.ImageDraw,
    xy: tuple[int, int],
    text: str,
    font: ImageFont.ImageFont,
    fill: int = 255,
) -> None:
    """Faux-bold: stamp glyph with a 1px neighborhood (StatusIcon-safe weight)."""
    x, y = xy
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            if dx == 0 and dy == 0:
                continue
            dr.text((x + dx, y + dy), text, font=font, fill=fill)
    dr.text((x, y), text, font=font, fill=fill)


def render(text: str) -> Image.Image:
    for fsize in range(36, 22, -1):
        scale = 4
        big = Image.new("L", (SIZE * scale, SIZE * scale), 0)
        dr = ImageDraw.Draw(big)
        font4 = _font(fsize * scale)
        # Measure with bold footprint so fit check matches final ink
        bbox = dr.textbbox((0, 0), text, font=font4)
        tw = (bbox[2] - bbox[0]) + 2 * scale  # faux-bold pad
        th = (bbox[3] - bbox[1]) + 2 * scale
        if tw <= 0 or th <= 0:
            continue
        if th / scale > MAX_EDGE or tw / scale > MAX_EDGE + 6:
            continue
        x = (SIZE * scale - (bbox[2] - bbox[0])) // 2 - bbox[0]
        y = (SIZE * scale - (bbox[3] - bbox[1])) // 2 - bbox[1]
        _draw_bold_text(dr, (x, y), text, font4, fill=255)
        small = big.resize((SIZE, SIZE), Image.LANCZOS)
        # One-pixel dilate keeps strokes solid after Dock 46px scale / HDMI
        small = small.filter(ImageFilter.MaxFilter(3))
        small = small.point(lambda p: 255 if p > 40 else (min(255, int(p * 1.25)) if p > 12 else 0))
        out = Image.new("RGBA", (SIZE, SIZE), TRAY_BG)
        ink = Image.merge(
            "RGBA",
            (
                Image.new("L", (SIZE, SIZE), 255),
                Image.new("L", (SIZE, SIZE), 255),
                Image.new("L", (SIZE, SIZE), 255),
                small,
            ),
        )
        out.alpha_composite(ink)
        # Flatten fully opaque (no residual alpha for Dock compositors)
        flat = Image.new("RGBA", (SIZE, SIZE), TRAY_BG)
        flat.paste(out, mask=out.split()[-1])
        return flat.convert("RGBA")
    raise SystemExit(f"failed to fit glyph: {text}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--out-dir",
        type=Path,
        default=REPO / "assets" / "tray",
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
    print(f"OK wrote bold EN/UA glyphs → {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
