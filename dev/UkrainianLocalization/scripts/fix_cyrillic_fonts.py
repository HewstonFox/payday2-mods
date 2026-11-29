"""Fix the character map of PAYDAY 2's Cyrillic fonts so Ukrainian letters render.

Root cause: the fonts_*_cyrillic files (face DINCondensedC) already contain drawn glyphs for
Є І Ї Ґ є і ї ґ, but their charmap was built as "Windows-1251 byte + 0x350". That happens to be
right for А..я (0xC0..0xFF -> U+0410..U+044F) and wrong for the 0xA1..0xBF block, which holds the
Ukrainian/Belarusian/Serbian letters and some symbols. E.g. "і" (cp1251 0xB3) sits at U+0403 instead
of U+0456, so U+0456 is missing and the game draws "_".

This script rewrites those 31 charmap entries to their real Unicode codepoints, keeps entries that
are already correct (Ё U+0401, ё U+0451, № U+2116), and re-sorts the map. Glyphs, texture,
kerning and file layout are untouched, so the file size stays the same.

usage: python -I fix_cyrillic_fonts.py <extracted fonts dir> <output fonts dir>
"""
import struct
import sys
from pathlib import Path

FONTS = ["font_small_cyrillic", "font_medium_cyrillic", "font_large_cyrillic", "font_large_cyrillic_shadow"]
OFFSET = 0x350
BROKEN = range(0xA1 + OFFSET, 0xBF + OFFSET + 1)  # U+03F1..U+040F
KEEP = {0x0401}  # this slot already holds a real Ё glyph at the correct codepoint


def fix(src: Path, dst: Path) -> list[str]:
    b = bytearray(src.read_bytes())
    n_map, p_map = struct.unpack_from("<Q", b, 0x28)[0], struct.unpack_from("<Q", b, 0x38)[0]
    entries = [struct.unpack_from("<2I", b, p_map + i * 8) for i in range(n_map)]

    correct = {cp: gi for cp, gi in entries if cp not in BROKEN or cp in KEEP}
    changes = []
    for cp, gi in entries:
        if cp not in BROKEN or cp in KEEP:
            continue
        real = ord(bytes([cp - OFFSET]).decode("cp1251"))
        if real in correct:
            # Duplicate glyph (e.g. a second ё). Park it in the Private Use Area so the entry count,
            # and therefore the file layout, stays the same without shadowing a real letter.
            park = 0xE000 + (cp - OFFSET)
            changes.append(f"U+{cp:04X} -> {chr(real)} duplicate, parked at U+{park:04X}")
            correct[park] = gi
        else:
            correct[real] = gi
            changes.append(f"U+{cp:04X} -> {chr(real)} U+{real:04X}")

    assert len(correct) == n_map, (len(correct), n_map)
    for i, (cp, gi) in enumerate(sorted(correct.items())):
        struct.pack_into("<2I", b, p_map + i * 8, cp, gi)
    dst.write_bytes(bytes(b))
    return changes


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    src_dir, out_dir = Path(sys.argv[1]), Path(sys.argv[2])
    out_dir.mkdir(parents=True, exist_ok=True)
    for name in FONTS:
        changes = fix(src_dir / f"{name}.font", out_dir / f"{name}.font")
        print(f"{name}: {len(changes)} entries remapped")
        for c in changes:
            print("   ", c)


if __name__ == "__main__":
    main()
