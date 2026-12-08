# -*- coding: utf-8 -*-
"""生成 AnnaShelf 的 1024 图标与 Assets.xcassets 骨架。"""
import json, os
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(__file__), "..", "Support", "Assets.xcassets")
S = 1024


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def make_icon():
    img = Image.new("RGB", (S, S), (11, 12, 14))
    px = img.load()
    # 背景：斜向渐变 + 右上暖光
    c1, c2 = (18, 19, 23), (8, 9, 11)
    for y in range(S):
        for x in range(0, S, 4):
            t = (x / S * 0.55 + y / S * 0.45)
            col = lerp(c1, c2, t)
            for dx in range(4):
                if x + dx < S:
                    px[x + dx, y] = col

    glow = Image.new("L", (S, S), 0)
    gd = ImageDraw.Draw(glow)
    gd.ellipse([S * 0.45, -S * 0.35, S * 1.35, S * 0.65], fill=90)
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.16))
    warm = Image.new("RGB", (S, S), (228, 164, 75))
    img = Image.composite(warm, img, glow.point(lambda v: int(v * 0.22)))

    d = ImageDraw.Draw(img, "RGBA")

    # 书架基线
    d.rounded_rectangle([S * 0.16, S * 0.775, S * 0.84, S * 0.792], radius=9, fill=(242, 241, 237, 40))

    # 三本书脊
    books = [
        (0.200, 0.310, 0.505, (228, 164, 75, 255)),
        (0.330, 0.445, 0.415, (242, 241, 237, 236)),
        (0.465, 0.575, 0.560, (150, 122, 86, 255)),
    ]
    for x0, x1, top, col in books:
        d.rounded_rectangle([S * x0, S * top, S * x1, S * 0.775], radius=int(S * 0.018), fill=col)
        # 书脊上的细线
        for k in range(3):
            yy = S * (top + 0.045 + k * 0.030)
            if yy < S * 0.755:
                d.rounded_rectangle([S * (x0 + 0.022), yy, S * (x1 - 0.022), yy + 6],
                                    radius=3, fill=(0, 0, 0, 46))

    # 放大镜（检索）
    cx, cy, r = S * 0.700, S * 0.300, S * 0.138
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(242, 241, 237, 245), width=int(S * 0.030))
    d.ellipse([cx - r * 0.72, cy - r * 0.72, cx + r * 0.72, cy + r * 0.72],
              fill=(11, 12, 14, 170))
    d.line([cx + r * 0.72, cy + r * 0.72, cx + r * 1.42, cy + r * 1.42],
           fill=(242, 241, 237, 245), width=int(S * 0.034))

    # 外描边，避免纯黑边贴边
    d.rounded_rectangle([1, 1, S - 2, S - 2], radius=int(S * 0.22),
                        outline=(255, 255, 255, 22), width=3)
    return img


def main():
    icon = make_icon()
    os.makedirs(os.path.join(OUT, "AppIcon.appiconset"), exist_ok=True)

    with open(os.path.join(OUT, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)

    p = os.path.join(OUT, "AppIcon.appiconset", "icon-1024.png")
    icon.save(p, "PNG")

    manifest = {
        "images": [{"filename": "icon-1024.png", "idiom": "universal",
                    "platform": "ios", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1},
    }
    with open(os.path.join(OUT, "AppIcon.appiconset", "Contents.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)

    preview = os.path.join(os.path.dirname(__file__), "..", "_icon_preview.png")
    icon.resize((320, 320), Image.LANCZOS).save(preview)
    print("ok", p, os.path.getsize(p))


if __name__ == "__main__":
    main()
