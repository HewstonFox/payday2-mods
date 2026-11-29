"""Redraw the game's Cyrillic fonts (fonts/font_*_cyrillic) from a TrueType font.

Each game font is a .font glyph table plus a DXT5 .texture atlas (white glyphs, shape in alpha). For every
codepoint the fixed game font maps (see fix_cyrillic_fonts.py), the glyph is rendered from the TTF at the size where
its capital Н is as tall as the capital H of the game's Latin font of the same size, sitting on the same baseline,
so mixed Latin/Cyrillic text lines up. Cell height, line height and the other metrics come from the game's file.
The *_shadow variant gets a soft dark drop shadow baked in, like the original.

Kerning is not carried over (the table is written empty).

usage: python -I make_cyrillic_font.py <font.ttf> <out fonts dir> [weight for variable fonts] [scale, 1 = same cap height as Latin] [width, 1 = natural]
       inputs: extracted/fonts (game .font/.dds), extracted/fonts_fixed_cmap (fixed charmaps, for the codepoint list)
"""
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent  # dev/UkrainianLocalization
WORKSPACE = ROOT.parent.parent
GAME = WORKSPACE / "extracted" / "fonts"
FIXED = WORKSPACE / "extracted" / "fonts_fixed_cmap"  # the game fonts with the charmap fix (fix_cyrillic_fonts.py output)

# target font -> Latin font of the same size (for cap height and baseline), shadow?
TARGETS = {
    "font_small_cyrillic": ("font_small", False),
    "font_medium_cyrillic": ("font_medium", False),
    "font_large_cyrillic": ("font_large", False),
    "font_large_cyrillic_shadow": ("font_large", True),
}
PAD = 1  # empty pixels around each glyph in the atlas
SOFT_HYPHEN = chr(0xAD)  # invisible in most TTFs; keep the game glyph


def read_font(path):
    b = path.read_bytes()
    q = lambda o: struct.unpack_from("<Q", b, o)[0]
    glyphs = [struct.unpack_from("<BBBBBbbBHH", b, q(0x10) + i * 12) for i in range(q(0x00))]
    cmap = dict(struct.unpack_from("<2I", b, q(0x38) + i * 8) for i in range(q(0x28)))
    line_h, tex_w, tex_h, base, extra = struct.unpack_from("<5I", b, 0x90)
    return dict(raw=b, glyphs=glyphs, cmap=cmap, line_h=line_h, base=base, extra=extra, tex=(tex_w, tex_h))


def latin_metrics(name):
    """Cap height and baseline (relative to the glyph cell top) of the Latin font's H, measured from its atlas."""
    f = read_font(GAME / f"{name}.font")
    tex = Image.open(GAME / f"{name}.dds").convert("RGBA")
    _, _, w, h, _, _, yo, _, x, y = f["glyphs"][f["cmap"][ord("H")]]
    a = tex.crop((x, y, x + w, y + h)).getchannel("A").point(lambda v: 255 if v > 100 else 0)
    bb = a.getbbox()
    return bb[3] - bb[1], bb[3], yo


def ttf_at_cap(path, cap, weight):
    lo, hi = 4, 200
    while lo < hi:
        m = (lo + hi + 1) // 2
        bb = load_ttf(path, m, weight).getbbox("Н", anchor="ls")
        if -bb[1] <= cap:
            lo = m
        else:
            hi = m - 1
    return load_ttf(path, lo, weight)


def load_ttf(path, size, weight):
    f = ImageFont.truetype(str(path), size)
    if weight is not None:
        try:
            axes = f.get_variation_axes()
        except OSError:
            return f
        vals = []
        for a in axes:
            name = a["name"].decode() if isinstance(a["name"], bytes) else a["name"]
            vals.append(weight if name.lower() in ("weight", "wght") else a["default"])
        f.set_variation_by_axes(vals)
    return f


def dxt5(img):
    """Encode an RGBA image (white glyphs, shape in alpha) as DXT5 blocks. Colour is constant white."""
    a = np.asarray(img.getchannel("A"), dtype=np.int32)
    h, w = a.shape
    blocks = a.reshape(h // 4, 4, w // 4, 4).transpose(0, 2, 1, 3).reshape(-1, 16)
    rgb = np.asarray(img.convert("RGB"), dtype=np.int32)
    lum = rgb.mean(axis=2).reshape(h // 4, 4, w // 4, 4).transpose(0, 2, 1, 3).reshape(-1, 16)
    out = bytearray()
    for blk, lb in zip(blocks, lum):
        a0, a1 = int(blk.max()), int(blk.min())
        if a0 == a1:
            idx = np.zeros(16, dtype=np.int64)
        else:
            # 8-value mode (a0 > a1): palette a0, a1, then 6 steps between
            pal = np.array([a0, a1] + [((7 - i) * a0 + i * a1) // 7 for i in range(1, 7)])
            idx = np.abs(blk[:, None] - pal[None, :]).argmin(axis=1).astype(np.int64)
        bits = 0
        for i, v in enumerate(idx):
            bits |= int(v) << (3 * i)
        out += bytes([a0, a1]) + bits.to_bytes(6, "little")
        # colour: white, or for shadow fonts a white/black ramp by luminance
        c0, c1 = 0xFFFF, 0x0000
        l0, l1 = 255, 0
        cidx = 0
        for i, v in enumerate(lb):
            t = (l0 - v) / 255
            k = 0 if t < 1 / 6 else (2 if t < 0.5 else (3 if t < 5 / 6 else 1))
            cidx |= k << (2 * i)
        out += struct.pack("<HHI", c0, c1, cidx)
    return bytes(out)


def dds_header(w, h):
    hdr = bytearray(128)
    struct.pack_into("<4sIIIIIII", hdr, 0, b"DDS ", 124, 0x081007, h, w, w * h, 0, 1)
    struct.pack_into("<IIIIIIII", hdr, 76, 32, 0x4, int.from_bytes(b"DXT5", "little"), 0, 0, 0, 0, 0)
    struct.pack_into("<I", hdr, 108, 0x1000)
    return bytes(hdr)


def build(target, ttf, out_dir, weight, scale=1.0, width=1.0):
    latin, shadow = TARGETS[target]
    game = read_font(GAME / f"{target}.font")
    fixed = read_font(FIXED / f"{target}.font")
    cap, base_in_cell, yo = latin_metrics(latin)
    cell_h = game["glyphs"][0][3]
    font = ttf_at_cap(ttf, round(cap * scale), weight)

    codepoints = sorted(cp for cp in fixed["cmap"] if cp < 0xE000)  # skip parked duplicates
    game_tex = Image.open(GAME / f"{target}.dds").convert("RGBA")
    def shape(c):
        im = Image.new("L", (cell_h * 2, cell_h * 2), 0)
        ImageDraw.Draw(im).text((cell_h // 2, cell_h), c, font=font, fill=255, anchor="ls")
        return im.tobytes()

    notdef = shape("\U0010FFFD")  # what the TTF draws for a character it lacks
    glyphs = []
    for cp in codepoints:
        ch = chr(cp)
        if shape(ch) == notdef or ch == SOFT_HYPHEN:
            # Not in the TTF (e.g. №): keep the game's own glyph so the character still renders.
            _, _, w, h, adv, xo, _, _, gx, gy = fixed["glyphs"][fixed["cmap"][cp]]
            glyphs.append(dict(cp=cp, img=game_tex.crop((gx, gy, gx + w, gy + h)), adv=adv, xo=xo, w=w))
            print(f"  {target}: U+{cp:04X} not in the TTF, kept the game's glyph")
            continue
        # Draw at 4x width, then squeeze to `width` (horizontal condensing) with good antialiasing.
        S = 4
        full_adv = font.getlength(ch)
        bb = font.getbbox(ch, anchor="ls")  # relative to the pen position on the baseline
        adv = max(1, round(full_adv * width))
        x0 = int(np.floor(min(0, bb[0]) * width)) - 1
        x1 = int(np.ceil(max(full_adv, bb[2]) * width)) + 1
        if shadow:
            x1 += 2
        w = x1 - x0
        big = Image.new("L", (w * S, cell_h), 0)
        wide = Image.new("L", (int(np.ceil(w / width)) + 4, cell_h), 0)
        ImageDraw.Draw(wide).text((-x0 / width, base_in_cell), ch, font=font, fill=255, anchor="ls")
        big = wide.resize((w * S, cell_h), Image.LANCZOS, box=(0, 0, w / width, cell_h))
        img = big.resize((w, cell_h), Image.BOX)
        if width < 1:  # squeezing thins the vertical strokes; lift the midtones back
            img = img.point(lambda v: min(255, round(255 * (v / 255) ** 0.75)))
        if shadow:
            sh = img.filter(ImageFilter.GaussianBlur(1.2)).transform(img.size, Image.AFFINE, (1, 0, -2, 0, 1, -2))
            alpha = Image.fromarray(np.maximum(np.asarray(img), (np.asarray(sh) * 0.8).astype(np.uint8)))
            rgba = Image.merge("RGBA", (img, img, img, alpha))
        else:
            rgba = Image.merge("RGBA", (Image.new("L", img.size, 255),) * 3 + (img,))
        glyphs.append(dict(cp=cp, img=rgba, adv=adv, xo=x0, w=w))

    # shelf packing, fixed cell height
    tex_w = 256 if cell_h < 40 else 512
    x = y = 0
    for g in glyphs:
        if x + g["w"] + PAD > tex_w:
            x, y = 0, y + cell_h + PAD
        g["x"], g["y"] = x, y
        x += g["w"] + PAD
    tex_h = 4
    while tex_h < y + cell_h:
        tex_h *= 2
    atlas = Image.new("RGBA", (tex_w, tex_h), (255, 255, 255, 0) if not shadow else (0, 0, 0, 0))
    for g in glyphs:
        atlas.paste(g["img"], (g["x"], g["y"]))

    # .font: same header layout as the game's file, then glyphs, charmap, (empty) kerning, name
    name = (font.getname()[0] + "\0").encode("latin-1", "replace")
    n = len(glyphs)
    p_glyph = 0xA8
    p_map = p_glyph + n * 12
    p_kern = p_map + n * 8
    p_name = p_kern
    hdr = bytearray(game["raw"][:0xA8])
    struct.pack_into("<QQQ", hdr, 0x00, n, n, p_glyph)
    struct.pack_into("<QQQ", hdr, 0x28, n, n, p_map)
    struct.pack_into("<QQQ", hdr, 0x58, 0, 0, p_kern)
    struct.pack_into("<Q", hdr, 0x88, p_name)
    struct.pack_into("<5I", hdr, 0x90, game["line_h"], tex_w, tex_h, game["base"], game["extra"])
    body = bytearray()
    for g in glyphs:
        body += struct.pack("<BBBBBbbBHH", 0, 15, g["w"], cell_h, g["adv"], g["xo"], yo, 0, g["x"], g["y"])
    for i, g in enumerate(glyphs):
        body += struct.pack("<2I", g["cp"], i)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / f"{target}.font").write_bytes(bytes(hdr) + body + name)
    (out_dir / f"{target}.texture").write_bytes(dds_header(tex_w, tex_h) + dxt5(atlas))
    print(f"{target}: {n} glyphs, size {font.size}px, atlas {tex_w}x{tex_h}")


def main():
    ttf, out = Path(sys.argv[1]), Path(sys.argv[2])
    weight = float(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3] != "-" else None
    scale = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
    width = float(sys.argv[5]) if len(sys.argv) > 5 else 1.0
    for t in TARGETS:
        build(t, ttf, out, weight, scale, width)


if __name__ == "__main__":
    main()
