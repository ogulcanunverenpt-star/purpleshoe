"""Tile PNG captures into one sheet: python tools/contact_sheet.py OUT COLS W img1 img2 ..."""
import sys
from PIL import Image, ImageDraw
out, cols, w = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
paths = sys.argv[4:]
ims = [Image.open(p).convert("RGB") for p in paths]
h = int(w * ims[0].height / ims[0].width)
rows = (len(ims) + cols - 1) // cols
sheet = Image.new("RGB", (cols * w, rows * h), (0, 0, 0))
for i, (p, im) in enumerate(zip(paths, ims)):
    t = im.resize((w, h), Image.LANCZOS)
    d = ImageDraw.Draw(t)
    d.text((6, 4), p.split("/")[-1].replace("st_", "").replace(".png", ""), fill=(255, 255, 0))
    sheet.paste(t, ((i % cols) * w, (i // cols) * h))
sheet.save(out)
