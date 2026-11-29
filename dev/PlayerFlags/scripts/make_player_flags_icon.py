"""Draw the BLT mod list icon for Player Flags: a name plate with a small flag before it
(-> mods/PlayerFlags/icon.png).

usage: python -I PlayerFlags/scripts/make_player_flags_icon.py
"""
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SIZE, S = 256, 4  # draw at 4x and downsample for smooth edges
BG = (24, 28, 36)
PLATE = (52, 60, 74)
TEXT = (200, 210, 225)
BLUE, YELLOW = (0, 91, 187), (255, 213, 0)


def main():
    w = SIZE * S
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, w - 1, w - 1), radius=w // 8, fill=BG)

    # Three player rows: flag + name bar, the top one large.
    rows = [(0.20, 0.30, 1.0), (0.56, 0.17, 0.7), (0.78, 0.17, 0.55)]
    for top, height, length in rows:
        y0, y1 = int(w * top), int(w * (top + height))
        fh = y1 - y0
        fw = int(fh * 1.5)
        x0 = int(w * 0.10)
        d.rectangle((x0 - S * 3, y0 - S * 3, x0 + fw + S * 3, y1 + S * 3), fill=(10, 10, 10))
        d.rectangle((x0, y0, x0 + fw, y0 + fh // 2), fill=BLUE)
        d.rectangle((x0, y0 + fh // 2, x0 + fw, y1), fill=YELLOW)
        nx0 = x0 + fw + int(w * 0.06)
        nx1 = nx0 + int((w * 0.84 - nx0) * length)
        bar = int(fh * 0.55)
        by0 = y0 + (fh - bar) // 2
        d.rounded_rectangle((nx0, by0, nx1, by0 + bar), radius=bar // 2, fill=TEXT if top < 0.5 else PLATE)

    img.resize((SIZE, SIZE), Image.LANCZOS).save(ROOT.parent.parent / "mods" / "PlayerFlags" / "icon.png")
    print("wrote", ROOT.parent.parent / "mods" / "PlayerFlags" / "icon.png")


if __name__ == "__main__":
    main()
