#!/usr/bin/env python3
"""Draws AuctionArmory's textures into Textures/ as TGA files.

The look: a dark plate with a fine gold edge, gold-rimmed buttons. Nine-slice textures are
64x64 with the corner sizes Widgets.lua expects (plate 12, button 8, field 6, tick 4).
Everything is drawn at 4x and scaled down, for smooth edges.

Run from the addon folder:  python3 tools/make-textures.py
"""
import os
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Textures")
SS = 4  # supersampling


def rgba(hex_, a=255):
    hex_ = hex_.lstrip("#")
    return (int(hex_[0:2], 16), int(hex_[2:4], 16), int(hex_[4:6], 16), a)


def save(img, name):
    img = img.resize((img.width // SS, img.height // SS), Image.LANCZOS)
    path = os.path.join(OUT, name + ".tga")
    img.save(path, rle=False)
    print("wrote", os.path.relpath(path))


def vgradient(size, top, bottom):
    w, h = size
    img = Image.new("RGBA", size)
    px = img.load()
    for y in range(h):
        t = y / max(1, h - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(4))
        for x in range(w):
            px[x, y] = c
    return img


def framed(fill_top, fill_bottom, rim, inner=None, outer=(0, 0, 0, 200), radius=3, rim_width=1, size=64):
    """A rounded box: outer dark line, gold rim, optional inner line, gradient fill."""
    S = size * SS
    r = radius * SS
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], r, fill=255)
    base = Image.new("RGBA", (S, S), outer)
    img.paste(base, (0, 0), mask)
    # The rim.
    o = 1 * SS
    m2 = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m2).rounded_rectangle([o, o, S - 1 - o, S - 1 - o], max(0, r - o), fill=255)
    img.paste(Image.new("RGBA", (S, S), rim), (0, 0), m2)
    # The fill.
    o2 = o + rim_width * SS
    m3 = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m3).rounded_rectangle([o2, o2, S - 1 - o2, S - 1 - o2], max(0, r - o2), fill=255)
    img.paste(vgradient((S, S), fill_top, fill_bottom), (0, 0), m3)
    if inner:
        d = ImageDraw.Draw(img)
        d.rounded_rectangle([o2, o2, S - 1 - o2, S - 1 - o2], max(0, r - o2), outline=inner, width=SS)
    return img


def plate():
    img = framed(rgba("1a1712", 242), rgba("0e0c0a", 242), rgba("b8913f"), inner=rgba("2e271b", 255), radius=4)
    save(img, "Plate")


def inset():
    save(framed(rgba("0b0a08", 215), rgba("0f0d0a", 215), rgba("4e3f20"), radius=2), "Inset")


def buttons():
    save(framed(rgba("2c2419"), rgba("15110c"), rgba("c9a24a"), inner=rgba("3c3222"), radius=3), "Button")
    save(framed(rgba("3d3222"), rgba("211a12"), rgba("ecc66c"), inner=rgba("54452c"), radius=3), "ButtonHover")
    save(framed(rgba("120f0a"), rgba("221c13"), rgba("a8873c"), inner=rgba("2a2318"), radius=3), "ButtonDown")


def field():
    save(framed(rgba("080706", 235), rgba("0d0b09", 235), rgba("6b5629"), radius=2), "Field")


def tick():
    save(framed(rgba("0a0908", 240), rgba("100e0b", 240), rgba("c9a24a"), radius=2), "Tick")
    S = 32 * SS
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    gold = rgba("f0cd72")
    w = int(3.2 * SS)
    d.line([(7 * SS, 17 * SS), (13 * SS, 23 * SS), (25 * SS, 9 * SS)], fill=gold, width=w, joint="curve")
    save(img, "TickMark")


def bar():
    S = (64 * SS, 16 * SS)
    img = Image.new("RGBA", S)
    px = img.load()
    a, b = rgba("8a6620"), rgba("f0cd72")
    for x in range(S[0]):
        t = x / (S[0] - 1)
        for y in range(S[1]):
            shade = 1.0 - 0.35 * abs((y / (S[1] - 1)) - 0.35)
            px[x, y] = tuple(int((a[i] + (b[i] - a[i]) * t) * shade) for i in range(3)) + (255,)
    save(img, "Bar")


def thumb():
    S = (16 * SS, 64 * SS)
    img = Image.new("RGBA", S, (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([2 * SS, 1 * SS, 14 * SS, 63 * SS], 5 * SS, fill=rgba("8e7136"), outline=rgba("e6c068"), width=SS)
    save(img, "Thumb")


def highlight():
    S = (64 * SS, 16 * SS)
    img = Image.new("RGBA", S)
    px = img.load()
    for x in range(S[0]):
        t = x / (S[0] - 1)
        edge = min(t, 1 - t) * 2  # 0 at the ends, 1 in the middle
        alpha = int(70 * min(1.0, edge * 3))
        for y in range(S[1]):
            px[x, y] = (230, 190, 100, alpha)
    save(img, "RowHighlight")


def chevron():
    S = 32 * SS
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.line([(8 * SS, 12 * SS), (16 * SS, 21 * SS), (24 * SS, 12 * SS)], fill=rgba("e6c068"), width=int(3 * SS), joint="curve")
    save(img, "Chevron")


def icon():
    S = 64 * SS
    img = framed(rgba("2c2419"), rgba("0e0c0a"), rgba("c9a24a"), inner=rgba("3c3222"), radius=8)
    d = ImageDraw.Draw(img)
    gold = rgba("f0cd72")
    # A shield with an upward arrow: armory and upgrade.
    d.polygon([(32 * SS, 10 * SS), (50 * SS, 17 * SS), (47 * SS, 38 * SS), (32 * SS, 54 * SS),
               (17 * SS, 38 * SS), (14 * SS, 17 * SS)], outline=gold, width=3 * SS)
    d.polygon([(32 * SS, 18 * SS), (42 * SS, 30 * SS), (36 * SS, 30 * SS), (36 * SS, 44 * SS),
               (28 * SS, 44 * SS), (28 * SS, 30 * SS), (22 * SS, 30 * SS)], fill=gold)
    save(img, "Icon")


def main():
    os.makedirs(OUT, exist_ok=True)
    plate()
    inset()
    buttons()
    field()
    tick()
    bar()
    thumb()
    highlight()
    chevron()
    icon()


if __name__ == "__main__":
    main()
