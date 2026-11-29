#!/usr/bin/env python3
"""Draws the Holdline app icon: a blue triangle standing firm against a red octagon.

Usage: python3 scripts/make_app_icon.py [out.png]
Writes a 1024×1024 opaque PNG (App Store icons must not have transparency).
"""
import math
import sys

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
SS = 3  # supersampling for smooth edges
S = SIZE * SS


def polygon(cx, cy, r, sides, rotation):
    return [
        (cx + r * math.cos(rotation + i * 2 * math.pi / sides), cy + r * math.sin(rotation + i * 2 * math.pi / sides))
        for i in range(sides)
    ]


def main(out):
    img = Image.new("RGB", (S, S), (10, 15, 28))
    px = img.load()
    # Vertical gradient: deep violet at the top (enemy side) to navy at the bottom.
    top, bottom = (40, 16, 48), (8, 14, 30)
    for y in range(S):
        t = y / (S - 1)
        color = tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3))
        for x in range(0, S):
            px[x, y] = color

    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    g = ImageDraw.Draw(glow)
    # Red glow behind the octagon, blue glow behind the triangle.
    g.ellipse([S * 0.36, S * 0.02, S * 1.06, S * 0.72], fill=(220, 38, 38, 110))
    g.ellipse([S * 0.0, S * 0.36, S * 0.72, S * 1.06], fill=(63, 167, 255, 120))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.08))
    img.paste(glow, (0, 0), glow)

    d = ImageDraw.Draw(img, "RGBA")

    # The enemy: a red octagon, upper right.
    oct_pts = polygon(S * 0.66, S * 0.36, S * 0.25, 8, math.pi / 8)
    d.polygon(oct_pts, fill=(127, 29, 29, 255))
    inner = polygon(S * 0.66, S * 0.36, S * 0.205, 8, math.pi / 8)
    d.polygon(inner, fill=(153, 27, 27, 255))
    d.polygon(oct_pts, outline=(248, 113, 113, 255), width=int(S * 0.022))

    # The hold line: a teal bar the triangle stands on.
    line_y = S * 0.79
    d.rounded_rectangle([S * 0.12, line_y, S * 0.88, line_y + S * 0.035], radius=S * 0.018, fill=(45, 212, 191, 255))

    # The player: a blue triangle standing firm, lower left.
    tri = [(S * 0.36, S * 0.33), (S * 0.62, line_y - S * 0.01), (S * 0.10, line_y - S * 0.01)]
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).polygon([(x + S * 0.015, y + S * 0.02) for x, y in tri], fill=(0, 0, 0, 140))
    shadow = shadow.filter(ImageFilter.GaussianBlur(S * 0.02))
    img.paste(shadow, (0, 0), shadow)
    d = ImageDraw.Draw(img, "RGBA")
    d.polygon(tri, fill=(63, 167, 255, 255))
    # Lighter left face for depth.
    d.polygon([tri[0], (S * 0.33, line_y - S * 0.01), tri[2]], fill=(125, 211, 252, 255))
    d.polygon(tri, outline=(224, 242, 254, 255), width=int(S * 0.012))

    img = img.resize((SIZE, SIZE), Image.LANCZOS)
    img.save(out, "PNG", optimize=True)
    print(out)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "AppIcon.png")
