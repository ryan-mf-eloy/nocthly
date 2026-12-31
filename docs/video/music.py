"""Composes the soundtrack and the sounds of the film: python3 music.py out.wav. Everything is synthesised here, nothing is sampled."""
import sys, wave
import numpy as np

SR, BEAT, DUR = 48000, 0.6, 79.2
N = int(DUR * SR)
BAR = 4 * BEAT
rng = np.random.default_rng(11)
hz = lambda m: 440.0 * 2 ** ((m - 69) / 12)
music, sent, duck_bus, fx, fx_sent = (np.zeros((N + SR * 4, 2)) for _ in range(5))


def put(bus, t, y, gain=1.0, pan=0.0):
    i = int(t * SR)
    if y.ndim == 1:
        a = (pan + 1) * np.pi / 4
        y = np.stack([y * np.cos(a), y * np.sin(a)], 1) * 1.2
    n = min(len(y), len(bus) - i)
    if n > 0:
        bus[i:i + n] += y[:n] * gain


def time(d):
    return np.arange(int(d * SR)) / SR


def env(d, a=.005, r=.05):
    t = time(d)
    return np.clip(t / a, 0, 1) * np.clip((d - t) / r, 0, 1)


def band(y, lo, hi, soft=.35):
    """Smooth band-pass in the spectrum."""
    f = np.fft.rfftfreq(len(y), 1 / SR) + 1e-6
    g = 1 / (1 + (lo / f) ** (2 / soft)) if lo else 1
    g = g / (1 + (f / hi) ** (2 / soft)) if hi else g
    return np.fft.irfft(np.fft.rfft(y, axis=0) * (g[:, None] if y.ndim > 1 else g), len(y), axis=0)


noise = lambda d: rng.standard_normal(int(d * SR))


def sweep(d, f0, f1, width=1.2, shape=lambda p: p):
    """Noise whose band moves from f0 to f1."""
    y, out, t = noise(d), np.zeros(int(d * SR)), time(d) / d
    c = np.geomspace(min(f0, f1) * .7, max(f0, f1) * 1.4, 14)
    pos = np.log(f0) + (np.log(f1) - np.log(f0)) * shape(t)
    for k in c:
        out += band(y, k / 1.25, k * 1.25) * np.exp(-((np.log(k) - pos) / (width * .35)) ** 2)
    return out / (np.abs(out).max() + 1e-9)


# ---- Instruments
def pad(notes, d, bright=1.0):
    t = time(d + .9)
    e = np.clip(t / .35, 0, 1) ** 1.5 * np.clip((d + .9 - t) / 1.1, 0, 1) ** 1.3
    out = np.zeros((len(t), 2))
    for m in notes:
        for cents, side in ((-6, 0), (5, 1), (0, None)):
            f, y = hz(m) * 2 ** (cents / 1200), np.zeros(len(t))
            for h in range(1, 9):
                if f * h > 9000: break
                y += np.sin(2 * np.pi * f * h * t + rng.random() * 6.28) / h ** (2.1 - .55 * bright) * (1 + .25 * np.sin(2 * np.pi * (.11 + .05 * h) * t + h))
            if side is None: out += y[:, None] * .5
            else: out[:, side] += y
    return out * e[:, None] / len(notes) * .3


def pluck(m, d=.9, bright=1.0):
    t, f = time(d), hz(m)
    y = np.sin(2 * np.pi * f * t + 1.6 * bright * np.exp(-t * 14) * np.sin(2 * np.pi * f * 2 * t)) * np.exp(-t * 6.5)
    return (y + .25 * np.sin(2 * np.pi * f * 3 * t) * np.exp(-t * 18)) * env(d, .002, .08)


def bell(m, d=2.2):
    t, f = time(d), hz(m)
    y = np.sin(2 * np.pi * f * t + .9 * np.exp(-t * 5) * np.sin(2 * np.pi * f * 3.5 * t)) * np.exp(-t * 2.4) + .35 * np.sin(2 * np.pi * f * 2 * t) * np.exp(-t * 4)
    return y * env(d, .004, .2)


def keys(m, d=1.6):
    t, f = time(d), hz(m)
    y = sum(np.sin(2 * np.pi * f * h * t * (1 + .0003 * h * h)) * a * np.exp(-t * (2.2 + h * 1.3)) for h, a in ((1, 1), (2, .45), (3, .22), (4, .12), (5, .06)))
    return y * env(d, .004, .15)


def bass(m, d):
    t, f = time(d), hz(m)
    y = np.sin(2 * np.pi * f * t) + .32 * np.sin(4 * np.pi * f * t) * np.exp(-t * 3) + .1 * np.sin(6 * np.pi * f * t) * np.exp(-t * 6)
    return np.tanh(1.3 * y) * env(d, .008, .06)


t_ = time(.42)
KICK = np.sin(2 * np.pi * (46 * t_ + 95 / 34 * (1 - np.exp(-34 * t_)))) * np.exp(-t_ * 9) + .12 * band(noise(.42), 1500, 7000) * np.exp(-t_ * 160)
SNAP = band(noise(.3), 900, 6500) * (np.exp(-time(.3) * 26) + .7 * np.exp(-np.abs(time(.3) - .012) * 300))
HAT = band(noise(.12), 7500, 15000) * np.exp(-time(.12) * 55)
SHAKE = band(noise(.1), 5200, 12000) * np.exp(-((time(.1) - .02) / .018) ** 2)
OPEN = band(noise(.4), 7000, 14000) * np.exp(-time(.4) * 11)

# ---- The harmony, one chord per bar of 2.4 s
CH = {'Bm': (35, [59, 62, 66, 69]), 'G': (31, [59, 62, 67, 69]), 'D': (38, [57, 62, 66, 69]), 'A': (33, [57, 61, 64, 71]), 'Em': (40, [59, 64, 67, 71]), 'Asus': (33, [57, 62, 64, 71])}
BARS = 'Bm G Asus D | Bm G D A | Bm G D A | Em G | Bm G D A G | Em Bm | G A | Bm G A | Bm G | D A | G D D'.replace('|', ' ').split()
assert len(BARS) == 33
at = lambda b: b * BAR
FULL = [*range(5, 12), 13, *range(15, 19), *range(22, 28), 28, 29]  # bars with the whole rhythm
LIGHT = [4, 12, 14, 21]
for b, c in enumerate(BARS):
    root, notes = CH[c]
    big = b in FULL
    last = b >= 31
    v = .6 if b < 3 else 1.15 if b == 3 else .72 if b in (12, 19, 20) else .9
    d = BAR * 1.0 if b != 32 else BAR - .5
    if b == 32: continue
    p = pad(notes if b < 28 else notes + [notes[1] + 12], BAR * 2 - .6 if b == 31 else d, 1.0 if big or b in (3, 31) else .55)
    put(duck_bus, at(b), p, v * .62); put(sent, at(b), p, .35 * v)
    # Bass
    if b >= 3:
        if big:
            for k, (s, l) in enumerate(((0, .75), (1.5, .4), (2.5, .4), (3, .8))):
                put(duck_bus, at(b) + s * BEAT, bass(root + (12 if k == 2 else 0), l * BEAT), .30)
        else: put(duck_bus, at(b), bass(root, (BAR * 1.9 if b == 31 else BAR) * .96), .26)
    # Arpeggio
    if (b >= 4 and b <= 29) and b not in (19, 20):
        seq = [0, 2, 1, 3, 2, 1, 3, 2]
        for s in range(16 if big else 8):
            st = BEAT / 4 if big else BEAT / 2
            m = notes[seq[s % 8]] + 12 + (12 if s % 8 == 3 and big else 0)
            acc = 1.0 if s % 4 == 0 else .62 if s % 2 == 0 else .42
            y = pluck(m, .7, .5 + .5 * acc + .3 * (b in (22, 23, 24, 25)))
            pan = .55 * np.sin(s * 1.3 + b)
            for e in range(4):
                put(music if e == 0 else sent, at(b) + s * st + e * BEAT * .75, y, .105 * acc * .46 ** e, pan * (-1) ** e)
            put(sent, at(b) + s * st, y, .05 * acc, pan)
    # Drums
    if big or b in LIGHT:
        for k in range(4):
            if big or k % 2 == 0: put(music, at(b) + k * BEAT, KICK, .62 if big else .42)
            if big and k % 2 == 1: put(music, at(b) + k * BEAT, SNAP, .30, .06); put(sent, at(b) + k * BEAT, SNAP, .10)
            if big: put(music, at(b) + (k + .5) * BEAT, OPEN if k == 3 else HAT, .07 if k == 3 else .11, .25)
            for s in range(4): put(music, at(b) + (k + s / 4) * BEAT, SHAKE, (.06 if s % 2 else .035) * (1 if big else .6), -.35)
        if b in (11, 13, 18, 25, 29):  # a small turn into the next scene
            for k, s in enumerate((3, 3.25, 3.5, 3.75)): put(music, at(b) + s * BEAT, SNAP, .10 + .05 * k, -.2 + .13 * k)

# ---- The melody: a small motif that comes back
MOTIF = [(0, 78), (.75, 76), (1.5, 74), (2.5, 69), (4, 71), (4.75, 74), (5.5, 76), (6.5, 74)]
for start, inst, g, up in ((at(8), bell, .085, 0), (at(10), bell, .085, 0), (at(15), keys, .10, 0), (at(17), keys, .10, 0), (at(23), bell, .10, 0), (at(26), bell, .11, 0), (at(28), keys, .13, 0), (at(28), bell, .06, 12)):
    for s, m in MOTIF:
        y = inst(m + up)
        put(music, start + s * BEAT, y, g, .12); put(sent, start + s * BEAT, y, g * .9)
for t, m in ((0, 66), (1.2, 71), (2.4, 69), (3.6, 74), (4.8, 78), (6, 76)):  # the opening, alone
    put(music, t + .02, keys(m, 2.4), .15); put(sent, t + .02, keys(m, 2.4), .2)
for t, m in ((45.6, 78), (46.8, 74), (48, 71), (49.2, 76)): put(sent, t, bell(m, 3), .16); put(music, t, bell(m, 3), .05)
for k, m in enumerate((62, 66, 69, 74, 78, 81)): put(music, 74.4 + k * .035, keys(m, 3.6), .12, -.4 + .16 * k); put(sent, 74.4 + k * .035, keys(m, 3.6), .14)

# ---- Sounds of the picture
ding = lambda ms, step=.07, g=.12: [(k * step, bell(m, 1.6), g) for k, m in enumerate(ms)]


def boom(t, g=1.0):
    d = time(2.2)
    put(fx, t, np.sin(2 * np.pi * (38 * d + 60 / 9 * (1 - np.exp(-9 * d)))) * np.exp(-d * 2.6), .62 * g)
    n = band(noise(2.2), 200, 6000) * np.exp(-d * 5)
    put(fx, t, n, .10 * g); put(fx_sent, t, n, .16 * g)


def riser(t0, t1, g=.2):
    d = t1 - t0
    y = sweep(d, 300, 7000, 1.6) * (time(d) / d) ** 2.2
    s = np.sin(2 * np.pi * np.cumsum(220 * 2 ** (2 * (time(d) / d) ** 1.5)) / SR) * (time(d) / d) ** 3
    put(fx, t0, y, g, .1); put(fx, t0, s, g * .22); put(fx_sent, t0, y, g * .5)


def whoosh(t, d=.6, up=True, g=.13, pan=0.0):
    p = time(d) / d
    y = sweep(d, 500 if up else 3600, 3600 if up else 400, 1.5) * np.sin(np.pi * np.clip(p, 0, 1) ** .8) ** 2
    put(fx, t - d * .4, y, g, pan); put(fx_sent, t - d * .4, y, g * .5, -pan)


def pop(t, f=520, g=.16, pan=0.0):
    d = time(.16)
    y = np.sin(2 * np.pi * (f * d + f * .5 / 40 * (1 - np.exp(-40 * d)))) * np.exp(-d * 34)
    put(fx, t, y, g, pan); put(fx_sent, t, y, g * .4, pan)


def tick(t, g=.08, f=2600, pan=0.0):
    d = time(.05)
    put(fx, t, band(noise(.05), f * .6, f * 2) * np.exp(-d * 170) + .3 * np.sin(2 * np.pi * f * .42 * d) * np.exp(-d * 140), g, pan)


def key(t, g=.3, low=1.0):
    d = time(.14)
    y = band(noise(.14), 1200, 6000) * np.exp(-d * 120) + .8 * np.sin(2 * np.pi * 170 * low * d) * np.exp(-d * 55)
    put(fx, t, y, g); put(fx, t + .11, band(noise(.05), 2500, 8000) * np.exp(-time(.05) * 160), g * .4)


def shutter(t, g=.3):
    for o, k in ((0, 1), (.062, .8)):
        d = time(.07)
        put(fx, t + o, band(noise(.07), 1600, 9000) * np.exp(-d * 75), g * k); put(fx_sent, t + o, band(noise(.07), 1600, 9000) * np.exp(-d * 75), g * k * .3)


def chime(t, ms, step=.07, g=.12):
    for k, m in enumerate(ms): put(fx, t + k * step, bell(m, 1.8), g, -.2 + .15 * k); put(fx_sent, t + k * step, bell(m, 1.8), g * .8)


tick(3.6, .2, 3200, -.1); tick(3.64, .16, 3600, .1); tick(3.95, .06); tick(4.3, .06); pop(4.8, 330, .3); chime(4.8, (74, 81), .09, .07)
riser(5.7, 7.2, .2); boom(7.2, 1.0); chime(7.2, (62, 69, 74, 78, 81), .05, .08)
whoosh(9.85, 1.0, False, .16); pop(10.55, 210, .22); tick(10.4, .06)
key(11.4); key(11.7, .3, .94); key(12, .36, .85); whoosh(12.05, .5, True, .12); pop(12.05, 300, .22)
for k in range(66):
    t = 14.7 + k * 4.6 / 66
    if rng.random() < .86: tick(t + rng.random() * .02, .05 + .035 * rng.random(), 2100 + 900 * rng.random(), -.3 + .6 * rng.random())
whoosh(17.95, .7, True, .16, .2); pop(18.15, 260, .16)
pop(19.5, 640, .17, .3); tick(20, .08); tick(20.85, .08); chime(21.6, (81,), .05, .05)
for k in range(3): pop(22.5 + k * .16, 700 + 90 * k, .07)
whoosh(24.1, .6, True, .08); pop(24.2, 440, .14); key(26.4, .24, 1.2); chime(26.64, (74, 78, 81), .075, .11)
whoosh(28.45, .8, True, .2)
for k in range(4): pop(28.8 + k * .6, 420 * 2 ** (k * 3 / 12), .2); tick(28.8 + k * .6, .09)
riser(29.9, 31.2, .2); boom(31.2, .95); chime(31.2, (74, 78, 81, 86, 90), .045, .10)
for k in range(26): put(fx, 31.25 + k * .055, pluck(86 + rng.choice([0, 2, 4, 7, 9, 12]), .3, 1.4), .035, rng.uniform(-.8, .8))
whoosh(31.95, .9, True, .16, -.2); whoosh(33.6, .5, False, .1)
pop(34.02, 300, .16); whoosh(36.2, .5, True, .08, .3); shutter(36.6, .34); whoosh(37, .6, True, .08); pop(37.2, 480, .2)
whoosh(38.45, .5, True, .12); pop(38.45, 280, .2); tick(39.3, .08); tick(39.75, .06); tick(40.5, .06)
chime(40.95, (81, 86), .1, .10); pop(41.3, 560, .12); whoosh(43.9, .9, False, .12); whoosh(45.75, 1.0, False, .12)
pop(46.7, 420, .1, -.4); pop(47, 480, .1, .4)
put(fx, 47.55, band(noise(.9), 2500, 11000) * (time(.9) / .9) ** 2 * env(.9, .01, .08), .10, .5); chime(48.35, (90, 85), .1, .05)
whoosh(50.45, .7, True, .14); riser(49.7, 50.4, .08)
for t, f in ((51.3, 330), (51.6, 262), (52.2, 392), (52.8, 440)): pop(t, f, .2); tick(t, .07)
whoosh(55.2, .6, True, .15, .3); [tick(55.4 + k * .045, .07) for k in range(9)]; pop(56.1, 700, .15, .3); pop(56.4, 790, .15, .3); tick(56.55, .1)
whoosh(57.6, .6, True, .15, -.3); shutter(58.5, .36); whoosh(58.85, .35, True, .08, -.2); pop(59.05, 520, .16, -.2)
whoosh(60, .6, True, .15, .3); put(fx, 60.12, np.sin(2 * np.pi * 880 * time(.12)) * env(.12, .005, .03), .05); tick(60.7, .1); tick(61.5, .08)
whoosh(62.4, .9, True, .16)
for k in range(16): put(fx, 62.62 + k * .055, pluck([74, 76, 78, 81, 83, 86][k % 6] + 12 * (k // 12), .5, 1), .055, -.7 + 1.4 * ((k * 7) % 16) / 15)
whoosh(66.95, .7, False, .16)
for k in range(4): boom(67.2 + k * 1.2, .45); whoosh(67.2 + k * 1.2, .4, True, .07, .3 * (-1) ** k)
pop(72.65, 260, .2); whoosh(72.6, .4, False, .1); tick(72.85, .08); riser(73.2, 74.4, .14); boom(74.4, .75); tick(75.9, .2, 3400); chime(75.93, (86, 90), .07, .09)

# ---- Mix
n = len(music)
duck = np.ones(n)
for b in FULL:
    for k in range(4):
        i = int((at(b) + k * BEAT) * SR); l = int(.38 * SR)
        duck[i:i + l] = np.minimum(duck[i:i + l], 1 - .55 * np.exp(-np.arange(l) / SR * 9) * (1 - np.exp(-np.arange(l) / SR * 400)))
duck_bus *= duck[:, None]
sent *= (.45 + .55 * duck)[:, None]


def reverb(x, length=2.6, damp=5200):
    t = time(length)
    ir = np.stack([band(noise(length), 180, damp) for _ in 'LR'], 1) * (np.exp(-t * 2.7) * np.clip(t / .018, 0, 1))[:, None]
    ir /= np.sqrt((ir ** 2).sum(0))
    size = 1 << int(np.ceil(np.log2(len(x) + len(ir))))
    return np.fft.irfft(np.fft.rfft(x, size, axis=0) * np.fft.rfft(ir, size, axis=0), size, axis=0)[:len(x)]


# How loud the music is, bar by bar: it breathes with the scenes.
LEVEL = [.50, .54, .60, .85, .50, .66, .74, .78, .72, .76, .80, .84, .42, 1.0, .50, .74, .78, .80, .84, .36, .40, .56, .84, 1.0, 1.0, 1.0, .92, .96, 1.0, 1.0, .40, .86, .80]
ride = np.interp(np.arange(n) / SR, *zip(*[(at(b) + o, v) for b, v in enumerate(LEVEL) for o in (.04, BAR - .12)]))[:, None]
mix = (music * 1.15 + duck_bus * .9 + band(reverb(sent), 200, 9000) * .42) * ride + (fx + reverb(fx_sent, 2.2, 7000) * .7) * 1.9
mix = band(mix, 28, 17500)[:N]
t = np.arange(N) / SR
mix *= (np.clip(t / .08, 0, 1) * np.clip((DUR - t) / 1.4, 0, 1) ** 1.4)[:, None]
mix = np.tanh(mix / np.percentile(np.abs(mix), 99.95) * .8) * 1.12
mix *= min(1, .84 / np.abs(mix).max())
with wave.open(sys.argv[1], 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((np.clip(mix, -1, 1) * 32767).astype('<i2').tobytes())
