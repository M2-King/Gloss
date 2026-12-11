"""Contact sheets from a CI screenshot folder: one per device, light row over dark row."""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageStat

src = Path(sys.argv[1])
out = Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)

for f in sorted(src.glob("*.png")):
    stat = ImageStat.Stat(Image.open(f).convert("L"))
    if stat.stddev[0] < 6:
        print("BLANK?", f.name, round(stat.stddev[0], 1))


def load(name: str, height: int) -> Image.Image:
    f = src / f"{name}.png"
    if not f.exists():
        im = Image.new("RGB", (int(height * 0.46), height), (200, 60, 60))
        ImageDraw.Draw(im).text((10, 10), "missing\n" + name, fill=(255, 255, 255))
        return im
    im = Image.open(f).convert("RGB")
    w = int(im.width * height / im.height)
    return im.resize((w, height), Image.LANCZOS)


def sheet(rows: list[list[str]], height: int, name: str) -> None:
    gap = 16
    imgs = [[load(n, height) for n in row] for row in rows]
    width = max(sum(i.width for i in r) + gap * (len(r) - 1) for r in imgs)
    canvas = Image.new("RGB", (width, height * len(imgs) + gap * (len(imgs) - 1)), (150, 150, 150))
    for y, r in enumerate(imgs):
        x = 0
        for im in r:
            canvas.paste(im, (x, y * (height + gap)))
            x += im.width + gap
    canvas.save(out / name)
    print("wrote", name, canvas.size)


screens = ["today", "search", "word", "saved", "review"]
for device, h in (("iphone", 900), ("ipad", 620)):
    sheet([[f"{device}-{s}-{a}" for s in screens] for a in ("light", "dark")], h, f"{device}-screens.png")
    sheet([[f"{device}-{s}-largetext" for s in screens]], h, f"{device}-largetext.png")
sheet([["iphone-dragdemo-light", "iphone-dragdemo-dark"]], 1100, "iphone-dragdemo.png")
sheet([["ipad-dragdemo-light", "ipad-dragdemo-dark"], ["ipad-draglive-light", "ipad-draglive-dark"]], 700, "ipad-dragdemo.png")
