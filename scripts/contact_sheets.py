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
# iPhone: every screen, light over dark, plus the largest text size.
sheet([[f"iphone-{s}-{a}" for s in screens] for a in ("light", "dark")], 900, "iphone-screens.png")
sheet([[f"iphone-{s}-largetext" for s in screens]], 900, "iphone-largetext.png")
sheet([["iphone-dragdemo-light", "iphone-dragdemo-dark"]], 1100, "iphone-dragdemo.png")
# iPad (landscape): one sheet per screen pair, light left and dark right.
for pair in (["today", "search"], ["word", "saved"], ["review"]):
    sheet([[f"ipad-{s}-light", f"ipad-{s}-dark"] for s in pair], 560, f"ipad-{'-'.join(pair)}.png")
sheet([["ipad-today-largetext", "ipad-search-largetext", "ipad-word-largetext"],
       ["ipad-saved-largetext", "ipad-review-largetext"]], 560, "ipad-largetext.png")
sheet([["ipad-word-portrait-light", "ipad-word-portrait-dark"]], 900, "ipad-word-portrait.png")
sheet([["ipad-dragdemo-light", "ipad-dragdemo-dark"], ["ipad-draglive-light"]], 560, "ipad-dragdemo.png")
# Idioms (data-v2): word page over phrase search, one column each.
idioms = ["kick-the-bucket", "spill-the-beans", "when-pigs-fly", "turn-a-blind-eye", "at-the-end-of-the-day"]
sheet([[f"iphone-idiom-{i}-word" for i in idioms], [f"iphone-idiom-{i}-search" for i in idioms]], 900,
      "iphone-idioms.png")
# Phrase meanings: the card (mocked model), "In a sentence", the fallback line
# and the dictionary card ("break the ice"); light then dark.
for prefix, height in (("iphone", 1100), ("ipad", 560)):
    for a in ("light", "dark"):
        sheet([[f"{prefix}-phrase-ai-{a}", f"{prefix}-context-{a}"],
               [f"{prefix}-phrase-off-{a}", f"{prefix}-phrase-dict-{a}"]] if prefix == "ipad" else
              [[f"{prefix}-phrase-ai-{a}", f"{prefix}-context-{a}", f"{prefix}-phrase-off-{a}",
                f"{prefix}-phrase-dict-{a}"]], height, f"{prefix}-phrase-{a}.png")
