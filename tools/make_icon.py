from PIL import Image, ImageFilter
import sys
src = Image.open(r"C:\Users\Tabalvgaaa\Desktop\Wieszak\assets\wieszak.png").convert("RGBA")
w, h = src.size
px = src.load()
# glyph mask: dark, opaque pixels
mask = Image.new("L", (w, h), 0)
mp = mask.load()
minx, miny, maxx, maxy = w, h, 0, 0
for y in range(h):
    for x in range(w):
        r, g, b, a = px[x, y]
        lum = 0.299*r + 0.587*g + 0.114*b
        if a > 200 and lum < 110:
            mp[x, y] = 255
            minx, miny = min(minx, x), min(miny, y)
            maxx, maxy = max(maxx, x), max(maxy, y)
print("bbox", minx, miny, maxx, maxy, "src", w, h)
pad = 6
crop = mask.crop((max(0, minx-pad), max(0, miny-pad), min(w, maxx+pad+1), min(h, maxy+pad+1)))
target_w = 600
scale = target_w / crop.width
target_h = round(crop.height * scale)
# upscale with smooth resampling then crisp up threshold
big = crop.resize((target_w, target_h), Image.LANCZOS)
big = big.point(lambda v: 255 if v > 127 else 0)
big = big.filter(ImageFilter.GaussianBlur(3.2)).point(lambda v: 255 if v > 127 else 0)
S = 1024
icon = Image.new("RGBA", (S, S), (245, 245, 242, 255))
# subtle vertical gradient background
bg = Image.new("RGBA", (S, S))
bp = bg.load()
for y in range(S):
    t = y / (S - 1)
    v = int(round(248 - 8 * t))
    for x in range(S):
        bp[x, y] = (v, v, max(0, v - 2), 255)
icon = bg
ink = Image.new("RGBA", (target_w, target_h), (29, 29, 31, 255))
ox = (S - target_w) // 2
oy = (S - target_h) // 2 - 8
icon.paste(ink, (ox, oy), big)
out = r"C:\Users\Tabalvgaaa\Documents\Default Project\wieszak-ios\Wieszak\Resources\Assets.xcassets\AppIcon.appiconset\AppIcon.png"
icon.convert("RGB").save(out, "PNG")
print("saved", out, icon.size)

