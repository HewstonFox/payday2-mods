"""Render every glyph of a Diesel .font + .dds pair into a labelled contact sheet PNG.

Glyph record (12 bytes), as observed: u8 page, u8 ?, u8 w, u8 h, u8 advance, i8 xoff, i8 yoff, u8 pad, u16 x, u16 y.

usage: python -I glyph_sheet.py <fonts dir> <font name> <out.png> [scale]
"""
import struct
import sys
from pathlib import Path

from PIL import Image, ImageDraw


def load(d: Path, name: str):
    b = (d / f"{name}.font").read_bytes()
    q = lambda o: struct.unpack_from("<Q", b, o)[0]
    ng, pg, nm, pm = q(0), q(0x10), q(0x28), q(0x38)
    glyphs = []
    for i in range(ng):
        page, _, w, h, adv, xo, yo, _, x, y = struct.unpack_from("<BBBBBbbBHH", b, pg + i * 12)
        glyphs.append(dict(w=w, h=h, adv=adv, xo=xo, yo=yo, x=x, y=y))
    cmap = dict(struct.unpack_from("<2I", b, pm + i * 8) for i in range(nm))
    tex = Image.open(d / f"{name}.dds").convert("RGBA")
    return glyphs, cmap, tex


def main():
    d, name, out = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
    scale = int(sys.argv[4]) if len(sys.argv) > 4 else 3
    glyphs, cmap, tex = load(d, name)
    cell_w, cell_h, cols = 70, 80, 12
    items = sorted(cmap.items())
    rows = (len(items) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell_w, rows * cell_h), "white")
    draw = ImageDraw.Draw(sheet)
    for n, (cp, gi) in enumerate(items):
        g = glyphs[gi]
        cx, cy = (n % cols) * cell_w, (n // cols) * cell_h
        draw.text((cx + 2, cy + 2), f"{cp:04X}", fill="red")
        if g["w"] and g["h"]:
            crop = tex.crop((g["x"], g["y"], g["x"] + g["w"], g["y"] + g["h"]))
            # Glyph shape lives in alpha; draw black on white.
            a = crop.getchannel("A").resize((g["w"] * scale, g["h"] * scale), Image.NEAREST)
            sheet.paste(Image.new("RGB", a.size, "black"), (cx + 4, cy + 16), a)
    sheet.save(out)
    print(f"wrote {out} ({len(items)} glyphs, texture {tex.size})")


if __name__ == "__main__":
    main()
