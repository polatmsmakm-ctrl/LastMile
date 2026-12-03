#!/usr/bin/env python3
"""Tileable PBR textures for the building surfaces (FFT-filtered noise is periodic, so every map tiles).
Writes RawAssets/Textures/T_<Name>_D.png (colour), _N.png (normal), _R.png (roughness)."""
import numpy as np, os
from PIL import Image
S = 512
OUT = os.path.join(os.path.dirname(__file__), "..", "RawAssets", "Textures")
rng = np.random.default_rng(11)

def fnoise(freq_lo, freq_hi, seed=None, aniso=(1.0, 1.0)):
    r = np.random.default_rng(seed) if seed is not None else rng
    w = r.standard_normal((S, S))
    F = np.fft.fft2(w)
    fy = np.fft.fftfreq(S)[:, None] * S * aniso[1]
    fx = np.fft.fftfreq(S)[None, :] * S * aniso[0]
    f = np.sqrt(fx ** 2 + fy ** 2)
    band = ((f >= freq_lo) & (f <= freq_hi)).astype(float) / np.maximum(f, 1.0)
    out = np.real(np.fft.ifft2(F * band))
    out -= out.min(); out /= out.max() + 1e-9
    return out

def fbm(seed, lo=2, hi=90, aniso=(1.0, 1.0)):
    return fnoise(lo, hi, seed, aniso)

def normal_from(h, strength=4.0):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.dstack([-dx, -dy, np.ones_like(h)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return ((n * 0.5 + 0.5) * 255).astype(np.uint8)

def save(name, col, h, rough, nstr=4.0):
    col = np.clip(col, 0, 1)
    Image.fromarray((col * 255).astype(np.uint8)).save(os.path.join(OUT, f"T_{name}_D.png"))
    Image.fromarray(normal_from(h, nstr)).save(os.path.join(OUT, f"T_{name}_N.png"))
    Image.fromarray((np.clip(rough, 0, 1) * 255).astype(np.uint8)).save(os.path.join(OUT, f"T_{name}_R.png"))

def lerp(a, b, t): return a + (b - a) * t[..., None]
def C(*v): return np.array(v, dtype=float)
yy, xx = np.mgrid[0:S, 0:S] / S

# concrete: blotchy grey, pores, faint stains
n1 = fbm(1, 2, 40); n2 = fbm(2, 60, 250); stain = fbm(3, 1, 8)
h = n1 * 0.6 + n2 * 0.4
col = lerp(C(0.26, 0.255, 0.245), C(0.46, 0.45, 0.42), n1 * 0.7 + n2 * 0.3) * (1 - 0.25 * (stain > 0.65)[..., None] * (stain - 0.65)[..., None] * 3)
save("Concrete", col, h, 0.82 + 0.15 * n2)
# plaster (walls, ceilings): smooth, slightly mottled, cracks
cr = fbm(4, 20, 60); crack = np.exp(-((cr - 0.5) / 0.006) ** 2)
h = fbm(5, 4, 120) * 0.5 - crack * 0.6
col = lerp(C(0.5, 0.48, 0.42), C(0.66, 0.63, 0.56), fbm(6, 2, 30)) * (1 - 0.5 * crack)[..., None]
save("Plaster", col, h, 0.88 + 0 * h, 3.0)
# wallpaper: vertical damask stripes, faded, water stains, peeling
stripe = (np.sin(xx * np.pi * 2 * 8) * 0.5 + 0.5)
motif = (np.sin(xx * np.pi * 2 * 8) * np.sin(yy * np.pi * 2 * 12) > 0.55).astype(float)
age = fbm(7, 1, 10); peel = (fbm(8, 3, 20) > 0.78).astype(float)
base = lerp(C(0.33, 0.29, 0.22), C(0.46, 0.4, 0.3), stripe * 0.5 + motif * 0.4)
base = lerp(base, C(0.25, 0.2, 0.14), np.clip((age - 0.6) * 2.5, 0, 1))
base = lerp(base, C(0.5, 0.47, 0.42), peel)
save("Wallpaper", base, motif * 0.2 + peel * 0.5 + fbm(9, 40, 200) * 0.2, 0.85 + 0 * age, 2.0)
motif2 = ((np.sin(xx * np.pi * 2 * 16 + np.sin(yy * np.pi * 2 * 6) * 1.5)) > 0.7).astype(float)
base2 = lerp(C(0.2, 0.24, 0.22), C(0.32, 0.36, 0.31), motif2 * 0.6 + stripe * 0.2)
base2 = lerp(base2, C(0.14, 0.13, 0.1), np.clip((age - 0.55) * 2.0, 0, 1))
save("Wallpaper2", base2, motif2 * 0.2 + fbm(10, 40, 200) * 0.2, 0.86 + 0 * age, 2.0)
# wood planks (floor): 8 planks across, grain along y
planks = np.floor(xx * 8); off = (np.sin(planks * 12.9898) * 43758.5453) % 1.0
grain = fbm(11, 3, 120, aniso=(8.0, 0.4))
seam = np.exp(-((xx * 8 - np.round(xx * 8)) / 0.03) ** 2)
endj = np.exp(-(((yy + off[..., ] if False else yy) * 2 + off) % 1.0 - 0.0) ** 2 / 0.0004)
tone = 0.75 + 0.5 * ((np.sin(planks * 7.3) * 0.5 + 0.5))
col = lerp(C(0.13, 0.08, 0.045), C(0.3, 0.2, 0.12), grain * 0.8) * tone[..., None] * (1 - 0.6 * seam)[..., None]
save("WoodFloor", col, grain * 0.4 - seam * 0.8, 0.62 + 0.2 * grain, 4.0)
# old siding (exterior): horizontal boards, weathered grey-brown
boards = (yy * 10) % 1.0; bseam = np.exp(-((boards - 0.0) / 0.04) ** 2) + np.exp(-((boards - 1.0) / 0.04) ** 2)
g2 = fbm(12, 3, 140, aniso=(0.4, 8.0))
col = lerp(C(0.16, 0.14, 0.12), C(0.34, 0.31, 0.27), g2) * (1 - 0.55 * bseam)[..., None] * (1 - 0.12 * boards)[..., None]
save("Siding", col, g2 * 0.4 - bseam * 0.9 + boards * 0.15, 0.9 + 0 * g2, 4.0)
# tiles: 8x8 square ceramic with grout and dirt
gx = (xx * 8) % 1.0; gy = (yy * 8) % 1.0
grout = np.clip(np.minimum(np.minimum(gx, 1 - gx), np.minimum(gy, 1 - gy)) / 0.04, 0, 1)
dirt = fbm(13, 2, 30)
col = lerp(C(0.22, 0.21, 0.19), C(0.62, 0.64, 0.6) * (0.9 + 0.1 * fbm(14, 30, 120))[..., None], grout)
col = lerp(col, C(0.3, 0.27, 0.2), np.clip(dirt - 0.6, 0, 1) * 1.5)
save("Tiles", col, grout * 0.6, 0.25 + (1 - grout) * 0.6, 3.0)
# metal: brushed steel with grime
br = fbm(15, 20, 250, aniso=(0.1, 6.0)); grime = fbm(16, 2, 25)
col = lerp(C(0.38, 0.39, 0.4), C(0.55, 0.56, 0.57), br) * (1 - 0.4 * np.clip(grime - 0.55, 0, 1) * 2)[..., None]
save("Metal", col, br * 0.2, 0.35 + 0.3 * grime, 2.0)
# rust
r1 = fbm(17, 2, 60); r2 = fbm(18, 60, 250)
col = lerp(C(0.22, 0.1, 0.05), C(0.5, 0.27, 0.12), r1 * 0.7 + r2 * 0.3)
col = lerp(col, C(0.3, 0.3, 0.3), np.clip((fbm(19, 3, 20) - 0.7) * 3, 0, 1))
save("Rust", col, r1 * 0.5 + r2 * 0.5, 0.75 + 0.2 * r2, 6.0)
# roof shingles
rows = (yy * 14) % 1.0; shift = np.floor(yy * 14) % 2 * 0.5
cols_ = ((xx * 10 + shift) % 1.0)
edge = np.clip(rows / 0.1, 0, 1) * np.clip(np.minimum(cols_, 1 - cols_) / 0.03, 0, 1)
col = lerp(C(0.05, 0.05, 0.05), C(0.17, 0.15, 0.14) * (0.8 + 0.4 * fbm(20, 10, 60))[..., None], edge)
save("Roof", col, rows * 0.6 + edge * 0.3, 0.85 + 0 * rows, 5.0)
# fabric (sofa, curtains)
weave = (np.sin(xx * np.pi * 2 * 120) * np.sin(yy * np.pi * 2 * 120)) * 0.5 + 0.5
col = lerp(C(0.16, 0.12, 0.1), C(0.3, 0.22, 0.18), fbm(21, 2, 20)) * (0.85 + 0.15 * weave)[..., None]
save("Fabric", col, weave * 0.3, 0.95 + 0 * weave, 2.0)
# mattress / bedding: stained striped ticking
st = (np.sin(xx * np.pi * 2 * 20) > 0.6).astype(float)
col = lerp(C(0.62, 0.6, 0.52), C(0.42, 0.45, 0.5), st * 0.5)
col = lerp(col, C(0.35, 0.28, 0.18), np.clip((fbm(22, 2, 12) - 0.6) * 3, 0, 1))
save("Mattress", col, st * 0.15 + fbm(23, 40, 200) * 0.1, 0.92 + 0 * st, 2.0)
# asphalt (road): aggregate, patches, cracks
a1 = fbm(24, 80, 250); a2 = fbm(25, 2, 20); ck = fbm(26, 8, 40); crack = np.exp(-((ck - 0.5) / 0.004) ** 2)
col = lerp(C(0.035, 0.035, 0.037), C(0.1, 0.1, 0.1), a1 * 0.7 + a2 * 0.3) * (1 - 0.6 * crack)[..., None]
save("Asphalt", col, a1 * 0.5 - crack * 0.7, 0.78 + 0.15 * a1, 5.0)
# rug (living room): faded pattern with border
bx = np.minimum(np.minimum(xx, 1 - xx), np.minimum(yy, 1 - yy))
pat = (np.sin(xx * 40) * np.sin(yy * 40) > 0.3).astype(float)
col = lerp(C(0.28, 0.08, 0.06), C(0.4, 0.3, 0.16), pat * 0.6)
col = lerp(C(0.15, 0.1, 0.06), col, (bx > 0.08).astype(float))
col *= (0.75 + 0.35 * fbm(27, 2, 25))[..., None]
save("Rug", col, pat * 0.2, 0.97 + 0 * pat, 2.0)
print("textures written to", OUT)
