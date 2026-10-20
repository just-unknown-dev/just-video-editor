"""Generates every platform's app icon from assets/branding/logo.png.

Run from the repository root:  python tool/generate_icons.py
Needs Pillow. Writes Android mipmaps (legacy, adaptive and monochrome),
web icons and favicon, the Windows .ico, the macOS icon set and the icon the
Linux runner loads.
"""

import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CORAL = (245, 116, 111)
BACKGROUND = (255, 255, 255, 255)


def path(*parts):
    return os.path.join(ROOT, *parts)


def logo():
    """The tiles, cropped to their bounds."""
    im = Image.open(path('assets', 'branding', 'logo.png')).convert('RGBA')
    return im.crop(im.getbbox())


def placed(size, fraction, background=None, mark=None):
    """[mark] (the logo) scaled to [fraction] of a [size] square, centred."""
    mark = mark or logo()
    canvas = Image.new('RGBA', (size, size), background or (0, 0, 0, 0))
    side = round(size * fraction)
    scaled = mark.resize((side, side), Image.LANCZOS)
    offset = (size - side) // 2
    canvas.alpha_composite(scaled, (offset, offset))
    return canvas


def monochrome():
    """The coral parts only, as white on transparent (Android themed icons)."""
    src = logo()
    out = Image.new('RGBA', src.size, (0, 0, 0, 0))
    px, opx = src.load(), out.load()
    for y in range(src.height):
        for x in range(src.width):
            r, g, b, a = px[x, y]
            distance = abs(r - CORAL[0]) + abs(g - CORAL[1]) + abs(b - CORAL[2])
            if a > 0 and distance < 90:
                opx[x, y] = (255, 255, 255, a)
    return out


def rounded(size, radius_fraction, fill):
    im = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(im).rounded_rectangle(
        (0, 0, size - 1, size - 1), radius=round(size * radius_fraction), fill=fill
    )
    return im


def save(im, *parts):
    target = path(*parts)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    im.save(target)


def android():
    res = ('android', 'app', 'src', 'main', 'res')
    densities = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    mono = monochrome()
    for name, k in densities.items():
        # Legacy launchers: the tiles on a white rounded square.
        legacy = rounded(round(48 * k), 0.22, BACKGROUND)
        legacy.alpha_composite(placed(legacy.width, 0.74))
        save(legacy, *res, f'mipmap-{name}', 'ic_launcher.png')
        # Adaptive layers are 108 dp; the safe zone is the middle 66 dp.
        side = round(108 * k)
        save(placed(side, 0.46), *res, f'mipmap-{name}', 'ic_launcher_foreground.png')
        save(placed(side, 0.46, mark=mono), *res, f'mipmap-{name}', 'ic_launcher_monochrome.png')
    adaptive = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
"""
    os.makedirs(path(*res, 'mipmap-anydpi-v26'), exist_ok=True)
    with open(path(*res, 'mipmap-anydpi-v26', 'ic_launcher.xml'), 'w', newline='\n') as f:
        f.write(adaptive)


def web():
    save(placed(32, 0.9), 'web', 'favicon.png')
    for size in (192, 512):
        save(placed(size, 0.88), 'web', 'icons', f'Icon-{size}.png')
        # Maskable: the whole square is shown, cropped to the platform's shape;
        # the safe zone is the central 80 % circle.
        save(placed(size, 0.5, background=BACKGROUND), 'web', 'icons', f'Icon-maskable-{size}.png')


def windows():
    big = rounded(256, 0.18, BACKGROUND)
    big.alpha_composite(placed(256, 0.78))
    target = path('windows', 'runner', 'resources', 'app_icon.ico')
    big.save(target, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


def macos():
    # Big Sur style: an 824 px rounded square inside the 1024 px canvas.
    master = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
    card = rounded(824, 0.225, BACKGROUND)
    card.alpha_composite(placed(824, 0.7))
    master.alpha_composite(card, (100, 100))
    for size in (16, 32, 64, 128, 256, 512, 1024):
        save(master.resize((size, size), Image.LANCZOS),
             'macos', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset', f'app_icon_{size}.png')


def linux_and_app():
    icon = rounded(256, 0.2, BACKGROUND)
    icon.alpha_composite(placed(256, 0.76))
    save(icon, 'assets', 'branding', 'app_icon.png')


if __name__ == '__main__':
    android()
    web()
    windows()
    macos()
    linux_and_app()
    print('Icons written.')
