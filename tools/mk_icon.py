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

    # 三本书：顶角圆、左侧高光、两道压印线；第三本略斜，靠在小腿上
    books = [
        (0.200, 0.312, 0.505, (228, 164, 75), 0),
        (0.332, 0.448, 0.412, (242, 241, 237), 0),
        (0.468, 0.578, 0.562, (150, 122, 86), -7),
    ]

    # 落地阴影：书组下面一团柔光，取代生硬的书架线
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse([S * 0.17, S * 0.735, S * 0.60, S * 0.800], fill=(0, 0, 0, 190))
    sh = sh.filter(ImageFilter.GaussianBlur(S * 0.022))
    img = Image.alpha_composite(img.convert("RGBA"), sh).convert("RGB")
    d = ImageDraw.Draw(img, "RGBA")

    for x0, x1, top, rgb, tilt in books:
        bw, bh = int(S * (x1 - x0)), int(S * (0.772 - top))
        layer = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
        ld = ImageDraw.Draw(layer, "RGBA")
        ld.rounded_rectangle([0, 0, bw - 1, bh - 1], radius=int(S * 0.024), fill=rgb + (255,))
        ld.rounded_rectangle([int(S * 0.006), int(S * 0.014), int(S * 0.020), bh - int(S * 0.012)],
                             radius=int(S * 0.005), fill=(255, 255, 255, 46))
        for k in range(2):
            yy = int(S * (0.052 + k * 0.036))
            ld.rounded_rectangle([int(S * 0.026), yy, bw - int(S * 0.026), yy + 5],
                                 radius=2, fill=(0, 0, 0, 40))
        if tilt:
            layer = layer.rotate(tilt, resample=Image.BICUBIC, expand=True)
        pos = (int(S * x0) - (layer.width - bw) // 2, int(S * 0.772) - layer.height)
        img.paste(layer, pos, layer)

    d = ImageDraw.Draw(img, "RGBA")

    # 放大镜（检索）
    cx, cy, r = S * 0.700, S * 0.296, S * 0.140
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(242, 241, 237, 240), width=int(S * 0.026))
    d.ellipse([cx - r * 0.74, cy - r * 0.74, cx + r * 0.74, cy + r * 0.74],
              fill=(9, 10, 12, 190))
    d.line([cx + r * 0.70, cy + r * 0.70, cx + r * 1.44, cy + r * 1.44],
           fill=(242, 241, 237, 240), width=int(S * 0.032))
    # 镜片里的一点暖光，呼应界面
    d.ellipse([cx - r * 0.42, cy - r * 0.46, cx - r * 0.02, cy - r * 0.06],
              fill=(228, 164, 75, 40))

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
