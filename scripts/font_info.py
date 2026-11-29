"""Inspect Diesel (PAYDAY 2) .font files: typeface name, glyph count, and which codepoints exist.

Layout (64-bit, little endian), as observed:
  0x00 glyph count, 0x08 capacity, 0x10 ptr  -> glyphs, 12 bytes each
  0x28 charmap count, 0x30 capacity, 0x38 ptr -> (u32 codepoint, u32 glyph index)
  0x58 kerning count, 0x60 capacity, 0x68 ptr -> (u32 a, u32 b, i32 amount)
  0x88 ptr -> NUL-terminated face name
  0x90 u32 line height, u32 ?, u32 texture width, u32 texture height

usage: python -I font_info.py <fonts dir> [font names...]
"""
import struct
import sys
from pathlib import Path

UKR = {0x0404: "Є", 0x0406: "І", 0x0407: "Ї", 0x0490: "Ґ",
       0x0454: "є", 0x0456: "і", 0x0457: "ї", 0x0491: "ґ", 0x02BC: "ʼ"}


def parse(path: Path):
    b = path.read_bytes()
    q = lambda off: struct.unpack_from("<Q", b, off)[0]
    n_glyph, p_glyph = q(0x00), q(0x10)
    n_map, p_map = q(0x28), q(0x38)
    p_name = q(0x88)
    name = b[p_name:b.index(b"\0", p_name)].decode("latin-1")
    line_h, _, tex_w, tex_h = struct.unpack_from("<4I", b, 0x90)
    cmap = dict(struct.unpack_from("<2I", b, p_map + i * 8) for i in range(n_map))
    return dict(name=name, glyphs=n_glyph, line_h=line_h, tex=(tex_w, tex_h), cmap=cmap)


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    d =Path(sys.argv[1])
    names = sys.argv[2:] or sorted(p.stem for p in d.glob("*.font"))
    for n in names:
        try:
            f = parse(d / f"{n}.font")
        except Exception as e:  # noqa: BLE001 - report and continue with the next font
            print(f"{n}: parse error {e}")
            continue
        cps = f["cmap"].keys()
        cyr = sum(1 for c in cps if 0x0400 <= c <= 0x04FF)
        ukr = "".join(ch for cp, ch in UKR.items() if cp in cps)
        print(f"{n:32} face={f['name']!r:22} glyphs={f['glyphs']:5} cyr={cyr:3} ukr={ukr or '-'} "
              f"ï={'y' if 0xEF in cps else 'n'} tex={f['tex']}")


if __name__ == "__main__":
    main()
