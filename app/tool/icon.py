"""Draws the app icon for every platform: python tool/icon.py (needs Pillow and numpy)."""
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

APP = Path(__file__).resolve().parent.parent
N = 2048


def vertical(top, bottom, size=N):
    t = np.linspace(0, 1, size)[:, None, None]
    row = np.array(top) * (1 - t) + np.array(bottom) * t
    return Image.fromarray(np.broadcast_to(row, (size, size, 3)).astype('uint8')).convert('RGBA')


def disc(scale):
    """The spun-metal disc with its four arrow wedges and the live lamp, on nothing."""
    out = Image.new('RGBA', (N, N))
    c, r = N / 2, N * scale / 2
    ring = lambda radius: [c - radius, c - radius, c + radius, c + radius]
    shade = Image.new('RGBA', (N, N))
    ImageDraw.Draw(shade).ellipse([c - r, c - r + r * .05, c + r, c + r + r * .05], fill=(40, 52, 60, 120))
    out.alpha_composite(shade.filter(ImageFilter.GaussianBlur(r * .04)))
    y, x = np.mgrid[0:N, 0:N] - c
    turn = np.arctan2(y, x)
    light = 206 + 34 * np.cos(2 * turn - .9) + 12 * np.cos(4 * turn + .6)
    metal = np.clip(np.stack([light - 5, light, light + 5], -1), 0, 255).astype('uint8')
    mask = Image.new('L', (N, N))
    ImageDraw.Draw(mask).ellipse(ring(r), fill=255)
    out.paste(Image.fromarray(metal).convert('RGBA'), (0, 0), mask)
    d = ImageDraw.Draw(out)
    d.ellipse(ring(r), outline=(110, 126, 137, 255), width=int(r * .025))
    for side in range(4):
        a = side * 90
        wedge = Image.new('L', (N, N))
        w = ImageDraw.Draw(wedge)
        w.pieslice(ring(r * .88), a - 27, a + 27, fill=255)
        w.ellipse(ring(r * .52), fill=0)
        out.paste((15, 19, 23, 255), (0, 0), wedge)
        angle, tip = math.radians(a), r * .115
        px, py = c + math.cos(angle) * r * .71, c + math.sin(angle) * r * .71
        d.polygon([(px + math.cos(angle + k) * tip, py + math.sin(angle + k) * tip)
                   for k in (0, 2 * math.pi / 3, -2 * math.pi / 3)], fill=(244, 247, 249, 255))
    hub = Image.new('L', (N, N))
    ImageDraw.Draw(hub).ellipse(ring(r * .40), fill=255)
    out.paste(vertical((250, 252, 253), (205, 214, 221)), (0, 0), hub)
    d.ellipse(ring(r * .40), outline=(110, 126, 137, 255), width=int(r * .025))
    glow = Image.new('RGBA', (N, N))
    ImageDraw.Draw(glow).ellipse(ring(r * .19), fill=(224, 53, 43, 120))
    out.alpha_composite(glow.filter(ImageFilter.GaussianBlur(r * .05)))
    ImageDraw.Draw(out).ellipse(ring(r * .14), fill=(224, 53, 43, 255))
    return out


def save(image, path, size, opaque=False):
    image = image.resize((size, size), Image.LANCZOS)
    path.parent.mkdir(parents=True, exist_ok=True)
    (image.convert('RGB') if opaque else image).save(path, optimize=True)


def main():
    face = vertical((236, 241, 245), (196, 207, 215))
    full = face.copy()
    full.alpha_composite(disc(.80))

    # Rounded tile with a margin, as macOS and Windows show it.
    tile, box, mask = Image.new('RGBA', (N, N)), N * .098, Image.new('L', (N, N))
    ImageDraw.Draw(mask).rounded_rectangle([box, box, N - box, N - box], N * .18, fill=255)
    tile.paste(face, (0, 0), mask)
    tile.alpha_composite(disc(.63))

    ios = APP / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for entry in json.loads((ios / 'Contents.json').read_text())['images']:
        side = float(entry['size'].split('x')[0]) * int(entry['scale'][0])
        save(full, ios / entry['filename'], round(side), opaque=True)
    mac = APP / 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
    for side in (16, 32, 64, 128, 256, 512, 1024):
        save(tile, mac / f'app_icon_{side}.png', side)
    tile.resize((256, 256), Image.LANCZOS).save(
        APP / 'windows/runner/resources/app_icon.ico', sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])

    res = APP / 'android/app/src/main/res'
    round_mask = Image.new('L', (N, N))
    ImageDraw.Draw(round_mask).rounded_rectangle([0, 0, N, N], N * .22, fill=255)
    legacy = Image.new('RGBA', (N, N))
    legacy.paste(full, (0, 0), round_mask)
    front = disc(.58)  # inside the 66/108 circle every launcher keeps
    for name, times in {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}.items():
        save(legacy, res / f'mipmap-{name}/ic_launcher.png', round(48 * times))
        save(front, res / f'mipmap-{name}/ic_launcher_front.png', round(108 * times))


main()
