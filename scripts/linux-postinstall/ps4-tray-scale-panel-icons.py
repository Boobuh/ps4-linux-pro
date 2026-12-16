#!/usr/bin/env python3
"""Zoom Papirus wifi + volume panel glyphs so they match custom 48px tray icons.

nm-applet / pasystray use theme icons with heavy padding → look smaller than
LAN / Lightshot / EN StatusIcons that fill the canvas. Writes PNG overrides
into Papirus panel/status dirs (no replacement index.theme — keep system
Papirus index so the rest of the theme still resolves).
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    print("Pillow required", file=sys.stderr)
    sys.exit(1)

PREFIXES = (
    "nm-signal-",
    "network-wireless-",
    "audio-volume-",
    "nm-device-wireless",
    "nm-device-wired",
    "nm-no-connection",
    "nm-adhoc",
)

# Match LAN tray PNG content (~1–4px margin → bold fill like custom StatusIcons)
FILL = 0.98
# Papirus ships panel SVGs at these sizes (no 48x48/panel in stock theme)
SIZES = (16, 22, 24, 48)
PAPIRUS_ROOT = Path("/usr/share/icons/Papirus")
RSVG = "/usr/bin/rsvg-convert"


def content_bbox(im: Image.Image):
    im = im.convert("RGBA")
    px = im.load()
    xs, ys = [], []
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if a < 28:
                continue
            if r + g + b < 60 and a < 200:
                continue
            xs.append(x)
            ys.append(y)
    if not xs:
        return None
    return min(xs), min(ys), max(xs), max(ys)


def whiten(im: Image.Image) -> Image.Image:
    """Force glyph to solid white (LAN/EN style) keeping alpha."""
    im = im.convert("RGBA")
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if a <= 0:
                continue
            # Keep anti-alias alpha; crush color to white
            px[x, y] = (255, 255, 255, a)
    return im


def zoom_rgba(im: Image.Image, size: int, fill: float = FILL) -> Image.Image:
    im = whiten(im.convert("RGBA"))
    box = content_bbox(im)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    # Pillow on console may be <9 (no Image.Resampling)
    resample = getattr(getattr(Image, "Resampling", Image), "LANCZOS", Image.LANCZOS)
    if not box:
        fitted = im.resize((size, size), resample)
        out.alpha_composite(fitted)
        return out
    l, t, r, b = box
    cropped = im.crop((l, t, r + 1, b + 1))
    cw, ch = cropped.size
    target = max(1, int(size * fill))
    scale = target / max(cw, ch)
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    scaled = cropped.resize((nw, nh), resample)
    out.alpha_composite(scaled, ((size - nw) // 2, (size - nh) // 2))
    return out


def render_svg(svg: Path, px: int, dest: Path) -> bool:
    if not os.path.isfile(RSVG):
        return False
    dest.parent.mkdir(parents=True, exist_ok=True)
    over = max(px * 3, 96)
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        tmp_path = Path(tmp.name)
    try:
        subprocess.run(
            [RSVG, "-w", str(over), "-h", str(over), "-o", str(tmp_path), str(svg)],
            check=True,
            capture_output=True,
        )
        zoom_rgba(Image.open(tmp_path), px).save(dest, "PNG")
        return True
    except (subprocess.CalledProcessError, OSError, ValueError) as e:
        print(f"warn: {svg.name}: {e}", file=sys.stderr)
        return False
    finally:
        tmp_path.unlink(missing_ok=True)


def _match_name(name: str) -> bool:
    for p in PREFIXES:
        if p.endswith("-"):
            if name.startswith(p):
                return True
        elif name == p or name.startswith(p + ".") or name.startswith(p + "-"):
            return True
    return False


def iter_source_svgs() -> list[Path]:
    out: list[Path] = []
    seen = set()
    for sub in ("panel", "status", "devices", "apps"):
        src_dir = PAPIRUS_ROOT / "24x24" / sub
        if not src_dir.is_dir():
            continue
        for p in sorted(src_dir.iterdir()):
            if p.suffix != ".svg" or not _match_name(p.stem):
                continue
            if p.stem in seen:
                continue
            seen.add(p.stem)
            out.append(p)
    return out


def install_tree(dest_root: Path, svgs: list[Path]) -> int:
    n = 0
    for size in SIZES:
        panel = dest_root / f"{size}x{size}" / "panel"
        status = dest_root / f"{size}x{size}" / "status"
        panel.mkdir(parents=True, exist_ok=True)
        status.mkdir(parents=True, exist_ok=True)
        for svg in svgs:
            png_panel = panel / f"{svg.stem}.png"
            if render_svg(svg, size, png_panel):
                n += 1
                shutil.copy2(png_panel, status / f"{svg.stem}.png")
    return n


def gtk_update_cache(path: Path) -> None:
    # Only if this tree has index.theme (system Papirus); skip overlay-only trees
    if not (path / "index.theme").is_file():
        return
    for cmd in (
        ["gtk-update-icon-cache", "-f", "-t", str(path)],
        ["gtk-update-icon-cache-3.0", "-f", "-t", str(path)],
    ):
        try:
            subprocess.run(cmd, capture_output=True, timeout=20)
            return
        except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
            continue


def chown_tree(path: Path, user: str = "psxita") -> None:
    try:
        import pwd

        pw = pwd.getpwnam(user)
        for root, _dirs, files in os.walk(path):
            os.chown(root, pw.pw_uid, pw.pw_gid)
            for f in files:
                os.chown(os.path.join(root, f), pw.pw_uid, pw.pw_gid)
    except (KeyError, OSError):
        pass


def main() -> int:
    if not PAPIRUS_ROOT.is_dir():
        print("Papirus not installed", file=sys.stderr)
        return 1
    if not os.path.isfile(RSVG):
        print("rsvg-convert missing", file=sys.stderr)
        return 1
    svgs = iter_source_svgs()
    if not svgs:
        print("no source SVGs", file=sys.stderr)
        return 1

    # Home overlays need a real index.theme so GTK merges them with system Papirus.
    # Never put a Papirus index under /usr/local/share/icons — XDG_DATA_DIRS often
    # prefers /usr/local and a partial tree blanks nm-applet.
    dests = [
        Path("/home/psxita/.icons/Papirus"),
        Path("/home/psxita/.local/share/icons/Papirus"),
        Path("/ps4hdd/system/boot/icons-Papirus"),
    ]
    # Clean broken overlay from earlier deploys
    broken = Path("/usr/local/share/icons/Papirus")
    if (broken / "index.theme").is_file():
        try:
            (broken / "index.theme").unlink()
            print(f"removed shadowing {broken / 'index.theme'}")
        except OSError as e:
            print(f"warn: could not remove {broken / 'index.theme'}: {e}", file=sys.stderr)

    total = 0
    sys_index = PAPIRUS_ROOT / "index.theme"
    for dest in dests:
        try:
            dest.mkdir(parents=True, exist_ok=True)
        except OSError as e:
            print(f"skip {dest}: {e}", file=sys.stderr)
            continue
        if sys_index.is_file():
            try:
                shutil.copy2(sys_index, dest / "index.theme")
            except OSError:
                pass
        n = install_tree(dest, svgs)
        gtk_update_cache(dest)
        print(f"{dest}: wrote {n} pngs from {len(svgs)} svgs")
        total += n
        if str(dest).startswith("/home/psxita"):
            chown_tree(dest)

    # Ensure XDG icon search sees /usr/local (wrappers already often set this)
    print(f"OK total_png_writes={total} fill={FILL}")
    return 0 if total else 1


if __name__ == "__main__":
    sys.exit(main())
