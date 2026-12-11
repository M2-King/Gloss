#!/usr/bin/env python3
"""Draw the 1024 x 1024 app icon: the stress-dots motif on black.

Three dots under three (invisible) syllables: small grey, big white, small grey,
with a faint violet glow behind the big one. iOS applies the rounded mask.

Usage: python tools/make_icon.py Gloss/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
"""

import sys

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
SCALE = 4  # draw big, then downsample for smooth edges


def main(out: str) -> None:
    s = SIZE * SCALE
    img = Image.new("RGB", (s, s), (0, 0, 0))

    glow = Image.new("RGB", (s, s), (0, 0, 0))
    gd = ImageDraw.Draw(glow)
    r = int(0.20 * s)
    cx, cy = s // 2, int(0.56 * s)
    gd.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(139, 124, 255))
    glow = glow.filter(ImageFilter.GaussianBlur(int(0.09 * s)))
    img = Image.blend(img, glow, 0.35)

    d = ImageDraw.Draw(img)
    # Three short syllable bars above the dots, very faint.
    bar_y = int(0.36 * s)
    bar_h = int(0.045 * s)
    for x0, x1, colour in ((0.20, 0.34, (90, 90, 96)), (0.40, 0.60, (255, 255, 255)), (0.66, 0.80, (90, 90, 96))):
        d.rounded_rectangle((int(x0 * s), bar_y, int(x1 * s), bar_y + bar_h), radius=bar_h // 2, fill=colour)
    # The dots.
    big = int(0.085 * s)
    small = int(0.042 * s)
    for x, rad, colour in ((0.27, small, (142, 142, 147)), (0.50, big, (255, 255, 255)), (0.73, small, (142, 142, 147))):
        px = int(x * s)
        d.ellipse((px - rad, cy - rad, px + rad, cy + rad), fill=colour)

    img = img.resize((SIZE, SIZE), Image.LANCZOS)
    img.save(out, "PNG")
    print(f"wrote {out}")


if __name__ == "__main__":
    main(sys.argv[1])
