"""Music + ambience loops. Sources are CC0 (see docs/CREDITS.md); run with the Windows python (numpy)."""
import sys; from audiolib import *
M = OUT + r"\music"
rng = np.random.default_rng(20261222)

def soft(x, ceil=0.89):
    return np.tanh(x / ceil) * ceil

def stereo_music(src, name, rms_target, fade_s=3.0, q=2.5, start=0, dur=None):
    x = load(src, mono=False, start=start, dur=dur)
    # trim leading/trailing near-silence on the mono sum
    m = x.mean(axis=1); a = np.abs(m); idx = np.where(a > 10 ** (-48 / 20))[0]
    x = x[idx[0]: idx[-1]]
    x = loop_crossfade(x, fade_s)
    x = x * (10 ** ((rms_target - rms_db(x)) / 20))
    x = soft(x)
    x = fade(x, 4, 4)  # hard file boundary anti-click only
    save_ogg(M + "\\" + name, x, q=q)
    print(name, f"{len(x)/SR:.1f}s rms {rms_db(x):.1f} peak {peak_db(x):.1f}")

def mono_loop(src, name, win_s, rms_target, fade_s=2.0, q=2.0, pick='stationary', hp=None, lp=None, tile=False, wide=False):
    x = load(src)
    if tile:
        reps = int(np.ceil(win_s / (len(x) / SR)))
        y = np.tile(x, reps)
        y = loop_crossfade(y, fade_s) if False else y
        # blend each seam with a short equal-power crossfade
        parts = [x]
        for _ in range(reps - 1):
            f = int(0.25 * SR); t = np.linspace(0, 1, f)
            prev = parts[-1]
            seam = prev[-f:] * np.cos(t * np.pi / 2) + x[:f] * np.sin(t * np.pi / 2)
            parts[-1] = prev[:-f]; parts.append(np.concatenate([seam, x[f:]]))
        y = np.concatenate(parts)
    else:
        w = int(win_s * SR)
        if pick == 'stationary':
            s = stationary_window(x, win_s)
        else:  # birds: high-band rich, low-band poor
            best, s = -1e9, 0
            for i in range(0, len(x) - w, SR):
                seg = x[i:i + w:4]
                sc = 0
                hf = bandpass(seg, 2200, 7000, SR / 4); lf = lowpass(seg, 250, SR / 4)
                sc = rms_db(hf) - 0.6 * rms_db(lf)
                if sc > best: best, s = sc, i
            print(' birds window start', s / SR)
        y = x[s:s + w]
    if hp: y = highpass(y, hp)
    if lp: y = lowpass(y, lp)
    y = loop_crossfade(y, fade_s)
    y = y * (10 ** ((rms_target - rms_db(y)) / 20))
    y = soft(y)
    if wide: y = to_stereo_wide(y)
    save_ogg(M + "\\" + name, y, q=q)
    print(name, f"{len(y)/SR:.1f}s rms {rms_db(y):.1f} peak {peak_db(y):.1f}")

def add_wrapped(buf, sig, pos):
    n = len(buf); pos %= n
    e = min(n, pos + len(sig)); buf[pos:e] += sig[:e - pos]
    if pos + len(sig) > n: buf[:pos + len(sig) - n] += sig[e - pos:]

def synth_fire(name, secs=18.0, rms_target=-24.0):
    n = int(secs * SR)
    t = np.arange(n) / SR
    # low roar
    w = rng.standard_normal(n)
    roar = bandpass(w, 70, 650, order=3)
    mod = lowpass(rng.standard_normal(n), 1.2, order=2); mod = mod / (np.std(mod) + 1e-9)
    roar *= (1 + 0.35 * mod)
    roar = normalize_rms(roar, -34)
    buf = roar.copy()
    # crackles
    k = int(secs * 16)
    for _ in range(k):
        L = int(SR * rng.uniform(0.002, 0.012))
        c = rng.standard_normal(L) * np.exp(-np.arange(L) / (L * rng.uniform(0.25, 0.5)))
        c = bandpass(np.pad(c, (0, 64)), rng.uniform(1200, 3500), rng.uniform(5000, 9000), order=2)
        add_wrapped(buf, c * (10 ** (rng.normal(-22, 5) / 20)) * 6, int(rng.integers(0, n)))
    # pops / thumps
    for _ in range(int(secs * 0.55)):
        L = int(SR * rng.uniform(0.02, 0.05))
        tt = np.arange(L) / SR
        p = rng.standard_normal(L) * np.exp(-tt / 0.012)
        p = bandpass(np.pad(p, (0, 128)), 300, rng.uniform(1500, 3000), order=2)
        th = np.sin(2 * np.pi * rng.uniform(90, 160) * tt) * np.exp(-tt / 0.01)
        sig = np.pad(th, (0, len(p) - len(th)))[:len(p)] * 0.6 + p * 1.0
        add_wrapped(buf, sig * (10 ** (rng.normal(-17, 3) / 20)), int(rng.integers(0, n)))
    hiss = highpass(rng.standard_normal(n), 4500) * 10 ** (-47 / 20)
    buf += hiss
    buf = normalize_rms(buf, rms_target + 4, 60.0)
    buf = np.tanh(buf / 0.35) * 0.35   # gentle compression: keep crackle peaks, raise body
    buf = normalize_rms(buf, rms_target, -2.0)
    save_ogg(M + "\\" + name, buf, q=2.0)
    print(name, f"{secs}s rms {rms_db(buf):.1f} peak {peak_db(buf):.1f}")

def synth_tension(name, bpm=75, beats=24, rms_target=-24.0):
    beat = 60.0 / bpm; secs = beat * beats; n = int(round(secs * SR)); secs = n / SR
    t = np.arange(n) / SR
    buf = np.zeros(n)
    def thump(amp, f0=95, f1=42, dec=0.16, L=0.5):
        m = int(L * SR); tt = np.arange(m) / SR
        ph = 2 * np.pi * (f1 * tt + (f0 - f1) * 0.045 * (1 - np.exp(-tt / 0.045)))
        return np.sin(ph) * np.exp(-tt / dec) * amp
    for b in range(beats):
        add_wrapped(buf, thump(1.0), int(b * beat * SR))
        if b % 2 == 0:
            add_wrapped(buf, thump(0.55, 80, 38, 0.13), int((b * beat + 0.30) * SR))
    # drone: A1 + E2 + A2, integer cycles in loop
    def cyc(f):  # snap to integer cycles
        return round(f * secs) / secs
    drone = (np.sin(2 * np.pi * cyc(55) * t) + 0.6 * np.sin(2 * np.pi * cyc(82.5) * t + 0.4)
             + 0.35 * np.sin(2 * np.pi * cyc(110) * t + 1.1) + 0.2 * np.sin(2 * np.pi * cyc(164.9) * t))
    trem = 0.7 + 0.3 * np.sin(2 * np.pi * cyc(0.25) * t)
    buf += drone * trem * 0.28
    # tremolo "strings" (band noise, fast tremolo)
    s = bandpass(rng.standard_normal(n), 1400, 3200, order=3)
    s = s / (np.std(s) + 1e-9) * 0.05 * (0.5 + 0.5 * np.sin(2 * np.pi * cyc(6.0) * t)) ** 1.5
    buf += s
    buf = soft(normalize_rms(buf, rms_target, -2.0))
    save_ogg(M + "\\" + name, buf, q=2.0)
    print(name, f"{secs:.1f}s rms {rms_db(buf):.1f} peak {peak_db(buf):.1f}")

if __name__ == '__main__':
    which = sys.argv[1:] or ['music', 'amb']
    if 'music' in which:
        stereo_music(DL + r"\oga_music_candidates\etirwer.ogg", "build_guitar.ogg", -19.0, 3.0)
        stereo_music(DL + r"\oga_music_candidates\old_west_style.ogg", "build_oldwest.ogg", -19.5, 2.5)
        stereo_music(DL + r"\oga_music_candidates\spaghetti_western.ogg", "win_trumpet.ogg", -18.0, 2.5)
    if 'amb' in which:
        F = DL + r"\freesound_cc0_previews"
        mono_loop(F + r"\402710.mp3", "amb_wind_low.ogg", 36, -29.5, 2.5, wide=True)
        mono_loop(F + r"\848732.mp3", "amb_wind_high.ogg", 34, -28.5, 2.5, hp=140, wide=True)
        mono_loop(F + r"\528081.mp3", "amb_night.ogg", 40, -30.0, 2.5, lp=14000)
        mono_loop(F + r"\649866.mp3", "amb_birds.ogg", 40, -31.0, 2.5, pick='birds', hp=200)
        mono_loop(DL + r"\water-splash-slime-sfx\loop_rain.ogg", "amb_rain.ogg", 34, -27.0, 2.0, tile=True)
        mono_loop(DL + r"\water-splash-slime-sfx\loop_water_02.ogg", "amb_stream.ogg", 28, -29.0, 2.0, tile=True)
        synth_fire("amb_fire.ogg")
        synth_tension("amb_tension.ogg")
