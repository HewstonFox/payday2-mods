"""Draw the BLT mod list icon for No Russians: a Russian tricolour under a prohibition sign
(-> mods/NoRussians/icon.png).

usage: python -I scripts/make_no_russians_icon.py
"""
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SIZE, S = 256, 4  # draw at 4x and downsample for smooth edges
BG = (24, 28, 36)
WHITE, BLUE, RED = (255, 255, 255), (0, 57, 166), (213, 43, 30)
SIGN = (230, 30, 30)


def main():
    w = SIZE * S
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, w - 1, w - 1), radius=w // 8, fill=BG)

    r, t, o = int(w * 0.40), int(w * 0.075), int(w * 0.012)  # ring radius, ring width, dark outline
    c = w // 2

    def disc(radius):
        m = Image.new("L", (w, w), 0)
        ImageDraw.Draw(m).ellipse((c - radius, c - radius, c + radius, c + radius), fill=255)
        return m

    # Tricolour filling the inside of the sign.
    flag = Image.new("RGBA", (w, w))
    fd = ImageDraw.Draw(flag)
    top, h = c - r, 2 * r
    for i, col in enumerate((WHITE, BLUE, RED)):
        fd.rectangle((0, top + round(i * h / 3), w, top + round((i + 1) * h / 3)), fill=col)
    img.paste(flag, (0, 0), disc(r - t // 2))

    # Prohibition sign: ring plus a diagonal bar, each with a thin dark outline so the red stripe
    # doesn't merge into it.
    bar = Image.new("L", (w, w), 0)
    ImageDraw.Draw(bar).line((c - r, c - r, c + r, c + r), fill=255, width=t + 2 * o)
    img.paste(BG, (0, 0), ImageChops.multiply(bar, disc(r)))
    bar = Image.new("L", (w, w), 0)
    ImageDraw.Draw(bar).line((c - r, c - r, c + r, c + r), fill=255, width=t)
    img.paste(SIGN, (0, 0), ImageChops.multiply(bar, disc(r)))
    ring = ImageChops.subtract(disc(r + t // 2 + o), disc(r - t // 2 - o))
    img.paste(BG, (0, 0), ring)
    ring = ImageChops.subtract(disc(r + t // 2), disc(r - t // 2))
    img.paste(SIGN, (0, 0), ring)

    img = img.resize((SIZE, SIZE), Image.LANCZOS)
    out = ROOT.parent.parent / "mods" / "NoRussians" / "icon.png"
    img.save(out)
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
