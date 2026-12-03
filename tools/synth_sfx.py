#!/usr/bin/env python3
"""Synthesizes LAST MILE's procedural sounds into assets/sfx/*.ogg.

Every file here can be replaced by a real recording with the same name: the game loads
whatever assets/sfx/<name>.ogg (or .mp3 / .wav) holds.
Run:  python3 tools/synth_sfx.py   (needs numpy, scipy, ffmpeg)
"""
import os, subprocess, tempfile
import numpy as np
from scipy.signal import butter, lfilter
from scipy.io import wavfile

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sfx")
rng = np.random.default_rng(7)


def t(d):
    return np.arange(int(d * SR)) / SR


def noise(d):
    return rng.standard_normal(int(d * SR))


def bp(x, lo, hi, order=2):
    b, a = butter(order, [lo / (SR / 2), min(hi / (SR / 2), 0.99)], btype="band")
    return lfilter(b, a, x)


def lp(x, f, order=2):
    b, a = butter(order, min(f / (SR / 2), 0.99), btype="low")
    return lfilter(b, a, x)


def hp(x, f, order=2):
    b, a = butter(order, f / (SR / 2), btype="high")
    return lfilter(b, a, x)


def env(n, a, d, curve=4.0):
    """attack seconds, then exponential decay over d seconds"""
    e = np.ones(n)
    na = max(1, int(a * SR))
    e[:na] = np.linspace(0, 1, na)
    rest = n - na
    if rest > 0:
        e[na:] = np.exp(-curve * np.arange(rest) / max(1, d * SR))
    return e


def smooth_noise(n, rate, lo=0.0, hi=1.0):
    """slowly varying random curve (for modulation)"""
    k = max(2, int(n / SR * rate) + 2)
    pts = rng.uniform(lo, hi, k)
    xs = np.linspace(0, n, k)
    return np.interp(np.arange(n), xs, pts)


def reverb(x, size=1.2, wet=0.3):
    n = int(size * SR)
    ir = rng.standard_normal(n) * np.exp(-6.0 * np.arange(n) / n)
    ir = lp(ir, 3500)
    y = np.convolve(x, ir)[: len(x) + n]
    y = y / (np.max(np.abs(y)) + 1e-9) * np.max(np.abs(x))
    out = np.zeros(len(y))
    out[: len(x)] += x * (1 - wet)
    out += y * wet
    return out


def loopify(x, xf=0.6):
    """crossfade the tail into the head so the file loops without a click"""
    n = int(xf * SR)
    head = x[:n].copy()
    tail = x[-n:].copy()
    f = np.linspace(0, 1, n)
    x = x[: len(x) - n].copy()
    x[:n] = tail * (1 - f) + head * f
    return x


def save(name, x, peak=0.85, q=4):
    x = np.asarray(x, dtype=np.float64)
    m = np.max(np.abs(x)) + 1e-9
    x = x / m * peak
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        wavfile.write(tf.name, SR, (x * 32767).astype(np.int16))
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tf.name, "-c:a", "libvorbis", "-q:a", str(q),
                        os.path.join(OUT, name + ".ogg")], check=True)
        os.unlink(tf.name)


def place(total, events):
    out = np.zeros(int(total * SR))
    for at, s in events:
        i = int(at * SR)
        j = min(len(out), i + len(s))
        out[i:j] += s[: j - i]
    return out


# ---------------- ambience ----------------
def wind_loop():
    d = 14.0
    n = noise(d)
    g = smooth_noise(len(n), 0.5, 0.25, 1.0)
    lo = lp(n, 380) * g
    gust = bp(noise(d), 500, 1400) * smooth_noise(len(n), 0.35, 0.0, 0.6) ** 2
    whistle = bp(noise(d), 900, 1100, 3) * smooth_noise(len(n), 0.2, 0.0, 0.25)
    save("wind_loop", loopify(lo + gust * 0.5 + whistle * 0.4), 0.7)


def leaves_loop():
    d = 12.0
    n = hp(noise(d), 1800)
    g = smooth_noise(len(n), 1.5, 0.0, 1.0) ** 3
    crackle = np.zeros(len(n))
    for _ in range(260):
        i = rng.integers(0, len(n) - 400)
        crackle[i:i + 300] += hp(noise(300 / SR), 2500) * np.exp(-np.arange(300) / 50) * rng.uniform(0.2, 1)
    save("leaves_loop", loopify(n * g * 0.4 + crackle * 0.5), 0.6)


def crickets_loop():
    d = 10.0
    x = np.zeros(int(d * SR))
    tt = t(d)
    for k in range(3):
        f = rng.uniform(3800, 4800)
        rate = rng.uniform(14, 22)
        chirp_gate = (np.sin(2 * np.pi * rate * tt + k) > 0.55).astype(float)
        slow = (np.sin(2 * np.pi * rng.uniform(0.25, 0.5) * tt + k * 2) > -0.2).astype(float)
        x += np.sin(2 * np.pi * f * tt) * lp(chirp_gate * slow, 300) * rng.uniform(0.3, 0.7)
    save("crickets_loop", loopify(reverb(x, 0.8, 0.4)[:len(x)]), 0.35)


def tunnel_loop():
    d = 12.0
    tt = t(d)
    hum = np.sin(2 * np.pi * 50 * tt) * 0.4 + np.sin(2 * np.pi * 100 * tt) * 0.2 + np.sin(2 * np.pi * 150 * tt) * 0.08
    air = lp(noise(d), 220) * 1.5
    drips = place(d, [(rng.uniform(0, d - 1), drip_one() * 0.4) for _ in range(7)])
    save("tunnel_loop", loopify(hum * smooth_noise(len(tt), 0.3, 0.6, 1.0) + air + reverb(drips, 1.5, 0.6)[:len(tt)]), 0.6)


def drip_one():
    d = 0.25
    tt = t(d)
    f = 1400 * np.exp(-tt * 9) + 700
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-tt * 30)


def static_loop():
    d = 6.0
    n = bp(noise(d), 300, 5000)
    crack = (rng.random(len(n)) > 0.9985) * rng.uniform(-3, 3, len(n))
    g = smooth_noise(len(n), 6, 0.5, 1.0)
    save("static_loop", loopify(n * g + lp(crack, 4000), 0.2), 0.5)


def static_burst():
    d = 0.6
    n = bp(noise(d), 400, 6000) * env(int(d * SR), 0.005, 0.4, 3)
    save("static_burst", n, 0.6)


def squelch(name, up):
    d = 0.18
    tt = t(d)
    f = (1100 if up else 900) + (400 if up else -300) * tt / d
    tone = np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.4
    n = bp(noise(d), 800, 4000) * 0.6
    save(name, (tone + n) * env(len(tt), 0.003, 0.12, 3), 0.5)


def station_pad():
    d = 16.0
    tt = t(d)
    chords = [[110, 130.8, 164.8], [98, 116.5, 146.8], [87.3, 110, 130.8], [82.4, 98, 123.5]]
    x = np.zeros(len(tt))
    seg = len(tt) // 4
    for i, ch in enumerate(chords):
        s = slice(i * seg, (i + 1) * seg)
        for f in ch:
            for det in (0.997, 1.003):
                x[s] += np.sin(2 * np.pi * f * 2 * det * tt[s]) * 0.2
        x[s] *= np.minimum(1, np.minimum(np.arange(seg) / (SR * 0.8), (seg - np.arange(seg)) / (SR * 0.8)))
    x = lp(x, 1800) + bp(noise(d), 500, 3000) * 0.05
    save("station_pad_loop", loopify(reverb(x, 2.0, 0.4)[:len(x)], 1.0), 0.55)


def station_talk():
    d = 14.0
    x = np.zeros(int(d * SR))
    pos = 0.3
    while pos < d - 1:
        syl = rng.uniform(0.09, 0.22)
        f0 = rng.uniform(95, 140)
        tt = t(syl)
        src = np.sign(np.sin(2 * np.pi * f0 * tt)) * 0.5 + noise(syl) * 0.1
        f1, f2 = rng.uniform(300, 800), rng.uniform(900, 2200)
        v = bp(src, f1 * 0.8, f1 * 1.2) + bp(src, f2 * 0.85, f2 * 1.15) * 0.6
        v *= np.sin(np.pi * np.arange(len(tt)) / len(tt))
        i = int(pos * SR)
        x[i:i + len(v)] += v
        pos += syl + (rng.uniform(0.25, 0.6) if rng.random() < 0.18 else rng.uniform(0.0, 0.05))
    x = bp(x, 300, 3200) + bp(noise(d), 500, 4000) * 0.04
    save("station_talk_loop", loopify(x, 0.4), 0.6)


def tune_sweep():
    d = 1.2
    tt = t(d)
    f = 600 + 1800 * np.sin(np.pi * tt / d)
    tone = np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.25
    n = bp(noise(d), 500, 5000) * 0.8
    save("tune_sweep", (tone + n) * env(len(tt), 0.05, 1.0, 1.5), 0.5)


# ---------------- creature ----------------
def creature_breath_loop():
    d = 9.0
    x = np.zeros(int(d * SR))
    pos = 0.0
    while pos < d - 2.2:
        inh = rng.uniform(1.0, 1.6)
        n = bp(noise(inh), 250, 1600) * np.sin(np.pi * np.arange(int(inh * SR)) / (inh * SR)) ** 2
        rattle = np.sin(2 * np.pi * 38 * t(inh)) * 0.5 + 0.5
        n *= 0.6 + 0.4 * rattle
        i = int(pos * SR)
        x[i:i + len(n)] += n
        pos += inh + rng.uniform(0.1, 0.3)
        exh = rng.uniform(1.2, 1.8)
        tt = t(exh)
        growl = (np.sin(2 * np.pi * (55 + 8 * np.sin(2 * np.pi * 3 * tt)) * tt) * 0.6 +
                 lp(noise(exh), 300)) * np.sin(np.pi * tt / exh) ** 1.5
        ex = bp(noise(exh), 150, 900) * np.sin(np.pi * tt / exh) * 0.8 + growl * 0.5
        i = int(pos * SR)
        x[i:i + len(ex)] += ex
        pos += exh + rng.uniform(0.3, 0.8)
    save("creature_breath_loop", loopify(reverb(x, 0.6, 0.2)[:len(x)], 0.5), 0.8)


def creature_growl(name, d, base):
    tt = t(d)
    f = base * (1 + 0.15 * np.sin(2 * np.pi * 2.3 * tt) + 0.06 * smooth_noise(len(tt), 8, -1, 1))
    ph = np.cumsum(f) / SR * 2 * np.pi
    src = np.sin(ph) + 0.5 * np.sin(2 * ph) + 0.3 * np.sin(3.01 * ph)
    src = src * (1 + 0.6 * lp(noise(d), 60)) + bp(noise(d), 200, 900) * 0.6
    v = bp(src, 80, 1400) * env(len(tt), 0.25, d * 0.8, 2.5)
    save(name, reverb(v, 1.4, 0.35), 0.85)


def creature_click(name):
    d = 1.1
    events = []
    at = 0.0
    for _ in range(rng.integers(3, 7)):
        s = hp(noise(0.03), 1500) * np.exp(-np.arange(int(0.03 * SR)) / 60)
        events.append((at, s * rng.uniform(0.5, 1)))
        at += rng.uniform(0.03, 0.16)
    save(name, reverb(place(d, events), 0.5, 0.3), 0.8)


def whisper(name, d):
    x = np.zeros(int(d * SR))
    pos = 0.15
    while pos < d - 0.4:
        syl = rng.uniform(0.12, 0.3)
        src = noise(syl)
        f1, f2 = rng.uniform(500, 900), rng.uniform(1400, 2600)
        v = bp(src, f1 * 0.85, f1 * 1.15) * 0.8 + bp(src, f2 * 0.9, f2 * 1.1) + hp(src, 4500) * 0.5 * (rng.random() < 0.3)
        v *= np.sin(np.pi * np.arange(len(v)) / len(v)) ** 1.5
        i = int(pos * SR)
        x[i:i + len(v)] += v
        pos += syl + rng.uniform(0.0, 0.18)
    save(name, reverb(x, 1.6, 0.45), 0.75)


def mimic(name, d, base, wobble):
    """a voice-shaped call with no words: what the creature does with a human throat"""
    tt = t(d)
    f0 = base * (1 + wobble * np.sin(2 * np.pi * 5.5 * tt)) * np.interp(tt, [0, d * 0.3, d], [1.05, 1.15, 0.8])
    ph = np.cumsum(f0) / SR * 2 * np.pi
    src = sum(np.sin(k * ph) / k for k in range(1, 12))
    v = bp(src, 400, 1100) + bp(src, 1300, 2600) * 0.5
    v *= env(len(tt), 0.08, d, 1.2) * (np.sin(np.pi * tt / d) ** 0.5)
    v = v * (1 + 0.5 * bp(noise(d), 30, 90))
    save(name, reverb(v, 2.4, 0.55), 0.7)


def knock(name, metal=False):
    d = 2.6
    hits = []
    at = 0.0
    for k in range(3):
        dd = 0.25
        tt = t(dd)
        if metal:
            s = (np.sin(2 * np.pi * 420 * tt) + 0.6 * np.sin(2 * np.pi * 1130 * tt) + 0.4 * np.sin(2 * np.pi * 2210 * tt)) * np.exp(-tt * 14)
            s += hp(noise(dd), 2000) * np.exp(-tt * 80) * 0.6
        else:
            s = (np.sin(2 * np.pi * 95 * tt) + 0.6 * np.sin(2 * np.pi * 190 * tt)) * np.exp(-tt * 28) + lp(noise(dd), 1600) * np.exp(-tt * 60)
        hits.append((at, s))
        at += [0.36, 0.42, 0.0][k]
    save(name, reverb(place(d, hits), 0.9, 0.3), 0.9)


def footstep(surface, i):
    d = 0.35
    tt = t(d)
    nn = int(d * SR)
    if surface == "grass":
        s = bp(noise(d), 300, 4000) * env(nn, 0.01, 0.12, 3)
        s += hp(noise(d), 3000) * env(nn, 0.02, 0.15, 4) * 0.4
    elif surface == "gravel":
        s = np.zeros(nn)
        for _ in range(40):
            k = rng.integers(0, nn // 2)
            L = 140
            s[k:k + L] += hp(noise(L / SR), 1800) * np.exp(-np.arange(L) / 25) * rng.uniform(0.3, 1)
        s += lp(noise(d), 600) * env(nn, 0.005, 0.06, 4) * 0.8
    elif surface == "wood":
        s = (np.sin(2 * np.pi * rng.uniform(85, 110) * tt) * 1.2 + np.sin(2 * np.pi * rng.uniform(220, 260) * tt) * 0.5) * np.exp(-tt * 26)
        s += lp(noise(d), 1800) * np.exp(-tt * 70) * 0.7
    elif surface == "metal":
        s = (np.sin(2 * np.pi * rng.uniform(380, 460) * tt) + 0.5 * np.sin(2 * np.pi * rng.uniform(980, 1150) * tt)) * np.exp(-tt * 18) * 0.6
        s += hp(noise(d), 1500) * np.exp(-tt * 90)
    elif surface == "water":
        s = bp(noise(d), 400, 2500) * env(nn, 0.02, 0.2, 3) + drip_one()[:nn] * 0.3 if len(drip_one()) >= nn else bp(noise(d), 400, 2500)
    else:  # concrete / asphalt
        s = bp(noise(d), 200, 5000) * np.exp(-tt * 55) + np.sin(2 * np.pi * 75 * tt) * np.exp(-tt * 40) * 0.7
        if surface == "asphalt":
            s += hp(noise(d), 3500) * np.exp(-tt * 30) * 0.3
    save("step_%s%d" % (surface, i), s, rng.uniform(0.6, 0.8))


def creak(name, d, f_lo, f_hi):
    tt = t(d)
    f = np.interp(tt, [0, d * 0.5, d], [f_lo, f_hi, f_lo * 1.1]) * (1 + 0.04 * smooth_noise(len(tt), 25, -1, 1))
    pulses = (np.sin(np.cumsum(f) / SR * 2 * np.pi) > 0.97).astype(float)
    s = bp(pulses, 300, 2500) * 4 + bp(noise(d), 600, 1500) * 0.1
    s *= np.sin(np.pi * tt / d) ** 0.4
    save(name, reverb(s, 0.7, 0.25), 0.7)


def thud(name, d=0.5, f=70, bright=1500):
    tt = t(d)
    s = np.sin(2 * np.pi * f * tt) * np.exp(-tt * 18) + lp(noise(d), bright) * np.exp(-tt * 40)
    save(name, reverb(s, 0.5, 0.2), 0.9)


def clank(name):
    d = 0.9
    tt = t(d)
    s = sum(np.sin(2 * np.pi * f * tt) * np.exp(-tt * k) for f, k in [(523, 7), (1307, 9), (2203, 12), (3511, 18)])
    s += hp(noise(d), 2500) * np.exp(-tt * 60)
    save(name, s, 0.75)


def ratchet_loop():
    d = 3.0
    clicks = []
    at = 0.0
    while at < d - 0.1:
        for k in range(8):
            c = hp(noise(0.012), 2000) * np.exp(-np.arange(int(0.012 * SR)) / 30)
            clicks.append((at + k * 0.045, c))
        at += 0.36 + 0.4
    save("ratchet_loop", place(d, clicks), 0.6)


def crank_loop():
    d = 2.4
    tt = t(d)
    f = 14 + 2 * np.sin(2 * np.pi * 0.8 * tt)
    ph = np.cumsum(f) / SR * 2 * np.pi
    whir = np.sin(ph * 9) * 0.3 + bp(noise(d), 200, 1200) * 0.5
    chug = (0.5 + 0.5 * np.sin(ph)) ** 3
    save("crank_loop", loopify(whir * (0.4 + chug) + lp(noise(d), 150) * chug, 0.3), 0.75)


def sputter():
    d = 2.2
    pops = []
    at = 0.0
    while at < d - 0.2:
        dd = 0.12
        tt = t(dd)
        pops.append((at, (lp(noise(dd), 400) + np.sin(2 * np.pi * 60 * tt)) * np.exp(-tt * 30)))
        at += rng.uniform(0.06, 0.32)
    x = place(d, pops) * np.linspace(1, 0.2, int(d * SR))
    save("sputter", reverb(x, 0.4, 0.2), 0.8)


def pour_loop():
    d = 4.0
    n = bp(noise(d), 300, 2600) * (0.6 + 0.4 * smooth_noise(int(d * SR), 12, 0, 1))
    blubs = place(d, [(rng.uniform(0, d - 0.3), np.sin(2 * np.pi * np.cumsum(np.linspace(250, 600, int(0.08 * SR))) / SR) * np.exp(-np.arange(int(0.08 * SR)) / 500)) for _ in range(40)])
    save("pour_loop", loopify(n + blubs * 0.5, 0.4), 0.6)


def spark():
    d = 0.7
    ev = [(rng.uniform(0, 0.4), hp(noise(0.02), 3000) * np.exp(-np.arange(int(0.02 * SR)) / 40) * rng.uniform(0.4, 1)) for _ in range(14)]
    buzz = np.sin(2 * np.pi * 120 * t(d)) * env(int(d * SR), 0.01, 0.3, 4) * 0.3
    save("spark", place(d, ev) + buzz, 0.8)


def breaker():
    d = 0.8
    tt = t(d)
    s = lp(noise(d), 2500) * np.exp(-tt * 70) + np.sin(2 * np.pi * 140 * tt) * np.exp(-tt * 30) * 0.8
    s += place(d, [(0.09, hp(noise(0.02), 2000) * np.exp(-np.arange(int(0.02 * SR)) / 30))])
    save("breaker", reverb(s, 0.8, 0.3), 0.85)


def owl():
    d = 2.2
    x = np.zeros(int(d * SR))
    for at, dur, f in [(0.0, 0.35, 380), (0.5, 0.18, 370), (0.75, 0.55, 360)]:
        tt = t(dur)
        s = np.sin(2 * np.pi * f * tt * (1 - 0.06 * tt / dur)) * np.sin(np.pi * tt / dur) ** 2
        i = int(at * SR)
        x[i:i + len(s)] += s
    save("owl", reverb(lp(x, 900), 2.0, 0.55), 0.5)


def howl():
    d = 4.0
    tt = t(d)
    f = np.interp(tt, [0, 0.6, 2.4, 4.0], [420, 610, 590, 380]) * (1 + 0.01 * np.sin(2 * np.pi * 5 * tt))
    ph = np.cumsum(f) / SR * 2 * np.pi
    s = (np.sin(ph) + 0.3 * np.sin(2 * ph)) * np.sin(np.pi * tt / d) ** 0.8
    save("howl", reverb(lp(s, 1600), 2.8, 0.6), 0.45)


def flare_ignite():
    d = 1.2
    tt = t(d)
    s = hp(noise(d), 1200) * env(len(tt), 0.01, 0.9, 1.5) + bp(noise(d), 200, 800) * env(len(tt), 0.2, 1.0, 1.0) * 0.6
    save("flare_ignite", s, 0.8)


def flare_loop():
    d = 4.0
    s = bp(noise(d), 600, 7000) * (0.7 + 0.3 * smooth_noise(int(d * SR), 30, 0, 1)) + lp(noise(d), 300) * 0.4
    save("flare_loop", loopify(s, 0.3), 0.45)


def page():
    d = 0.5
    tt = t(d)
    s = hp(noise(d), 1500) * env(len(tt), 0.05, 0.35, 2) * (0.6 + 0.4 * np.sin(2 * np.pi * 18 * tt))
    save("page", s, 0.55)


def pickup():
    d = 0.35
    tt = t(d)
    s = bp(noise(d), 500, 4000) * env(len(tt), 0.03, 0.2, 3)
    save("pickup", s, 0.6)


def ui_click():
    d = 0.08
    tt = t(d)
    s = np.sin(2 * np.pi * 1800 * tt) * np.exp(-tt * 90) + hp(noise(d), 3000) * np.exp(-tt * 200) * 0.3
    save("ui_click", s, 0.35)


def house_creak(name):
    creak(name, rng.uniform(1.2, 2.0), rng.uniform(40, 70), rng.uniform(90, 150))


def metal_groan():
    d = 3.5
    tt = t(d)
    f = np.interp(tt, [0, d], [90, 70]) * (1 + 0.05 * smooth_noise(len(tt), 3, -1, 1))
    ph = np.cumsum(f) / SR * 2 * np.pi
    s = sum(np.sin(k * 1.003 * ph) / k for k in range(1, 9)) * (0.5 + 0.5 * smooth_noise(len(tt), 4, 0, 1))
    save("metal_groan", reverb(bp(s, 60, 1600) * np.sin(np.pi * tt / d), 2.0, 0.5), 0.6)


def sting():
    d = 3.0
    tt = t(d)
    s = sum(np.sin(2 * np.pi * f * tt) for f in (55, 58.3, 110.5, 233.1)) * env(len(tt), 0.01, 2.6, 2.0)
    s += bp(noise(d), 2000, 6000) * env(len(tt), 0.005, 0.8, 4) * 0.6
    save("sting", reverb(s, 2.0, 0.4), 0.75)


def low_drone():
    d = 12.0
    tt = t(d)
    s = sum(np.sin(2 * np.pi * f * tt + p) for f, p in [(36.7, 0), (55.0, 1), (73.4, 2), (77.8, 3)])
    s *= 0.6 + 0.4 * smooth_noise(len(tt), 0.4, 0, 1)
    s += lp(noise(d), 120) * 0.8
    save("drone_loop", loopify(s, 1.0), 0.6)


def body_drag_loop():
    d = 3.0
    s = lp(noise(d), 900) * (0.5 + 0.5 * smooth_noise(int(d * SR), 3, 0, 1)) + bp(noise(d), 1500, 4000) * 0.2
    save("drag_loop", loopify(s, 0.3), 0.5)


def battery_click():
    d = 0.25
    s = place(d, [(0.0, hp(noise(0.015), 2000) * np.exp(-np.arange(int(0.015 * SR)) / 35)),
                  (0.11, hp(noise(0.02), 1500) * np.exp(-np.arange(int(0.02 * SR)) / 40))])
    save("battery", s, 0.6)


def unlock():
    d = 0.6
    s = place(d, [(0.0, hp(noise(0.02), 2500) * np.exp(-np.arange(int(0.02 * SR)) / 50)),
                  (0.18, (np.sin(2 * np.pi * 2400 * t(0.15)) * 0.4 + hp(noise(0.15), 2500)) * np.exp(-np.arange(int(0.15 * SR)) / 300))])
    save("unlock", s, 0.6)


def locked():
    d = 0.5
    s = place(d, [(0.0, lp(noise(0.08), 1200) * np.exp(-np.arange(int(0.08 * SR)) / 300)),
                  (0.12, lp(noise(0.08), 1200) * np.exp(-np.arange(int(0.08 * SR)) / 300))])
    save("locked", s, 0.6)


def engine_fail():
    d = 3.2
    tt = t(d)
    rpm = np.interp(tt, [0, 0.8, 1.2, 1.6, 2.2, 3.2], [38, 30, 36, 20, 12, 0])
    ph = np.cumsum(rpm) / SR * 2 * np.pi
    s = (np.sin(ph) + 0.6 * np.sin(2 * ph) + 0.3 * np.sin(4 * ph)) * (rpm / 38)
    s = lp(s, 600) + lp(noise(d), 300) * (rpm / 38) * 0.4
    s += place(d, [(rng.uniform(0.6, 2.4), lp(noise(0.1), 500) * np.exp(-np.arange(int(0.1 * SR)) / 200) * 1.5) for _ in range(5)])
    save("engine_fail", s, 0.85)


def horn():
    d = 1.0
    tt = t(d)
    s = sum(np.sign(np.sin(2 * np.pi * f * tt)) for f in (370, 466))
    s = lp(s, 2500) * env(len(tt), 0.01, 1.0, 0.3)
    s[-int(0.05 * SR):] *= np.linspace(1, 0, int(0.05 * SR))
    save("horn", s, 0.6)


def barrier_motor():
    d = 5.0
    tt = t(d)
    s = np.sin(2 * np.pi * 60 * tt) * 0.4 + bp(noise(d), 100, 700) * 0.6 + np.sin(2 * np.pi * 180 * tt) * 0.15
    s *= np.minimum(1, np.minimum(tt / 0.3, (d - tt) / 0.5))
    s += place(d, [(d - 0.5, lp(noise(0.4), 900) * np.exp(-np.arange(int(0.4 * SR)) / 1500) * 2)])
    save("barrier_motor", reverb(s, 1.0, 0.3), 0.8)


def heartbeat_single():
    d = 0.8
    tt = t(d)
    s = np.sin(2 * np.pi * 50 * tt) * (np.exp(-((tt - 0.05) / 0.03) ** 2) + 0.7 * np.exp(-((tt - 0.3) / 0.035) ** 2))
    save("heartbeat", lp(s, 200), 0.8)


def main():
    os.makedirs(OUT, exist_ok=True)
    wind_loop(); leaves_loop(); crickets_loop(); tunnel_loop(); static_loop(); static_burst()
    squelch("squelch_on", True); squelch("squelch_off", False)
    station_pad(); station_talk(); tune_sweep()
    creature_breath_loop()
    creature_growl("growl1", 2.2, 62); creature_growl("growl2", 3.0, 48); creature_growl("shriek", 1.8, 210)
    for i in range(3): creature_click("click%d" % (i + 1))
    for i in range(4): whisper("whisper%d" % (i + 1), rng.uniform(1.6, 2.8))
    mimic("mimic_m1", 1.1, 125, 0.03); mimic("mimic_m2", 1.6, 112, 0.05)
    mimic("mimic_f1", 1.1, 225, 0.03); mimic("mimic_f2", 1.6, 205, 0.06); mimic("mimic_child", 1.3, 300, 0.04)
    knock("knock"); knock("knock_metal", True)
    for s in ("grass", "gravel", "wood", "concrete", "asphalt", "metal"):
        for i in range(4): footstep(s, i + 1)
    creak("creak1", 1.3, 45, 120); creak("creak2", 0.9, 70, 160)
    thud("door_close", 0.6, 80, 1400); thud("drop", 0.4, 120, 2500); thud("body_fall", 0.8, 55, 900)
    clank("clank"); ratchet_loop(); crank_loop(); sputter(); pour_loop(); spark(); breaker()
    owl(); howl(); flare_ignite(); flare_loop(); page(); pickup(); ui_click()
    house_creak("house_creak1"); house_creak("house_creak2"); metal_groan(); sting(); low_drone()
    body_drag_loop(); battery_click(); unlock(); locked(); engine_fail(); horn(); barrier_motor(); heartbeat_single()


if __name__ == "__main__":
    main()
