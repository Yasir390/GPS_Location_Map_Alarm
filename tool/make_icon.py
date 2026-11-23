"""Generates the Pouchai launcher icon assets into assets/icon/.

Run from the project root:  python tool/make_icon.py
Then:                       dart run flutter_launcher_icons
"""
import math

from PIL import Image, ImageDraw, ImageFilter

S = 2048  # supersampled, downscaled to 1024 for smooth edges
VIOLET = (108, 77, 255)



def pin_layer(size, scale, mono=False, shadow=True):
    """Map pin with a sleeping crescent moon, centred on a transparent square."""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    H = size * scale
    R = H / 2.75
    cx = size / 2
    top = (size - H) / 2
    cy = top + R
    tip = (cx, top + H)
    a = math.acos(R / (tip[1] - cy))
    tp1 = (cx + R * math.sin(a), cy + R * math.cos(a))
    tp2 = (cx - R * math.sin(a), cy + R * math.cos(a))

    def draw_pin(img, col, dy=0):
        dr = ImageDraw.Draw(img)
        dr.ellipse([cx - R, cy - R + dy, cx + R, cy + R + dy], fill=col)
        dr.polygon([(tip[0], tip[1] + dy), (tp1[0], tp1[1] + dy), (tp2[0], tp2[1] + dy)], fill=col)

    if shadow:
        sh = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        draw_pin(sh, (20, 0, 60, 90), size * 0.02)
        layer = Image.alpha_composite(layer, sh.filter(ImageFilter.GaussianBlur(size * 0.025)))
    draw_pin(layer, (0, 0, 0, 255) if mono else (255, 255, 255, 255))

    # crescent moon + two stars inside the pin head
    m = Image.new("L", (size, size), 0)
    md = ImageDraw.Draw(m)
    r = R * 0.52
    md.ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)
    o = r * 0.62
    md.ellipse([cx - r + o, cy - r - o * 0.55, cx + r + o, cy + r - o * 0.55], fill=0)
    for sx, sy, sr in [(cx + R * 0.42, cy - R * 0.30, R * 0.085), (cx + R * 0.22, cy + R * 0.12, R * 0.055)]:
        md.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=255)
    if mono:  # punch the moon out so the system tint shows it
        layer.putalpha(Image.composite(Image.new("L", (size, size), 0), layer.split()[3], m))
    else:
        layer.paste(Image.new("RGBA", (size, size), VIOLET + (255,)), (0, 0), m)
    return layer


def main(preview=None):
    bg = Image.new("RGBA", (S, S), VIOLET + (255,))  # flat brand purple

    def save(img, name, rgb=False):
        img = img.resize((1024, 1024), Image.LANCZOS)
        (img.convert("RGB") if rgb else img).save(f"assets/icon/{name}")
        return img

    full = save(Image.alpha_composite(bg, pin_layer(S, 0.62, shadow=False)), "icon.png", rgb=True)
    save(bg, "icon_bg.png", rgb=True)
    save(pin_layer(S, 0.48, shadow=False), "icon_fg.png")
    save(pin_layer(S, 0.48, mono=True, shadow=False), "icon_mono.png")

    if preview:
        prev = Image.new("RGB", (1100, 560), (240, 238, 250))
        mask = Image.new("L", (480, 480), 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, 479, 479], radius=110, fill=255)
        prev.paste(full.resize((480, 480), Image.LANCZOS), (40, 40), mask)
        circ = Image.new("L", (480, 480), 0)
        ImageDraw.Draw(circ).ellipse([0, 0, 479, 479], fill=255)
        ad = Image.alpha_composite(bg, pin_layer(S, 0.48, shadow=False)).resize((480, 480), Image.LANCZOS)
        prev.paste(ad, (580, 40), circ)
        prev.save(preview)


if __name__ == "__main__":
    import sys

    main(sys.argv[1] if len(sys.argv) > 1 else None)
