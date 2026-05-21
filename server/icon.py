"""
Render Minecraft item textures as CC:Tweaked blit data.

Each CC character cell can render a 2x3 subpixel grid using the special
characters \\128-\\159. We pack 6 subpixels into one cell by:
  - Treating subpixel 0 (top-left) as "implicit": if it's the foreground
    color, we invert the cell and swap fg/bg colors.
  - The remaining 5 subpixels form a 5-bit char index (0-31).
  - Character = 128 + char_index.

Output is a dict matching term.blit's signature:
  { "text": ["...", ...], "fg": ["...", ...], "bg": ["...", ...] }
"""

import hashlib
import io
import json
import os
from pathlib import Path

import requests
from PIL import Image

# CC:Tweaked default palette for advanced computers.
# Indexed by the hex char that term.blit expects.
CC_PALETTE = {
    "0": (0xF0, 0xF0, 0xF0),  # white
    "1": (0xF2, 0xB2, 0x33),  # orange
    "2": (0xE5, 0x7F, 0xD8),  # magenta
    "3": (0x99, 0xB2, 0xF2),  # lightBlue
    "4": (0xDE, 0xDE, 0x6C),  # yellow
    "5": (0x7F, 0xCC, 0x19),  # lime
    "6": (0xF2, 0xB2, 0xCC),  # pink
    "7": (0x4C, 0x4C, 0x4C),  # gray
    "8": (0x99, 0x99, 0x99),  # lightGray
    "9": (0x4C, 0x99, 0xB2),  # cyan
    "a": (0xB2, 0x66, 0xE5),  # purple
    "b": (0x33, 0x66, 0xCC),  # blue
    "c": (0x7F, 0x66, 0x4C),  # brown
    "d": (0x57, 0xA6, 0x4E),  # green
    "e": (0xCC, 0x4C, 0x4C),  # red
    "f": (0x11, 0x11, 0x11),  # black
}

# Mirror of vanilla Minecraft assets. Reliable, browseable, pinned to a version.
TEXTURE_BASE = "https://raw.githubusercontent.com/InventivetalentDev/minecraft-assets/1.21/assets/minecraft/textures"

def _resolve_cache_dir() -> Path:
    candidates = [
        os.environ.get("ICON_CACHE_DIR"),
        "/cache/icons",
        "/tmp/icons",
    ]
    for c in candidates:
        if not c:
            continue
        p = Path(c)
        try:
            p.mkdir(parents=True, exist_ok=True)
            # Sanity-check writability.
            test = p / ".write-test"
            test.write_text("ok")
            test.unlink(missing_ok=True)
            return p
        except (OSError, PermissionError):
            continue
    # Last resort: don't crash, just skip caching by pointing at a path
    # we know we'll fail to write to silently.
    return Path("/tmp/icons-nocache")


CACHE_DIR = _resolve_cache_dir()


def _nearest_color(rgb):
    """Find the nearest CC palette color for an RGB tuple."""
    best_key, best_dist = "f", float("inf")
    for key, prgb in CC_PALETTE.items():
        d = (rgb[0] - prgb[0]) ** 2 + (rgb[1] - prgb[1]) ** 2 + (rgb[2] - prgb[2]) ** 2
        if d < best_dist:
            best_key, best_dist = key, d
    return best_key


def _render_cell(subpixels):
    """Encode 6 subpixels (RGBA tuples or None) as (char, fg, bg) blit triple."""
    # Map each subpixel to a palette key. Transparent = sentinel "_".
    keys = []
    for sp in subpixels:
        if sp is None or sp[3] < 128:
            keys.append("_")
        else:
            keys.append(_nearest_color(sp[:3]))

    # Count occurrences. Drop transparent — treat as the "less common" color
    # by mapping to black if everything is opaque, else propagate transparency.
    counts = {}
    for k in keys:
        counts[k] = counts.get(k, 0) + 1

    # Pick the two most common opaque colors.
    sorted_colors = sorted(
        [(k, c) for k, c in counts.items() if k != "_"],
        key=lambda x: -x[1],
    )
    if not sorted_colors:
        return " ", "f", "f"
    if len(sorted_colors) == 1:
        c = sorted_colors[0][0]
        return " ", c, c

    fg, bg = sorted_colors[0][0], sorted_colors[1][0]
    # Map transparent subpixels to bg so they blend.
    keys = [bg if k == "_" else k for k in keys]

    # Build bitmask of which subpixels are fg.
    bits = 0
    for i, k in enumerate(keys):
        if k == fg:
            bits |= 1 << i

    # Bit 0 (top-left) is implicit: if set, invert and swap colors.
    if bits & 1:
        bits = (~bits) & 0x3F
        fg, bg = bg, fg

    char_idx = (bits >> 1) & 0x1F
    return chr(128 + char_idx), fg, bg


def render_blit(image: Image.Image, char_w: int, char_h: int) -> dict:
    """Render a PIL Image as CC blit data at char_w x char_h character size."""
    target_w, target_h = char_w * 2, char_h * 3
    img = image.convert("RGBA").resize((target_w, target_h), Image.LANCZOS)
    pixels = img.load()

    text_lines, fg_lines, bg_lines = [], [], []
    for cy in range(char_h):
        tline, fline, bline = [], [], []
        for cx in range(char_w):
            subs = []
            for sy in range(3):
                for sx in range(2):
                    subs.append(pixels[cx * 2 + sx, cy * 3 + sy])
            ch, fg, bg = _render_cell(subs)
            tline.append(ord(ch))    # send as byte values (avoid UTF-8 round-trip)
            fline.append(fg)
            bline.append(bg)
        text_lines.append(tline)
        fg_lines.append("".join(fline))
        bg_lines.append("".join(bline))

    return {"text": text_lines, "fg": fg_lines, "bg": bg_lines}


def _fetch_vanilla_texture(item_id: str) -> bytes | None:
    """Fetch a vanilla Minecraft texture by item ID. Returns PNG bytes or None."""
    if ":" not in item_id:
        item_id = f"minecraft:{item_id}"
    namespace, name = item_id.split(":", 1)
    if namespace != "minecraft":
        return None
    # Try the item folder first, then the block folder.
    for kind in ("item", "block"):
        url = f"{TEXTURE_BASE}/{kind}/{name}.png"
        try:
            r = requests.get(url, timeout=5)
            if r.status_code == 200:
                return r.content
        except requests.RequestException:
            continue
    return None


def _fallback_blit(item_id: str, char_w: int, char_h: int) -> dict:
    """Generate a colored placeholder when no texture is available."""
    digest = hashlib.md5(item_id.encode()).digest()
    keys = list(CC_PALETTE.keys())
    color = keys[digest[0] % len(keys)]
    return {
        "text": [[ord(" ")] * char_w for _ in range(char_h)],
        "fg":   [color * char_w for _ in range(char_h)],
        "bg":   [color * char_w for _ in range(char_h)],
    }


CACHE_VERSION = 2  # bump to invalidate older formats

def _cache_path(item_id: str, char_w: int, char_h: int) -> Path:
    safe = item_id.replace(":", "_").replace("/", "_")
    return CACHE_DIR / f"v{CACHE_VERSION}_{safe}_{char_w}x{char_h}.json"


def get_icon(item_id: str, char_w: int = 3, char_h: int = 1) -> dict:
    """Return cached blit data for an item, fetching+rendering if needed."""
    cf = _cache_path(item_id, char_w, char_h)
    if cf.exists():
        try:
            return json.loads(cf.read_text())
        except Exception:
            pass

    png = _fetch_vanilla_texture(item_id)
    if png is None:
        icon = _fallback_blit(item_id, char_w, char_h)
    else:
        try:
            img = Image.open(io.BytesIO(png))
            # Many block textures are animations (vertical strip). Crop to the
            # first frame (a square at the top).
            if img.height > img.width:
                img = img.crop((0, 0, img.width, img.width))
            icon = render_blit(img, char_w, char_h)
        except Exception:
            icon = _fallback_blit(item_id, char_w, char_h)

    try:
        cf.write_text(json.dumps(icon))
    except Exception:
        pass
    return icon
