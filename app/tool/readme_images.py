"""Puts the app's own screens into device frames for the README (needs Pillow).

First:  flutter test tool/readme_test.dart --dart-define=OUT=build/readme --dart-define=FONTS=<fonts>
Then:   python tool/readme_images.py build/readme <fonts>
where <fonts> is <flutter>/bin/cache/artifacts/material_fonts.
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

SHOTS, FONTS = Path(sys.argv[1]), Path(sys.argv[2])
APP = Path(__file__).resolve().parent.parent
OUT = APP.parent / 'docs/images'
INK, GLASS, WHITE, SOFT, LINE, RED = '#1B2024', '#0F1317', '#FFFFFF', '#AEB9C1', '#3A4146', '#E0352B'
CLEAR = (0, 0, 0, 0)


def font(size, weight='medium'):
    return ImageFont.truetype(str(FONTS / f'roboto-{weight}.ttf'), size)


def rounded(image, radius):
    mask = Image.new('L', image.size)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, image.width - 1, image.height - 1], radius, fill=255)
    out = Image.new('RGBA', image.size, CLEAR)
    out.paste(image, (0, 0), mask)
    return out


def shadowed(image, radius, spread=26):
    pad = spread * 2
    out = Image.new('RGBA', (image.width + pad * 2, image.height + pad * 2), CLEAR)
    ImageDraw.Draw(out).rounded_rectangle(
        [pad, pad + spread // 2, pad + image.width, pad + image.height + spread // 2], radius, fill=(20, 28, 34, 95))
    out = out.filter(ImageFilter.GaussianBlur(spread * .7))
    out.alpha_composite(image, (pad, pad))
    return out


def status(draw, width, y, color, size, side):
    draw.text((side, y), '9:41', font=font(size, 'bold'), fill=color, anchor='lm')
    x, h = width - side, size * .42
    draw.rounded_rectangle([x - size * 1.0, y - h, x - 4, y + h], size * .2, outline=color, width=2)
    draw.rounded_rectangle([x - size * .88, y - h + 5, x - 16, y + h - 5], 3, fill=color)
    draw.rectangle([x - 2, y - h * .4, x, y + h * .4], fill=color)
    for i in range(4):  # signal bars
        left = x - size * 2.1 + i * size * .22
        draw.rectangle([left, y + h - (i + 1) * size * .2, left + size * .13, y + h], fill=color)


def slab(screen, bezel, radius, extra=None):
    """A screen behind black glass in a metal edge."""
    screen = screen.copy()
    if extra:
        extra(ImageDraw.Draw(screen))
    edge = 7
    size = (screen.width + (bezel + edge) * 2, screen.height + (bezel + edge) * 2)
    body = Image.new('RGBA', size, CLEAR)
    draw = ImageDraw.Draw(body)
    draw.rounded_rectangle([0, 0, size[0] - 1, size[1] - 1], radius + bezel + edge, fill='#9AA7B0')
    draw.rounded_rectangle([edge, edge, size[0] - 1 - edge, size[1] - 1 - edge], radius + bezel, fill='#0A0D10')
    body.alpha_composite(rounded(screen, radius), (bezel + edge, bezel + edge))
    return shadowed(body, radius + bezel + edge)


def shot(name):
    return Image.open(SHOTS / f'{name}.png').convert('RGBA')


def phone(name):
    screen, dark = shot(name), '-dark-' in name
    color, w, h = (WHITE if dark else INK), screen.width, screen.height
    apple = name.startswith('iphone')

    def extra(draw):
        if apple:
            draw.rounded_rectangle([w / 2 - 122, 22, w / 2 + 122, 92], 35, fill='#000000')
            status(draw, w, 57, color, 32, 72)
        else:
            draw.ellipse([w / 2 - 18, 20, w / 2 + 18, 56], fill='#000000')
            status(draw, w, 38, color, 27, 48)
        draw.rounded_rectangle([w / 2 - (135 if apple else 110), h - 22, w / 2 + (135 if apple else 110), h - 13], 5,
                               fill=color)
    return slab(screen, 20, 100 if apple else 66, extra)


def tablet(name):
    screen = shot(name)
    color = WHITE if '-dark-' in name else INK
    return slab(screen, 40, 34, lambda draw: status(draw, screen.width, 26, color, 25, 44))


def window(name, mac):
    screen, dark = shot(name), '-dark-' in name
    bar = 60 if mac else 66
    face, text, line = ('#2B3034', WHITE, '#111417') if dark else ('#EEF2F5', INK, '#B4C0C8')
    body = Image.new('RGBA', (screen.width, screen.height + bar), face)
    body.paste(screen, (0, bar))
    draw = ImageDraw.Draw(body)
    middle = bar // 2
    if mac:
        for i, color in enumerate(('#FF5F57', '#FEBC2E', '#28C840')):
            draw.ellipse([28 + i * 42, middle - 13, 54 + i * 42, middle + 13], fill=color)
        draw.text((body.width / 2, middle), 'Quản lý TV', font=font(27, 'bold'), fill=text, anchor='mm')
    else:
        icon = Image.open(APP / 'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png').convert('RGBA')
        body.alpha_composite(icon.resize((44, 44), Image.LANCZOS), (18, middle - 22))
        draw.text((72, middle), 'Quản lý TV', font=font(25, 'regular'), fill=text, anchor='lm')
        for i in range(3):
            x = body.width - 46 - (2 - i) * 92
            if i == 0:
                draw.line([x - 10, middle, x + 10, middle], fill=text, width=2)
            elif i == 1:
                draw.rectangle([x - 10, middle - 10, x + 10, middle + 10], outline=text, width=2)
            else:
                draw.line([x - 10, middle - 10, x + 10, middle + 10], fill=text, width=2)
                draw.line([x - 10, middle + 10, x + 10, middle - 10], fill=text, width=2)
    radius = 24 if mac else 16
    draw.rounded_rectangle([0, 0, body.width - 1, body.height - 1], radius, outline=line, width=3)
    return shadowed(rounded(body, radius), radius, 34)


def scale(image, height):
    return image.resize((round(image.width * height / image.height), height), Image.LANCZOS)


def chip(text, size=34, number=None):
    """A label that can be read on GitHub's light and dark pages."""
    face = font(size, 'bold')
    wide = int(face.getlength(text)) + size * 2
    lead = int(size * 1.5) if number else 0
    out = Image.new('RGBA', (wide + lead, int(size * 2)), CLEAR)
    draw = ImageDraw.Draw(out)
    draw.rounded_rectangle([0, 0, out.width - 1, out.height - 1], size * .4, fill=GLASS, outline=LINE, width=2)
    if number:
        draw.ellipse([size * .5, size * .4, size * 1.7, size * 1.6], fill=WHITE)
        draw.text((size * 1.1, size), str(number), font=font(int(size * .85), 'bold'), fill=GLASS, anchor='mm')
    draw.text((lead + (out.width - lead) / 2, size), text, font=face, fill=WHITE, anchor='mm')
    return out


def row(items, labels=None, gap=0, numbers=False):
    top = 92 if labels else 0
    out = Image.new('RGBA', (sum(i.width for i in items) + gap * (len(items) - 1), max(i.height for i in items) + top),
                    CLEAR)
    x = 0
    for n, item in enumerate(items):
        out.alpha_composite(item, (x, top + (out.height - top - item.height) // 2))
        if labels:
            label = chip(labels[n], number=n + 1 if numbers else None)
            out.alpha_composite(label, (x + (item.width - label.width) // 2, 8))
        x += item.width + gap
    return out


def save(image, name, width=1600):
    image = image.crop(image.getbbox())
    if image.width > width:
        image = image.resize((width, round(image.height * width / image.width)), Image.LANCZOS)
    OUT.mkdir(parents=True, exist_ok=True)
    image.save(OUT / f'{name}.webp', quality=88, method=6)
    print(name, image.size, (OUT / f'{name}.webp').stat().st_size // 1024, 'KB')


def hero():
    back = scale(tablet('ipad-light-remote'), 1240)
    left, right = scale(phone('iphone-light-remote'), 1130), scale(phone('android-dark-remote'), 1130)
    out = Image.new('RGBA', (back.width + 420, 1420), CLEAR)
    out.alpha_composite(back, (210, 0))
    out.alpha_composite(left, (0, 280))
    out.alpha_composite(right, (out.width - right.width, 280))
    return out


def television(draw_screen):
    """A plain set, drawn by hand: menus differ from TV to TV."""
    w, h = 960, 540
    screen = Image.new('RGBA', (w, h), '#171C21')
    draw_screen(ImageDraw.Draw(screen), w, h)
    out = Image.new('RGBA', (w + 40, h + 110), CLEAR)
    draw = ImageDraw.Draw(out)
    draw.polygon([(w * .30, h + 104), (w * .36, h + 30), (w * .68, h + 30), (w * .74, h + 104)], fill='#8E9BA5')
    draw.rounded_rectangle([0, 0, w + 39, h + 39], 22, fill='#0A0D10', outline='#8E9BA5', width=4)
    out.alpha_composite(rounded(screen, 8), (20, 20))
    return out


def menu(title, rows, chosen, note=None):
    def paint(draw, w, h):
        draw.text((48, 62), title, font=font(42, 'bold'), fill=WHITE, anchor='lm')
        for i, (name, detail) in enumerate(rows):
            y = 116 + i * 104
            if i == chosen:
                draw.rounded_rectangle([32, y, w - 32, y + 92], 12, fill='#E9EEF2')
            draw.text((60, y + 46), name, font=font(36, 'bold' if i == chosen else 'regular'),
                      fill=INK if i == chosen else SOFT, anchor='lm')
            if detail == 'on':
                draw.rounded_rectangle([w - 156, y + 24, w - 72, y + 68], 22, fill='#2E7D4F')
                draw.ellipse([w - 112, y + 28, w - 76, y + 64], fill=WHITE)
            elif detail:
                draw.text((w - 64, y + 46), detail, font=font(32, 'bold'), fill=INK if i == chosen else SOFT,
                          anchor='rm')
        if note:
            wide = font(30).getlength(note) + 64
            draw.rounded_rectangle([(w - wide) / 2, h - 82, (w + wide) / 2, h - 22], 30, fill='#3A4146')
            draw.text((w / 2, h - 52), note, font=font(30), fill=WHITE, anchor='mm')
    return paint


def allow(draw, w, h):
    draw.rounded_rectangle([110, 56, w - 110, h - 56], 20, fill='#2A3137')
    draw.text((160, 122), 'Cho phép gỡ lỗi?', font=font(44, 'bold'), fill=WHITE, anchor='lm')
    draw.text((160, 192), 'Khóa của thiết bị vừa kết nối', font=font(32, 'regular'), fill=SOFT, anchor='lm')
    draw.rounded_rectangle([160, 246, 204, 290], 8, fill='#2E7D4F')
    draw.line([170, 268, 180, 279, 195, 257], fill=WHITE, width=6, joint='curve')
    draw.text((226, 268), 'Luôn cho phép từ thiết bị này', font=font(34), fill=WHITE, anchor='lm')
    draw.text((w - 410, h - 124), 'Hủy', font=font(36), fill=SOFT, anchor='mm')
    draw.rounded_rectangle([w - 340, h - 166, w - 150, h - 82], 12, fill='#E9EEF2')
    draw.text((w - 245, h - 124), 'Cho phép', font=font(36, 'bold'), fill=INK, anchor='mm')


def main():
    save(hero(), 'gioi-thieu')
    sets = [
        television(menu('Giới thiệu', [('Tên thiết bị', 'TV phòng khách'), ('Trạng thái', ''), ('Bản dựng', 'OK × 7')], 2,
                        'Bạn đã là nhà phát triển!')),
        television(menu('Tùy chọn cho nhà phát triển', [('Không khóa màn hình', ''), ('Gỡ lỗi qua mạng', 'on'),
                                                        ('Gỡ lỗi qua USB', '')], 1)),
        television(allow),
    ]
    save(row(sets, ['Bấm Bản dựng 7 lần', 'Bật Gỡ lỗi qua mạng', 'Chọn Cho phép'], 50, True), 'chuan-bi-tv')
    save(row([phone(f'iphone-{n}') for n in ('start', 'found', 'allow')],
             ['Bấm Tìm TV', 'Chọn TV của bạn', 'Cho phép trên TV'], numbers=True), 'ket-noi', 1500)
    save(row([phone('iphone-light-remote'), phone('iphone-light-screen'), phone('iphone-light-apps'),
              phone('iphone-light-themes')], ['Điều khiển', 'Màn hình', 'Ứng dụng', 'Tùy biến']), 'chuc-nang')
    save(row([phone('android-light-remote'), phone('android-light-install'), phone('android-dark-files')],
             ['Điều khiển', 'Cài APK lên TV', 'Tệp trên TV']), 'android', 1300)
    save(row([phone('iphone-light-remote'), phone('iphone-light-screen'), phone('iphone-dark-themes')],
             ['Điều khiển', 'Chụp và quay', 'Đổi giao diện TV']), 'iphone', 1300)
    save(row([scale(tablet('ipad-light-remote'), 1300), scale(tablet('ipad-up-dark-themes'), 1500)]), 'ipad')
    save(window('window-light-remote', True), 'macos', 1300)
    save(window('window-dark-apps', False), 'windows', 1300)


main()
