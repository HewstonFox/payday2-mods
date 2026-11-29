"""Draw the BLT mod list icon for Ukrainian Localization (art/icon.png -> mods/UkrainianLocalization/icon.png).

usage: python -I make_icon.py
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SIZE, S = 256, 4  # draw at 4x and downsample for smooth edges
BLUE, YELLOW = (0, 87, 183), (255, 215, 0)


def main():
    w = SIZE * S
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    mask = Image.new("L", (w, w), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, w - 1), radius=w // 8, fill=255)
    flag = Image.new("RGBA", (w, w), BLUE)
    ImageDraw.Draw(flag).rectangle((0, w // 2, w, w), fill=YELLOW)
    img.paste(flag, (0, 0), mask)

    font = ImageFont.truetype(str(ROOT / "fonts" / "JetBrainsMono-Variable.ttf"), int(w * 0.78))
    font.set_variation_by_axes([800])
    text = Image.new("L", (w, w), 0)
    ImageDraw.Draw(text).text((w // 2, int(w * 0.53)), "Ї", font=font, fill=255, anchor="mm")
    shadow = text.filter(ImageFilter.GaussianBlur(w // 60))
    img.paste((10, 20, 40, 150), (w // 80, w // 50), shadow)
    img.paste((255, 255, 255, 255), (0, 0), text)

    img = img.resize((SIZE, SIZE), Image.LANCZOS)
    for out in (ROOT / "art" / "icon.png", ROOT.parent.parent / "mods" / "UkrainianLocalization" / "icon.png"):
        img.save(out)
        print(f"wrote {out}")


if __name__ == "__main__":
    main()
