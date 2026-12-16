#!/usr/bin/env python3
"""HQ PS4 Arch boot splash — 4K master → ladder, animated GIF source, 12-frame spinner.

Boot path (initramfs) cannot decode GIF — busybox has no decoder. We ship:
  • one animated GIF per resolution (compact editable source / HDD-friendly)
  • pre-baked .fbraw frames for paint via dd (1080p + 720p into initramfs)

Generate order: compose at 4K → downscale to 1440p / 1080p / 720p.
"""
from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "boot-splash"
PS3 = (0, 112, 209)  # #0070D1 PlayStation blue
FRAMES = 12
# Highest → lowest (user ladder). Boot sync bakes 1080p (+720p fallback).
SIZES = {
    "2160p": (3840, 2160),
    "1440p": (2560, 1440),
    "1080p": (1920, 1080),
    "720p": (1280, 720),
}
# Full frame sets for these only (initramfs size / RAM). Higher res: GIF + static.
BOOT_FRAME_TAGS = ("1080p", "720p")
GIF_MS = 83  # ~12 fps → 1 spin/sec


def _bg_ref(im: Image.Image) -> tuple[float, float, float]:
    im = im.convert("RGB")
    w, h = im.size
    samples = []
    for x0, y0 in ((0, 0), (w - 8, 0), (0, h - 8), (w - 8, h - 8)):
        patch = im.crop((max(0, x0), max(0, y0), min(w, x0 + 8), min(h, y0 + 8)))
        samples.extend(list(patch.getdata()))
    samples.sort()
    mid = samples[len(samples) // 2]
    return float(mid[0]), float(mid[1]), float(mid[2])


def soft_key_to_white(im: Image.Image, mode: str = "auto") -> Image.Image:
    base = im.convert("RGBA")
    w0, h0 = base.size
    hi = base.resize((w0 * 4, h0 * 4), Image.Resampling.LANCZOS)
    px = hi.load()
    w, h = hi.size
    br, bg, bb = _bg_ref(hi)

    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    opx = out.load()

    for y in range(h):
        for x in range(w):
            r, g, b, a0 = px[x, y]
            db = math.sqrt((r - br) ** 2 + (g - bg) ** 2 + (b - bb) ** 2)
            luma = 0.2126 * r + 0.7152 * g + 0.0722 * b

            if mode == "arch":
                cyan = b > 120 and g > 90 and (b - r) > 25 and luma > 90
                white = luma > 175 and abs(r - g) < 40 and abs(g - b) < 40
                strength = 0.0
                if white:
                    strength = min(1.0, (luma - 150) / 80.0)
                elif cyan:
                    strength = min(1.0, (db - 35) / 90.0)
                elif db > 40 and luma > 100:
                    strength = min(0.55, (db - 40) / 120.0)
            elif mode == "ps4":
                white = luma > 160 and min(r, g, b) > 140
                if white:
                    strength = min(1.0, (luma - 140) / 90.0)
                elif db > 50 and luma > 120:
                    strength = min(0.7, (luma - 110) / 100.0)
                else:
                    strength = 0.0
            else:
                if db < 28:
                    strength = 0.0
                else:
                    strength = min(1.0, (db - 28) / 100.0) * min(1.0, luma / 200.0)

            if strength <= 0.02:
                continue
            alpha = int(max(0, min(255, strength * 255)))
            opx[x, y] = (255, 255, 255, alpha)

    out = out.filter(ImageFilter.MedianFilter(size=3))
    px2 = out.load()
    for y in range(out.height):
        for x in range(out.width):
            r, g, b, a = px2[x, y]
            if a > 0:
                px2[x, y] = (255, 255, 255, a)

    bbox = out.split()[-1].getbbox()
    if bbox:
        pad = 8
        l, t, r, b = bbox
        out = out.crop(
            (max(0, l - pad), max(0, t - pad), min(out.width, r + pad), min(out.height, b + pad))
        )
    ow, oh = out.size
    out = out.resize((max(1, ow // 4), max(1, oh // 4)), Image.Resampling.LANCZOS)
    return out


def load_logo(candidates: list[Path], mode: str) -> Image.Image:
    for p in candidates:
        if not p.is_file():
            continue
        print(f"  logo source: {p.name} ({mode})")
        im = Image.open(p).convert("RGBA")
        name = p.name.lower()
        if "white" in name or "official" in name:
            px = im.load()
            w, h = im.size
            for y in range(h):
                for x in range(w):
                    r, g, b, a = px[x, y]
                    if a < 8:
                        px[x, y] = (0, 0, 0, 0)
                    else:
                        px[x, y] = (255, 255, 255, a)
            bbox = im.split()[-1].getbbox()
            if bbox:
                pad = 4
                l, t, r, b = bbox
                im = im.crop(
                    (max(0, l - pad), max(0, t - pad), min(w, r + pad), min(h, b + pad))
                )
            return im
        return soft_key_to_white(im, mode=mode)
    raise FileNotFoundError(candidates)


def spinner_frame(size: int, frame: int) -> Image.Image:
    im = Image.new("RGBA", (size * 4, size * 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    S = size * 4
    cx = cy = S / 2
    radius = S * 0.38
    blob = max(10, S // 14)
    for i in range(FRAMES):
        phase = (i - frame) % FRAMES
        t = 1.0 - (phase / (FRAMES - 1))
        alpha = int(40 + 215 * (t**1.6))
        ang = -math.pi / 2 + (2 * math.pi * i / FRAMES)
        x = cx + math.cos(ang) * radius
        y = cy + math.sin(ang) * radius
        d.ellipse((x - blob, y - blob, x + blob, y + blob), fill=(255, 255, 255, alpha))
    im = im.filter(ImageFilter.GaussianBlur(radius=1.2))
    return im.resize((size, size), Image.Resampling.LANCZOS)


def fit_w(im: Image.Image, tw: int) -> Image.Image:
    ratio = tw / max(1, im.width)
    return im.resize((tw, max(1, int(im.height * ratio))), Image.Resampling.LANCZOS)


def compose(w: int, h: int, arch: Image.Image, ps4: Image.Image, spin: Image.Image) -> Image.Image:
    canvas = Image.new("RGB", (w, h), PS3)
    a = fit_w(arch, int(w * 0.46))
    p = fit_w(ps4, int(w * 0.40))
    s = spin.resize((int(h * 0.11), int(h * 0.11)), Image.Resampling.LANCZOS)
    gap = int(h * 0.055)
    total = a.height + gap + p.height + gap + s.height
    y = (h - total) // 2
    canvas.paste(a, ((w - a.width) // 2, y), a)
    y += a.height + gap
    canvas.paste(p, ((w - p.width) // 2, y), p)
    y += p.height + gap
    canvas.paste(s, ((w - s.width) // 2, y), s)
    return canvas


def to_fbraw(im: Image.Image) -> bytes:
    rgb = im.convert("RGB")
    w, h = rgb.size
    raw = rgb.tobytes()
    out = bytearray(w * h * 4)
    j = 0
    for i in range(0, len(raw), 3):
        r, g, b = raw[i], raw[i + 1], raw[i + 2]
        out[j] = b
        out[j + 1] = g
        out[j + 2] = r
        out[j + 3] = 0
        j += 4
    return bytes(out)


def save_animated_gif(frames: list[Image.Image], path: Path) -> None:
    """Palette GIF — compact single-file source (not used by initramfs paint)."""
    if not frames:
        return
    converted = []
    for im in frames:
        # Solid blue + white logos → small palette; dither off for crisp edges
        converted.append(im.convert("P", palette=Image.Palette.ADAPTIVE, colors=64))
    converted[0].save(
        path,
        save_all=True,
        append_images=converted[1:],
        duration=GIF_MS,
        loop=0,
        optimize=True,
        disposal=2,
    )
    print(f"  GIF {path.name} ({path.stat().st_size // 1024} KiB, {len(frames)} frames)")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    print("Extracting logos (4× soft-key, LANCZOS)…")
    arch = load_logo(
        [
            OUT / "arch-logo-white.png",
            OUT / "arch-logo-official-8000.png",
            OUT / "arch-logo.png",
        ],
        "arch",
    )
    ps4 = load_logo(
        [
            OUT / "ps4-pro-logo-white.png",
            OUT / "ps4-pro-logo-clean.png",
            OUT / "ps4-pro-logo-hq-white.jpg",
            OUT / "ps4-pro-logo.png",
        ],
        "ps4",
    )
    arch.save(OUT / "arch-logo-white.png", compress_level=1)
    ps4.save(OUT / "ps4-pro-logo-white.png", compress_level=1)
    print(f"  arch trimmed {arch.size}, ps4 trimmed {ps4.size}")

    frame_dir = OUT / "frames"
    frame_dir.mkdir(exist_ok=True)
    for old in frame_dir.glob("spinner-*.png"):
        old.unlink()
    for old in OUT.glob("ps4-arch-boot-splash-frame*.fbraw"):
        old.unlink()
    for old in OUT.glob("ps4-arch-boot-splash-*-frame*.fbraw"):
        old.unlink()
    for old in OUT.glob("ps4-arch-boot-splash*.gif"):
        old.unlink()

    mw, mh = SIZES["2160p"]
    print(f"Composing {FRAMES} masters at {mw}x{mh}, then ladder → GIF + fbraw…")

    masters_4k: list[Image.Image] = []
    for fi in range(FRAMES):
        spin = spinner_frame(512, fi)
        spin.save(frame_dir / f"spinner-{fi:02d}.png", compress_level=1)
        masters_4k.append(compose(mw, mh, arch, ps4, spin))

    # One GIF + assets per resolution (4K → 720p)
    gif_frames_by_tag: dict[str, list[Image.Image]] = {}
    for tag, (w, h) in SIZES.items():
        scaled = [
            m.resize((w, h), Image.Resampling.LANCZOS) if (w, h) != (mw, mh) else m.copy()
            for m in masters_4k
        ]
        gif_frames_by_tag[tag] = scaled
        save_animated_gif(scaled, OUT / f"ps4-arch-boot-splash-{tag}.gif")

        # Static preview + fbraw for frame0 at every res
        scaled[0].save(OUT / f"ps4-arch-boot-splash-{tag}.png", compress_level=1)
        (OUT / f"ps4-arch-boot-splash-{w}x{h}.fbraw").write_bytes(to_fbraw(scaled[0]))

        if tag in BOOT_FRAME_TAGS:
            for fi, im in enumerate(scaled):
                raw = to_fbraw(im)
                named = OUT / f"ps4-arch-boot-splash-{w}x{h}-frame{fi:02d}.fbraw"
                named.write_bytes(raw)
                if tag == "1080p":
                    # Legacy names expected by initramfs bake / pick_frame
                    (OUT / f"ps4-arch-boot-splash-frame{fi:02d}.fbraw").write_bytes(raw)

    # Canonical aliases
    f1080 = gif_frames_by_tag["1080p"][0]
    f1080.save(OUT / "ps4-arch-boot-splash.png", compress_level=1)
    f1080.save(OUT / "ps4-arch-boot-splash.jpg", quality=95, subsampling=0)
    f1080.save(OUT / "ps4-arch-boot-splash-master.png", compress_level=1)
    (OUT / "ps4-arch-boot-splash-1080p.fbraw").write_bytes(to_fbraw(f1080))
    (OUT / "ps4-arch-boot-splash-1920x1080.fbraw").write_bytes(to_fbraw(f1080))
    gif_frames_by_tag["2160p"][0].save(OUT / "ps4-arch-boot-splash-2160p.png", compress_level=1)
    (OUT / "ps4-arch-boot-splash-3840x2160.fbraw").write_bytes(to_fbraw(gif_frames_by_tag["2160p"][0]))

    # Primary single GIF (1080p) — HDD-friendly SoT instead of 12× fbraw uploads
    save_animated_gif(gif_frames_by_tag["1080p"], OUT / "ps4-arch-boot-splash.gif")

    f0 = (OUT / "ps4-arch-boot-splash-frame00.fbraw").read_bytes()
    f1 = (OUT / "ps4-arch-boot-splash-frame01.fbraw").read_bytes()
    f6 = (OUT / "ps4-arch-boot-splash-frame06.fbraw").read_bytes()
    assert f0 != f1 != f6, "frames identical — spinner broken"
    assert len(f0) == 1920 * 1080 * 4
    print(
        f"OK splash ladder + GIFs + {FRAMES} boot frames (1080p/720p) → {OUT}\n"
        "NOTE: initramfs paints .fbraw only; GIF is source/preview (no busybox GIF decode)."
    )


if __name__ == "__main__":
    main()
