"""Generates the built-in looks as 17x17x17 .cube LUTs in assets/luts/.

Run from the project root:  python tool/generate_luts.py

Each look is a pure function of an sRGB colour (0..1 per channel), so the
files are reproducible and every engine (Android, desktop, web) reads the same
standard format users can also import.
"""

import math
import os

SIZE = 17
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'luts')


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def luma(c):
    r, g, b = c
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def saturate(c, s):
    y = luma(c)
    return tuple(y + (v - y) * s for v in c)


def contrast(c, k, pivot=0.5):
    return tuple((v - pivot) * k + pivot for v in c)


def s_curve(v, amount):
    # Smooth S around 0.5; amount 0 = identity.
    s = v * v * (3 - 2 * v)
    return v + (s - v) * amount


def lift(c, black):
    return tuple(black + v * (1 - black) for v in c)


def tint(c, shadows, highlights):
    y = luma(c)
    ws = (1 - y) ** 2
    wh = y ** 2
    return tuple(v + s * ws + h * wh for v, s, h in zip(c, shadows, highlights))


def balance(c, r, g, b):
    return (c[0] * r, c[1] * g, c[2] * b)


def teal_orange(c):
    c = contrast(c, 1.08)
    c = tint(c, (-0.06, 0.03, 0.08), (0.08, 0.02, -0.07))
    return saturate(c, 1.12)


def film(c):
    c = tuple(s_curve(v, 0.35) for v in c)
    c = lift(c, 0.04)
    c = tint(c, (0.0, 0.01, 0.03), (0.04, 0.02, -0.03))
    return saturate(c, 0.9)


def noir(c):
    y = 0.5 * c[0] + 0.4 * c[1] + 0.1 * c[2]
    y = s_curve(clamp(y), 0.8)
    y = clamp((y - 0.03) / 0.95)
    return (y, y, y)


def vintage(c):
    c = saturate(c, 0.72)
    c = lift(c, 0.08)
    c = tint(c, (0.03, 0.02, 0.06), (0.06, 0.05, -0.04))
    return tuple(v * 0.97 for v in c)


def cool(c):
    c = balance(c, 0.93, 0.99, 1.08)
    return contrast(c, 1.04)


def warm(c):
    c = balance(c, 1.07, 1.01, 0.9)
    return saturate(c, 1.05)


def bleach(c):
    y = luma(c)
    c = saturate(c, 0.45)
    c = contrast(c, 1.22)
    return tuple(v * 0.85 + y * 0.15 for v in c)


def cyberpunk(c):
    c = contrast(c, 1.1)
    c = tint(c, (0.08, -0.02, 0.12), (-0.04, 0.06, 0.08))
    return saturate(c, 1.3)


def pastel(c):
    c = contrast(c, 0.82)
    c = lift(c, 0.1)
    c = saturate(c, 0.78)
    return tint(c, (0.03, 0.0, 0.03), (0.02, 0.0, 0.01))


def golden(c):
    y = luma(c)
    c = tuple(v + d * y for v, d in zip(c, (0.1, 0.06, -0.05)))
    return saturate(c, 1.08)


def moody(c):
    c = tuple(v * 0.92 for v in c)
    c = tuple(s_curve(v, 0.3) for v in c)
    # Pull greens toward teal and desaturate them.
    r, g, b = c
    g2 = g * 0.95 + b * 0.05
    c = (r, g2, b * 1.02)
    return saturate(c, 0.8)


def vivid(c):
    c = contrast(c, 1.07)
    return saturate(c, 1.35)


LOOKS = {
    'teal_orange': teal_orange,
    'film': film,
    'noir': noir,
    'vintage': vintage,
    'cool': cool,
    'warm': warm,
    'bleach': bleach,
    'cyberpunk': cyberpunk,
    'pastel': pastel,
    'golden': golden,
    'moody': moody,
    'vivid': vivid,
}


def write(name, fn):
    lines = [f'TITLE "{name}"', f'LUT_3D_SIZE {SIZE}', 'DOMAIN_MIN 0 0 0', 'DOMAIN_MAX 1 1 1']
    n = SIZE - 1
    for b in range(SIZE):
        for g in range(SIZE):
            for r in range(SIZE):
                out = fn((r / n, g / n, b / n))
                lines.append(' '.join(f'{clamp(v):.4f}'.rstrip('0').rstrip('.') or '0' for v in out))
    with open(os.path.join(OUT, f'{name}.cube'), 'w', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    for name, fn in LOOKS.items():
        write(name, fn)
    print(f'wrote {len(LOOKS)} LUTs to {os.path.normpath(OUT)}')
