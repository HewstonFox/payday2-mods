"""Draw Chat Tweaks' 128x128 BLT mod icon (mods/ChatTweaks/icon.png): a chat bubble with text and a caret.

usage: python -I make_chat_tweaks_icon.py
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
S = 512  # draw at 4x, downscale for smooth edges

BG = (22, 27, 36, 255)
BUBBLE = (0, 91, 187, 255)  # blue
CARET = (255, 213, 0, 255)  # yellow
TEXT = (255, 255, 255, 255)


def main():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, S - 1, S - 1), radius=96, fill=BG)

    # speech bubble with a tail at the bottom left
    d.rounded_rectangle((56, 84, 456, 360), radius=64, fill=BUBBLE)
    d.polygon([(120, 340), (110, 448), (220, 352)], fill=BUBBLE)

    font = ImageFont.truetype(str(ROOT / "fonts" / "JetBrainsMono[wght].ttf"), 170)
    try:
        font.set_variation_by_axes([800])
    except Exception:  # noqa: BLE001 - default weight is fine
        pass
    d.text((112, 222), "Aa", font=font, fill=TEXT, anchor="lm")
    left, _, right, _ = d.textbbox((112, 222), "Aa", font=font, anchor="lm")
    d.rounded_rectangle((right + 22, 138, right + 46, 306), radius=8, fill=CARET)

    out = ROOT.parent.parent / "mods" / "ChatTweaks" / "icon.png"
    img.resize((128, 128), Image.LANCZOS).save(out)
    print("wrote", out)


if __name__ == "__main__":
    main()
