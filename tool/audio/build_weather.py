"""Rework of the weather ambience (2026-12-22, "rain/storm too chaotic").

Rebuilds from the same CC0 sources (see docs/AUDIO-CREDITS.md) with a clean frequency plan:
  amb_rain        light rain on rock/sand: de-repeated, band-limited 200 Hz-5.2 kHz + sparse droplets
  amb_rain_heavy  storm rain: fuller body 110 Hz-7 kHz, no droplets (new)
  amb_wind_high   canyon howl with baked slow gust swells (low band steady, upper band swells) 120 Hz-3.5 kHz
  amb_wind_low    distant steady wind, 70 Hz-2.8 kHz, slow swell
  amb_desert      bed: sub-bass (<80 Hz) removed
  amb_stream      water: de-repeated, 120 Hz-6 kHz
  amb_night       crickets: 450 Hz-12 kHz (no low rumble)
  thunder_1..6    synthesised, stereo with a left/right pan sweep, sub-bass trimmed (> 45 Hz), 3 distances

Run:  python tool/audio/build_weather.py [rain wind desert stream night thunder]
Needs numpy + ffmpeg (imageio-ffmpeg) and the raw sources in ../assets_dl.
"""
import sys, json, os
import numpy as np
from audiolib import *

M = OUT + "/music"
S = OUT + "/sfx"
rng = np.random.default_rng(20261223)


def soft(x, ceil=0.89):
    return np.tanh(x / ceil) * ceil


def at_rms(x, rms, peak=-2.0):
    """scale to rms (dBFS), soft-limit peaks."""
    y = x * 10 ** ((rms - rms_db(x)) / 20)
    ceil = 10 ** (peak / 20)
    for _ in range(3):
        if np.max(np.abs(y)) > ceil:
            y = np.tanh(y / ceil) * ceil
            y = y * 10 ** ((rms - rms_db(y)) / 20)
    return y * min(1.0, ceil / (np.max(np.abs(y)) + 1e-12))


def splice(x, total_s, seed, seg=(1.8, 3.4), xf=0.4):
    """Random-excerpt collage of a stochastic texture: no audible repetition period."""
    r = np.random.default_rng(seed)
    n = int(total_s * SR)
    f = int(xf * SR)
    out = np.zeros(0)
    w_in = np.sin(np.linspace(0, np.pi / 2, f)); w_out = np.cos(np.linspace(0, np.pi / 2, f))
    last = -1
    while len(out) < n + f:
        L = int(r.uniform(*seg) * SR)
        for _ in range(8):
            s = int(r.integers(0, len(x)))
            if abs(s - last) > SR: break
        last = s
        idx = (np.arange(L + f) + s) % len(x)
        piece = x[idx]
        if len(out) == 0:
            out = piece
        else:
            out[-f:] = out[-f:] * w_out + piece[:f] * w_in
            out = np.concatenate([out, piece[f:]])
    return out[:n]


def drops(n, seed, rate_hz=26, plop_hz=3.5):
    """Sparse raindrops: bright 'tick' on stone + soft water 'plop'. Stereo (n,2)."""
    r = np.random.default_rng(seed)
    out = np.zeros((n, 2))
    secs = n / SR
    def add(sig, pos, pan):
        e = min(n, pos + len(sig))
        out[pos:e, 0] += sig[:e - pos] * np.cos(pan * np.pi / 2)
        out[pos:e, 1] += sig[:e - pos] * np.sin(pan * np.pi / 2)
    for _ in range(int(secs * rate_hz)):
        L = int(SR * r.uniform(0.004, 0.012))
        t = np.arange(L) / SR
        f0 = r.uniform(1600, 4600)
        s = (np.sin(2 * np.pi * f0 * t) * 0.6 + r.standard_normal(L) * 0.4) * np.exp(-t / r.uniform(0.0012, 0.003))
        add(s * 10 ** (r.normal(-26, 5) / 20), int(r.integers(0, n - 800)), r.uniform(0, 1))
    for _ in range(int(secs * plop_hz)):
        L = int(SR * 0.05)
        t = np.arange(L) / SR
        f = 500 + 1100 * (1 - np.exp(-t / 0.012)) * r.uniform(0.7, 1.4)
        s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.016)
        add(s * 10 ** (r.normal(-27, 4) / 20), int(r.integers(0, n - 4000)), r.uniform(0, 1))
    return out


def stereo_from(fn):
    L, R = fn(0), fn(1)
    m = min(len(L), len(R))
    return np.stack([L[:m], R[:m]], axis=1)


def save_ogg_stereo_or_mono(name, x, q):
    save_ogg(f"{M}/{name}", x, q=q)
    print(f"{name:20s} {len(x)/SR:5.1f}s ch{1 if x.ndim==1 else x.shape[1]} rms {rms_db(x):6.1f} peak {peak_db(x):5.1f}")


def build_rain():
    src = load(DL + "/water-splash-slime-sfx/loop_rain.ogg", mono=False)  # (n,2)
    # light rain
    def light(ch):
        base = splice(src[:, ch], 28, 100 + ch)
        base = lowpass(highpass(base, 200, order=3), 4300, order=3)
        return base
    L = stereo_from(light)
    d = drops(len(L), 7)
    d = lowpass(highpass(d[:, 0], 700), 7000)[:, None] * 0 + d  # keep stereo drops as is
    d = np.stack([lowpass(highpass(d[:, c], 700), 7000) for c in range(2)], axis=1)
    L = L * 10 ** (-1 / 20) + d * 10 ** (-5.5 / 20) * (np.std(L) / (np.std(d) + 1e-9))
    L = np.stack([loop_crossfade(L[:, c], 1.5) for c in range(2)], axis=1)
    save_ogg_stereo_or_mono("amb_rain.ogg", at_rms(L, -24.5, -3), 0.8)

    # heavy rain: fuller, no droplets
    def heavy(ch):
        base = splice(src[:, 1 - ch], 28, 200 + ch, seg=(1.4, 2.8))
        body = bandpass(base, 350, 1100, order=2)
        base = lowpass(highpass(base, 110, order=3), 5600, order=3) + 0.35 * body
        return base
    H = stereo_from(heavy)
    H = np.stack([loop_crossfade(H[:, c], 1.5) for c in range(2)], axis=1)
    save_ogg_stereo_or_mono("amb_rain_heavy.ogg", at_rms(H, -23.5, -3), 0.8)


def periodic_env(n, cycles, phases, weights, floor=0.28, power=1.4):
    t = np.arange(n) / n
    e = np.zeros(n)
    for c, p, w in zip(cycles, phases, weights):
        e += w * (0.5 + 0.5 * np.sin(2 * np.pi * c * t + p))
    e = (e / sum(weights)) ** power
    e = (e - e.min()) / (e.max() - e.min() + 1e-12)
    return floor + (1 - floor) * e


def build_wind():
    F = DL + "/freesound_cc0_previews"
    x = load(F + "/848732.mp3")
    s = stationary_window(x, 38)
    y = x[s:s + int(38 * SR)]
    y = loop_crossfade(y, 2.5)
    y = highpass(y, 120, order=4)
    y = y - 0.5 * bandpass(y, 180, 420, order=2)     # thin the 'ooo' low-mid hump
    lowB = bandpass(y, 120, 700, order=3)
    upB = bandpass(y, 700, 3500, order=3)
    n = len(y)
    env = periodic_env(n, [3, 5], [0.4, 2.1], [0.7, 0.3])
    out = lowB * (0.40 + 0.60 * env) + upB * (env ** 2) * 1.6
    out = to_stereo_wide(at_rms(out, -24.5, -3), 13)
    save_ogg_stereo_or_mono("amb_wind_high.ogg", out, 1.0)

    x = load(F + "/402710.mp3")
    s = stationary_window(x, 36)
    y = loop_crossfade(x[s:s + int(36 * SR)], 2.5)
    y = lowpass(highpass(y, 70, order=4), 2800, order=3)
    env = periodic_env(len(y), [2], [1.0], [1.0], floor=0.6, power=1.0)
    out = to_stereo_wide(at_rms(y * env, -26.0, -3), 11)
    save_ogg_stereo_or_mono("amb_wind_low.ogg", out, 1.0)


def build_desert():
    # rebuilt from the shipped bed (the raw flac preview is not in assets_dl): remove the sub-bass rumble
    y = load(M + "/amb_desert.ogg", mono=False)
    y = np.stack([highpass(y[:, c], 80, order=4) for c in range(2)], axis=1)
    save_ogg_stereo_or_mono("amb_desert.ogg", at_rms(y, -26.5, -3), 1.2)


def build_stream():
    x = load(DL + "/water-splash-slime-sfx/loop_water_02.ogg", mono=False)
    L = stereo_from(lambda c: lowpass(highpass(splice(x[:, c], 30, 300 + c, seg=(1.2, 2.4), xf=0.3), 120, order=3), 6000, order=3))
    L = np.stack([loop_crossfade(L[:, c], 1.5) for c in range(2)], axis=1)
    save_ogg_stereo_or_mono("amb_stream.ogg", at_rms(L, -26.5, -3), 1.2)


def build_night():
    x = load(DL + "/freesound_cc0_previews/528081.mp3")
    s = stationary_window(x, 40)
    y = loop_crossfade(x[s:s + int(40 * SR)], 2.5)
    y = lowpass(highpass(y, 450, order=4), 12000, order=2)
    save_ogg_stereo_or_mono("amb_night.ogg", at_rms(y, -27.0, -3), 1.0)


def pan_gains(p):
    a = (p + 1) * np.pi / 4
    return np.cos(a), np.sin(a)


def thunder(kind, dur, seed, pan0, pan1):
    r = np.random.default_rng(seed)
    n = int(dur * SR)
    t = np.arange(n) / SR
    cfg = {  # lowpass for the rumble, rolls, tau scale, crack amount
        'close': (260, 7, 0.9, 1.0), 'close2': (230, 8, 1.0, 0.7), 'mid': (200, 9, 1.3, 0.25),
        'mid2': (180, 10, 1.5, 0.15), 'far': (130, 10, 1.9, 0.0), 'far2': (105, 8, 2.3, 0.0),
    }[kind]
    cut, k, tscale, crack_amt = cfg
    chans = []
    for c in range(2):
        w = r.standard_normal(n)
        brown = np.cumsum(w); brown = highpass(brown - brown.mean(), 55, order=4)
        rum = lowpass(brown, cut, order=3)
        mid = bandpass(r.standard_normal(n), 140, max(520, cut * 3.2), order=2) * 0.9
        chans.append(rum / (np.std(rum) + 1e-9) + 0.55 * mid / (np.std(mid) + 1e-9))
    env = np.zeros(n)
    times = np.sort(np.concatenate([[0.0], r.uniform(0.15, dur * 0.6, k)]))
    for j, ti in enumerate(times):
        amp = (1.0 if j == 0 else r.uniform(0.25, 0.8)) * (0.88 ** j)
        tau = r.uniform(0.5, 1.3) * tscale
        att = r.uniform(0.04, 0.12) * (1 + tscale)
        env += amp * np.clip((t - ti) / att, 0, 1) * np.exp(-np.maximum(t - ti, 0) / tau)
    roll = np.clip(1 + 0.4 * lowpass(r.standard_normal(n), 2.2, order=2) / 0.3, 0.35, 2)
    env = env * roll * np.exp(-t / (dur * 0.55)) ** 0.7
    sig = [ch * env for ch in chans]
    if crack_amt > 0:
        cl = int(0.5 * SR); ct = np.arange(cl) / SR
        cr = r.standard_normal(cl) * np.exp(-ct / 0.04)
        for _ in range(5):
            o = int(r.uniform(0.01, 0.18) * SR); L = int(r.uniform(0.02, 0.06) * SR)
            m = min(L, cl - o)
            cr[o:o + m] += r.standard_normal(m) * np.exp(-np.arange(m) / (SR * 0.018)) * 0.7
        cr = bandpass(cr, 300, 6000 if kind == 'close' else 3500, order=3)
        ref = np.max(np.abs(sig[0]))
        for c in range(2):
            sig[c] = sig[c] + np.pad(cr, (0, n - cl)) * crack_amt * ref * 1.0 * (1 if c == 0 else 0.85)
    sig = np.stack(sig, axis=1)
    pan = np.linspace(pan0, pan1, n)
    gl, gr = pan_gains(pan)
    sig[:, 0] *= gl * 1.35
    sig[:, 1] *= gr * 1.35
    sig = sig / (np.max(np.abs(sig)) + 1e-9)
    return np.tanh(sig * 1.5) / np.tanh(1.5)


def build_thunder():
    specs = [('close', 4.2, -0.65, 0.6), ('close2', 4.8, 0.6, -0.5), ('mid', 6.2, -0.45, 0.5),
             ('mid2', 7.6, 0.5, -0.35), ('far', 8.6, -0.25, 0.6), ('far2', 9.8, 0.35, -0.6)]
    made = {}
    for i, (kind, dur, p0, p1) in enumerate(specs, 1):
        x = thunder(kind, dur, 4100 + i, p0, p1)
        x = trim_silence(x[:, 0], -60) if False else x
        x = at_rms(x, -16.0, -1.5)
        x = fade(x, 2, 700)
        name = f"thunder_{i}.ogg"
        save_ogg(f"{S}/{name}", x, q=2.0)
        made[name] = int(round(len(x) / SR * 1000))
        print(f"{name:20s} {len(x)/SR:5.1f}s rms {rms_db(x):6.1f} peak {peak_db(x):5.1f}")
    mp = S + "/manifest.json"
    m = json.load(open(mp, encoding='utf8'))
    for k in [k for k in m['files'] if k.startswith('thunder_')]:
        del m['files'][k]
    for name, ms in made.items():
        m['files'][name] = {'ms': ms, 'group': 'amb'}
    json.dump(m, open(mp, 'w', encoding='utf8'), indent=1)


STEPS = dict(rain=build_rain, wind=build_wind, desert=build_desert, stream=build_stream, night=build_night, thunder=build_thunder)

if __name__ == '__main__':
    for k in (sys.argv[1:] or list(STEPS)):
        print('==', k)
        STEPS[k]()
