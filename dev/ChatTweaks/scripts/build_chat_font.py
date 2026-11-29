"""Build Chat Tweaks' own chat font: a Diesel .font + uncompressed .dds atlas with wide Unicode coverage.

Sources (all SIL OFL, files in ChatTweaks/fonts, licenses copied next to the output):
  1. JetBrains Mono (Medium)    main chat font: Latin, Greek, Cyrillic incl. Ukrainian, punctuation
     Roboto Condensed, Noto Sans  letters and currency JetBrains Mono lacks (e.g. ₴)
  2. Noto Sans Math             arrows, math operators, letterlike symbols, super/subscripts, number forms
  3. Noto Emoji (Medium)        emoji, one colour (U+1F000 and up)
  4. Noto Sans Symbols 2        technical symbols, box drawing, shapes, misc symbols, dingbats, braille
Earlier sources win when several cover a code point.

Metrics copy the game's fonts/font_small (line height 20, cap height 14, baseline 17 px from the line top), so the
chat keeps its size and spacing. Variation selectors, ZWJ and skin-tone modifiers get zero-width glyphs so emoji
sequences don't print "_" for their invisible parts.

.font layout (64-bit, as read from the game's own files):
  header 0xA8 bytes: glyphs (count, capacity, ptr), 2x u64 0, charmap (count, capacity, ptr), u64 0, u64 1, u64 0,
  kerning (count, capacity, ptr), u64 0, u64 1, u64 0, name ptr; then i32 line height, texture w, texture h, base,
  size, 0.
  glyph (12 bytes): u8 page, u8 channels (15), u8 w, u8 h, u8 advance, i8 xoffset, i8 yoffset, u8 0, u16 x, u16 y
  charmap entry: u32 codepoint, u32 glyph index, sorted by codepoint
  name: NUL-terminated, padded to 4 bytes, then the tag "zS07"

usage: python -I build_chat_font.py [out dir] [preview.png]
"""
import shutil
import struct
import sys
from pathlib import Path

from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FONTS = ROOT / "fonts"

LINE_HEIGHT = 20
BASELINE = 17  # px from line top, measured on the game's font_small texture
CAP_HEIGHT = 14
HEADER_BASE, HEADER_SIZE = 19, 21  # same header values as fonts/font_small
ATLAS_W = 2048
PAD = 1
NAME = "ChatTweaks Chat"

ZERO_WIDTH = (
    [0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x2060, 0xFEFF, 0x20E3]
    + list(range(0xFE00, 0xFE10))  # variation selectors (emoji/text presentation)
    + list(range(0x1F3FB, 0x1F400))  # skin tone modifiers
    + list(range(0xE0020, 0xE0080))  # tag characters (flag sequences)
)

MATH_RANGES = [(0x2070, 0x209F), (0x2100, 0x218F), (0x2190, 0x21FF), (0x2200, 0x22FF), (0x27C0, 0x27EF),
               (0x27F0, 0x27FF), (0x2900, 0x2AFF)]


def in_ranges(cp, ranges):
    return any(a <= cp <= b for a, b in ranges)


EMOJI_SOURCE = 5  # index in source_list(), rendered a little larger


def text_range(cp):
    return cp < 0x2070 or 0x20A0 <= cp <= 0x20CF or cp in (0x2116, 0x2122)


def source_list():
    # (path, variation axes or None, code point filter). A final pass fills remaining gaps from any source.
    return [
        (FONTS / "JetBrainsMono[wght].ttf", [500], text_range),
        (FONTS / "RobotoCondensed[wght].ttf", [500], text_range),
        (FONTS / "NotoSans[wdth,wght].ttf", [500, 75], text_range),  # wght, wdth (condensed, like Roboto Condensed)
        (FONTS / "NotoSansMath-Regular.ttf", None, lambda cp: in_ranges(cp, MATH_RANGES)),
        (FONTS / "NotoSansSymbols[wght].ttf", [500], lambda cp: cp >= 0x2070),
        (FONTS / "NotoEmoji[wght].ttf", [500], lambda cp: cp >= 0x1F000),
        (FONTS / "NotoSansSymbols2-Regular.ttf", None, lambda cp: cp >= 0x2070),
    ]


def load_pil_font(path, axes, px):
    f = ImageFont.truetype(str(path), px)
    if axes is not None:
        try:
            f.set_variation_by_axes(axes)
        except Exception:  # noqa: BLE001 - static font or no variation support; use default instance
            pass
    return f


def cap_scaled_font(path, weight, cap_px):
    """Pick the pixel size whose 'H' (or a tall symbol) is cap_px tall."""
    probe = load_pil_font(path, weight, 100)
    for ch in ("H", "∑", "\U0001F600", "█"):
        bbox = probe.getbbox(ch, anchor="ls")
        if bbox and bbox[3] > bbox[1]:
            h = bbox[3] - bbox[1]
            break
    else:
        h = 70
    px = max(6, round(100 * cap_px / h))
    return load_pil_font(path, weight, px)


def collect():
    chosen = {}  # cp -> source index
    sources = source_list()
    cmaps = [TTFont(str(path), lazy=True).getBestCmap() for path, *_ in sources]
    skip = set(ZERO_WIDTH)
    for si, (_, _, keep) in enumerate(sources):
        for cp in cmaps[si]:
            if cp not in chosen and cp >= 0x20 and cp not in skip and keep(cp):
                chosen[cp] = si
    # Gaps: symbols the preferred source lacks (e.g. ₴ is only in Noto Sans, ☺ ♪ only in Noto Sans Symbols).
    for si in range(len(sources)):
        for cp in cmaps[si]:
            if (cp not in chosen and cp >= 0x20 and cp not in skip and (cp < 0x2070 or cp >= 0x20A0)
                    and not 0x1D000 <= cp <= 0x1EEFF):  # skip math alphanumerics etc. to keep the atlas small
                chosen[cp] = si
    return sources, chosen


def render(sources, chosen):
    fonts = []
    for si, (path, weight, _) in enumerate(sources):
        target = CAP_HEIGHT if si != EMOJI_SOURCE else CAP_HEIGHT + 2  # emoji a touch larger than capitals
        fonts.append(cap_scaled_font(path, weight, target))

    glyphs = []  # (cp, image or None, advance, xoff, yoff)
    for cp in sorted(chosen):
        f = fonts[chosen[cp]]
        ch = chr(cp)
        adv = max(0, round(f.getlength(ch)))
        bbox = f.getbbox(ch, anchor="ls")
        if not bbox or bbox[2] <= bbox[0] or bbox[3] <= bbox[1]:
            glyphs.append((cp, None, adv, 0, 0))
            continue
        w, h = bbox[2] - bbox[0], bbox[3] - bbox[1]
        if w > 255 or h > 255:
            continue
        img = Image.new("L", (w, h), 0)
        ImageDraw.Draw(img).text((-bbox[0], -bbox[1]), ch, font=f, fill=255, anchor="ls")
        if adv > 255:
            adv = 255
        glyphs.append((cp, img, adv, max(-128, min(127, bbox[0])), max(-128, min(127, BASELINE + bbox[1]))))
    for cp in ZERO_WIDTH:
        glyphs.append((cp, None, 0, 0, 0))
    # A visible fallback box for U+FFFD.
    box = Image.new("L", (8, CAP_HEIGHT), 0)
    ImageDraw.Draw(box).rectangle((0, 0, 7, CAP_HEIGHT - 1), outline=255)
    glyphs.append((0xFFFD, box, 10, 1, BASELINE - CAP_HEIGHT))
    seen, unique = set(), []
    for g in glyphs:
        if g[0] not in seen:
            seen.add(g[0])
            unique.append(g)
    return unique


def pack(glyphs):
    """Shelf-pack glyph images; returns placements {cp: (x, y)} and the atlas height (power of two)."""
    x = y = shelf_h = 0
    places = {}
    for cp, img, *_ in sorted(glyphs, key=lambda g: -(g[1].height if g[1] else 0)):
        if img is None:
            continue
        w, h = img.width + PAD, img.height + PAD
        if x + w > ATLAS_W:
            x, y, shelf_h = 0, y + shelf_h, 0
        places[cp] = (x, y)
        x += w
        shelf_h = max(shelf_h, h)
    used = y + shelf_h
    height = 1
    while height < used:
        height *= 2
    return places, height


def write_dds(path, atlas):
    w, h = atlas.size
    header = struct.pack(
        "<4s7I44x8I5I",
        b"DDS ", 124, 0x100F, h, w, w * 4, 0, 1,  # size, flags (caps|height|width|pitch|pixelformat), h, w, pitch, depth, mips
        32, 0x41, 0, 32, 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000,  # pixel format: RGB|ALPHAPIXELS, A8R8G8B8
        0x1000, 0, 0, 0, 0,  # caps: texture
    )
    r, g, b, a = atlas.split()
    path.write_bytes(header + Image.merge("RGBA", (b, g, r, a)).tobytes())  # BGRA byte order


def write_font(path, glyphs, places, tex_w, tex_h):
    records, cmap = [], []
    for cp, img, adv, xo, yo in glyphs:
        if img is not None:
            px, py = places[cp]
            w, h = img.width, img.height
        else:
            px = py = w = h = 0
        cmap.append((cp, len(records)))
        records.append(struct.pack("<BBBBBbbBHH", 0, 15, w, h, adv, xo, yo, 0, px, py))
    cmap.sort()

    p_glyph = 0xA8
    p_cmap = p_glyph + 12 * len(records)
    p_name = p_cmap + 8 * len(cmap)
    name = NAME.encode("ascii") + b"\0"
    name += b"\0" * (-len(name) % 4)
    header = struct.pack(
        "<18Q6i",
        len(records), len(records), p_glyph, 0, 0,
        len(cmap), len(cmap), p_cmap, 0, 1, 0,
        0, 0, 0, 0, 1, 0,
        p_name,
        LINE_HEIGHT, tex_w, tex_h, HEADER_BASE, HEADER_SIZE, 0,
    )
    assert len(header) == 0xA8
    body = b"".join(records) + b"".join(struct.pack("<2I", cp, gi) for cp, gi in cmap)
    path.write_bytes(header + body + name + b"zS07")


def preview(path, glyphs, places, atlas, sample):
    by_cp = {g[0]: g for g in glyphs}
    img = Image.new("RGB", (1400, 40 * len(sample) + 20), (20, 24, 32))
    for row, line in enumerate(sample):
        x, top = 10, 10 + row * 40
        for ch in line:
            g = by_cp.get(ord(ch))
            if g is None:
                g = by_cp[0xFFFD]
            cp, gimg, adv, xo, yo = g
            if gimg is not None:
                gx, gy = places[cp]
                glyph = atlas.crop((gx, gy, gx + gimg.width, gy + gimg.height))
                img.paste((235, 235, 235), (x + xo, top + yo), glyph.getchannel("A"))
            x += adv
    img = img.resize((img.width * 2, img.height * 2), Image.NEAREST)
    img.save(path)


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    out_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT.parent.parent / "mods" / "ChatTweaks" / "assets" / "fonts" / "chattweaks"
    out_dir.mkdir(parents=True, exist_ok=True)

    sources, chosen = collect()
    glyphs = render(sources, chosen)
    places, tex_h = pack(glyphs)
    atlas = Image.new("RGBA", (ATLAS_W, tex_h), (255, 255, 255, 0))
    for cp, img, *_ in glyphs:
        if img is not None:
            white = Image.new("RGBA", img.size, (255, 255, 255, 0))
            white.putalpha(img)
            atlas.paste(white, places[cp])

    write_dds(out_dir / "chat.dds", atlas)
    write_font(out_dir / "chat.font", glyphs, places, ATLAS_W, tex_h)
    for lic in FONTS.glob("OFL-*.txt"):
        shutil.copy(lic, out_dir / lic.name)

    per_source = {}
    for si in chosen.values():
        per_source[si] = per_source.get(si, 0) + 1
    print(f"{len(glyphs)} glyphs, atlas {ATLAS_W}x{tex_h}")
    for si, (path, *_ ) in enumerate(sources):
        print(f"  {path.name}: {per_source.get(si, 0)}")

    if len(sys.argv) > 2:
        preview(Path(sys.argv[2]), glyphs, places, atlas, [
            "Привіт! Їжак, ґанок, Європа — «лапки» № 5, 10 € / $ / ₴",
            "The quick brown fox jumps over the lazy dog 0123456789",
            "Ελληνικά · Čeština · Polski żółć · Türkçe ğış · ß ø å",
            "→ ← ↑ ↓ ⇒ ∞ ≠ ≤ ≥ ± × ÷ √ ∑ ° ™ © ® ½ ² ³",
            "★ ☆ ♥ ♦ ♣ ♠ ✓ ✗ ☺ ☹ ♪ ♫ ☀ ☂ ⚠ ⚡ ■ □ ▲ ▼ ●",
            "😀 😂 😍 😎 😭 👍 👎 🔥 💯 🎉 ❤ 🇺🇦 👋🏽 🤝",
        ])


if __name__ == "__main__":
    main()
