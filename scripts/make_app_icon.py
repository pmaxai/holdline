#!/usr/bin/env python3
"""Draws the Holdline app icon: a crystal citadel holding a glowing ward line
against a void rift.

Usage: python3 scripts/make_app_icon.py [out.png]
Writes a 1024×1024 opaque PNG (App Store icons must not have transparency).
"""
import math
import random
import sys

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
SS = 3  # supersampling for smooth edges
S = SIZE * SS

CYAN = (94, 234, 212)
ICE = (165, 243, 252)
WHITE = (240, 253, 255)
MAGENTA = (232, 121, 249)
VIOLET = (168, 85, 247)


def lerp(a, b, t):
    return tuple(int(a[i] * (1 - t) + b[i] * t) for i in range(3))


def blurred(layer, radius):
    return layer.filter(ImageFilter.GaussianBlur(radius))


def paste(img, layer):
    img.paste(layer, (0, 0), layer)


def background():
    img = Image.new("RGB", (S, S))
    px = img.load()
    top, mid, bottom = (36, 14, 64), (18, 10, 44), (6, 6, 22)
    for y in range(S):
        t = y / (S - 1)
        color = lerp(top, mid, t / 0.5) if t < 0.5 else lerp(mid, bottom, (t - 0.5) / 0.5)
        for x in range(S):
            px[x, y] = color
    # Faint stars.
    rng = random.Random(7)
    stars = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(stars)
    for _ in range(140):
        x, y = rng.uniform(0, S), rng.uniform(0, S * 0.75)
        r = rng.uniform(1.5, 4.5) * SS
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, rng.randint(40, 140)))
    paste(img, stars)
    return img


def rift(img):
    """A jagged tear in the sky, dark inside with a magenta rim."""
    cx, cy, rx, ry = S * 0.5, S * 0.19, S * 0.4, S * 0.085
    rng = random.Random(11)
    top, bottom = [], []
    steps = 14
    for i in range(steps + 1):
        t = i / steps
        x = cx - rx + 2 * rx * t
        bulge = math.sin(math.pi * t) ** 0.8
        jag = rng.uniform(0.55, 1.0) if 0 < i < steps else 0
        top.append((x, cy - ry * bulge * jag))
        bottom.append((x, cy + ry * bulge * rng.uniform(0.6, 1.0) if 0 < i < steps else cy))
    tear = top + bottom[::-1]
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(glow).polygon([(x, cy + (y - cy) * 2.4) for x, y in tear], fill=VIOLET + (170,))
    paste(img, blurred(glow, S * 0.045))
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.polygon(tear, fill=(8, 0, 14, 255))
    d.line(tear + [tear[0]], fill=MAGENTA + (255,), width=int(S * 0.01), joint="curve")
    inner = [(cx + (x - cx) * 0.62, cy + (y - cy) * 0.45) for x, y in tear]
    d.line(inner + [inner[0]], fill=(192, 38, 211, 170), width=int(S * 0.005), joint="curve")
    paste(img, layer)


def ward(img, y):
    left, right = S * 0.08, S * 0.92
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(glow).rounded_rectangle([left, y - S * 0.03, right, y + S * 0.03], radius=S * 0.03, fill=CYAN + (170,))
    paste(img, blurred(glow, S * 0.025))
    d = ImageDraw.Draw(img, "RGBA")
    d.rounded_rectangle([left, y - S * 0.008, right, y + S * 0.008], radius=S * 0.008, fill=WHITE + (255,))
    # Rune ticks along the ward.
    for i in range(9):
        x = left + (right - left) * (i + 0.5) / 9
        h = S * (0.03 if i % 2 == 0 else 0.018)
        d.line([(x, y - h), (x, y + h)], fill=ICE + (230,), width=int(S * 0.006))


def crystal(d, cx, base, width, height, body, edge):
    """A hexagonal crystal standing on `base`, tip at the top."""
    w = width / 2
    shoulder = base - height * 0.78
    tip = base - height
    outline = [(cx - w, base), (cx - w, shoulder), (cx, tip), (cx + w, shoulder), (cx + w, base)]
    d.polygon(outline, fill=body)
    # Lit left face and darker right face.
    d.polygon([(cx - w, base), (cx - w, shoulder), (cx, tip), (cx - w * 0.15, shoulder), (cx - w * 0.15, base)], fill=edge[:3] + (90,))
    d.line([(cx - w * 0.15, base), (cx - w * 0.15, shoulder), (cx, tip)], fill=WHITE + (200,), width=int(S * 0.005))
    d.polygon(outline, outline=edge, width=int(S * 0.008))


def citadel(img, ground):
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([S * 0.16, ground - S * 0.46, S * 0.84, ground + S * 0.08], fill=CYAN + (125,))
    paste(img, blurred(glow, S * 0.07))
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    # Stone dais.
    d.ellipse([S * 0.14, ground - S * 0.035, S * 0.86, ground + S * 0.075], fill=(16, 30, 52, 255), outline=CYAN + (200,), width=int(S * 0.005))
    body = (20, 78, 96, 255)
    crystal(d, S * 0.29, ground + S * 0.015, S * 0.12, S * 0.22, body, CYAN + (255,))
    crystal(d, S * 0.71, ground + S * 0.015, S * 0.12, S * 0.22, body, CYAN + (255,))
    crystal(d, S * 0.5, ground + S * 0.02, S * 0.2, S * 0.38, (24, 96, 118, 255), ICE + (255,))
    paste(img, layer)
    # A star of light at the top of the main crystal.
    tip = (S * 0.5, ground + S * 0.02 - S * 0.38)
    flare = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    f = ImageDraw.Draw(flare)
    r = S * 0.05
    f.polygon([(tip[0], tip[1] - r), (tip[0] + r * 0.18, tip[1]), (tip[0], tip[1] + r), (tip[0] - r * 0.18, tip[1])], fill=WHITE + (255,))
    f.polygon([(tip[0] - r, tip[1]), (tip[0], tip[1] - r * 0.18), (tip[0] + r, tip[1]), (tip[0], tip[1] + r * 0.18)], fill=WHITE + (255,))
    paste(img, blurred(flare, S * 0.004))


def sparks(img):
    rng = random.Random(3)
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _ in range(14):
        x = rng.uniform(S * 0.15, S * 0.85)
        y = rng.uniform(S * 0.27, S * 0.36)
        r = rng.uniform(4, 9) * SS
        d.ellipse([x - r, y - r, x + r, y + r], fill=MAGENTA + (220,))
    paste(img, blurred(layer, S * 0.004))


def main(out):
    img = background()
    rift(img)
    sparks(img)
    ward(img, S * 0.4)
    citadel(img, S * 0.84)
    img = img.resize((SIZE, SIZE), Image.LANCZOS)
    img.save(out, "PNG", optimize=True)
    print(out)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "AppIcon.png")
