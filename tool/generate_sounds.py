"""Synthesizes the built-in sound effects and music loops into assets/.

Everything is generated from code, so the library carries no third-party
licensing. Run from the project root:  python tool/generate_sounds.py
"""
import math
import os
import random
import struct
import wave

RATE = 44100
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets')


def write(path, samples, rate=RATE):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = 0.89 / peak if peak > 0.89 else 1.0
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(b''.join(struct.pack('<h', int(max(-1, min(1, s * scale)) * 32767)) for s in samples))


def env(t, attack, decay):
    return min(1.0, t / attack) * math.exp(-max(0.0, t - attack) / decay) if attack > 0 else math.exp(-t / decay)


def noise_lowpass(n, cutoff_fn, seed=1):
    rnd = random.Random(seed)
    out, y = [], 0.0
    for i in range(n):
        a = min(1.0, 2 * math.pi * cutoff_fn(i / RATE) / RATE)
        y += a * (rnd.uniform(-1, 1) - y)
        out.append(y)
    return out


def sfx():
    d = os.path.join(OUT, 'sfx')
    n = int(RATE * 0.9)
    write(os.path.join(d, 'whoosh.wav'), [s * math.sin(math.pi * i / n) * 2.5 for i, s in
                                          enumerate(noise_lowpass(n, lambda t: 300 + 4000 * math.sin(math.pi * t / 0.9)))])
    n = int(RATE * 0.25)
    write(os.path.join(d, 'pop.wav'), [math.sin(2 * math.pi * (600 - 1800 * i / n) * i / RATE) * env(i / RATE, 0.002, 0.04) for i in range(n)])
    n = int(RATE * 0.06)
    write(os.path.join(d, 'click.wav'), [random.Random(i).uniform(-1, 1) * env(i / RATE, 0.0005, 0.008) for i in range(n)])
    n = int(RATE * 2.0)
    write(os.path.join(d, 'ding.wav'), [sum(a * math.sin(2 * math.pi * f * i / RATE) for f, a in ((1320, 1), (2640, .4), (3960, .2))) * env(i / RATE, 0.003, 0.5) for i in range(n)])
    n = int(RATE * 1.2)
    write(os.path.join(d, 'boom.wav'), [math.sin(2 * math.pi * (90 * math.exp(-i / RATE * 3)) * i / RATE) * env(i / RATE, 0.004, 0.35) for i in range(n)])
    n = int(RATE * 0.2)
    write(os.path.join(d, 'clap.wav'), [s * env(i / RATE, 0.001, 0.05) * 3 for i, s in enumerate(noise_lowpass(n, lambda t: 2500, seed=7))])
    n = int(RATE * 0.3)
    write(os.path.join(d, 'beep.wav'), [0.6 * math.sin(2 * math.pi * 1000 * i / RATE) * (1 if i < n - 400 else (n - i) / 400) for i in range(n)])
    notes = [523.25, 659.25, 783.99, 1046.5]
    n = int(RATE * 1.6)
    write(os.path.join(d, 'chime.wav'), [sum(math.sin(2 * math.pi * f * i / RATE) * env(max(0, i / RATE - k * 0.12), 0.002, 0.45) * (i / RATE >= k * 0.12) for k, f in enumerate(notes)) for i in range(n)])
    n = int(RATE * 2.5)
    write(os.path.join(d, 'riser.wav'), [(0.5 * math.sin(2 * math.pi * (200 + 1400 * (i / n) ** 2) * i / RATE) + 0.5 * s) * (i / n) ** 1.5 for i, s in enumerate(noise_lowpass(n, lambda t: 500 + 6000 * t / 2.5, seed=3))])
    n = int(RATE * 0.6)
    write(os.path.join(d, 'swoosh_up.wav'), [s * math.sin(math.pi * i / n) * 3 for i, s in enumerate(noise_lowpass(n, lambda t: 500 + 8000 * t / 0.6, seed=5))])
    n = int(RATE * 0.5)
    rnd = random.Random(11)
    glitch = []
    for i in range(n):
        step = (i // 900) % 4
        glitch.append([math.sin(2 * math.pi * 220 * i / RATE), rnd.uniform(-1, 1), 0.0, math.copysign(1, math.sin(2 * math.pi * 880 * i / RATE))][step] * 0.6)
    write(os.path.join(d, 'glitch.wav'), glitch)
    n = int(RATE * 0.8)
    write(os.path.join(d, 'cash.wav'), [sum(math.sin(2 * math.pi * f * i / RATE) for f in (2093, 2637)) * env(i / RATE, 0.002, 0.18) * 0.5 + (random.Random(i).uniform(-1, 1) * env(i / RATE, 0.001, 0.03)) for i in range(n)])


def music():
    """Short loops: chord pads, bass, and drums on a grid."""
    d = os.path.join(OUT, 'music')
    rate = 22050

    def loop(name, bpm, chords, bars, style):
        beat = 60 / bpm
        total = int(rate * beat * 4 * bars)
        out = [0.0] * total
        rnd = random.Random(name)
        for bar in range(bars):
            root = chords[bar % len(chords)]
            for b in range(4):
                t0 = int(rate * beat * (bar * 4 + b))
                # Kick on 1 and 3, snare on 2 and 4, hats on eighths.
                for i in range(int(rate * 0.25)):
                    t = i / rate
                    if t0 + i >= total:
                        break
                    if b % 2 == 0 or style == 'upbeat':
                        out[t0 + i] += 0.9 * math.sin(2 * math.pi * 55 * math.exp(-t * 20) * t * 3) * math.exp(-t * 18)
                    if b % 2 == 1:
                        out[t0 + i] += 0.35 * rnd.uniform(-1, 1) * math.exp(-t * 30)
                for half in (0, 0.5):
                    th = int(rate * beat * (bar * 4 + b + half))
                    for i in range(int(rate * 0.04)):
                        if th + i < total:
                            out[th + i] += 0.12 * rnd.uniform(-1, 1) * math.exp(-i / rate * 120)
                # Bass on every beat.
                for i in range(int(rate * beat * 0.9)):
                    if t0 + i < total:
                        t = i / rate
                        out[t0 + i] += 0.35 * math.sin(2 * math.pi * root / 2 * t) * math.exp(-t * 3)
            # Pad: root, third, fifth across the bar.
            start = int(rate * beat * bar * 4)
            length = int(rate * beat * 4)
            third = root * (2 ** (4 / 12) if style != 'cinematic' else 2 ** (3 / 12))
            fifth = root * 2 ** (7 / 12)
            for i in range(length):
                t = i / rate
                a = min(1, t * 4) * min(1, (length - i) / rate * 4)
                out[start + i] += 0.12 * a * sum(math.sin(2 * math.pi * f * t) + 0.3 * math.sin(4 * math.pi * f * t) for f in (root, third, fifth))
        write(os.path.join(d, f'{name}.wav'), out, rate)

    loop('upbeat', 120, [261.63, 349.23, 392.0, 329.63], 8, 'upbeat')
    loop('chill', 84, [220.0, 174.61, 261.63, 196.0], 6, 'chill')
    loop('cinematic', 70, [146.83, 116.54, 174.61, 130.81], 4, 'cinematic')


if __name__ == '__main__':
    sfx()
    music()
    print('sounds written to', os.path.abspath(OUT))
