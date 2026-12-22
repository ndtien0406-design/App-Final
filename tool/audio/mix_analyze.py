"""Offline loudness / layering analysis of the audio mixer.

  flutter test test/audio_mix_probe_test.dart  (with XC_AUDIO_PROBE=build/mix.json)
  python tool/audio/mix_analyze.py build/mix.json [label]

For every weather x context in the probe JSON it renders the audible looping
layers at the exact player volumes the Dart mixer chose, and prints: layer
count, un-gated BS.1770 loudness (LUFS, K-weighted in the frequency domain),
RMS, sample peak, how many ambience layers crowd the same 1/3-octave band, and
how far the vehicle loops sit above the bed (run context).
"""
import sys, json, os, math
import numpy as np
from audiolib import load, SR, APP_ROOT

ASSETS = str(APP_ROOT / "assets")
FS = 48000
SECONDS = 40
BANDS = [(60, 120), (120, 250), (250, 500), (500, 1000), (1000, 2000), (2000, 4000), (4000, 8000), (8000, 16000)]


def kweight_mag(n, fs=FS):
    f = np.fft.rfftfreq(n, 1 / fs)
    w = 2 * np.pi * f / fs
    z = np.exp(-1j * w)
    # BS.1770 stage 1 (shelf) and stage 2 (RLB) at 48 kHz
    b1 = [1.53512485958697, -2.69169618940638, 1.19839281085285]
    a1 = [1.0, -1.69065929318241, 0.73248077421585]
    b2 = [1.0, -2.0, 1.0]
    a2 = [1.0, -1.99004745483398, 0.99007225036621]
    h1 = (b1[0] + b1[1] * z + b1[2] * z ** 2) / (a1[0] + a1[1] * z + a1[2] * z ** 2)
    h2 = (b2[0] + b2[1] * z + b2[2] * z ** 2) / (a2[0] + a2[1] * z + a2[2] * z ** 2)
    return np.abs(h1 * h2)


_KW = {}


def lufs(x):
    n = x.shape[0]
    if n not in _KW: _KW[n] = kweight_mag(n)
    ms = 0.0
    for c in range(x.shape[1]):
        X = np.fft.rfft(x[:, c]) * _KW[n]
        y = np.fft.irfft(X, n)
        ms += float(np.mean(y * y))
    return -0.691 + 10 * math.log10(ms + 1e-12)


def db(v): return 20 * math.log10(max(v, 1e-9))


_cache = {}


def asset(path):
    p = os.path.join(ASSETS, path)
    if p not in _cache:
        x = load(p, sr=FS, mono=False)
        _cache[p] = x
    return _cache[p]


def tile(x, n, offset=0):
    reps = int(np.ceil((n + offset) / len(x)))
    return np.tile(x, (reps, 1))[offset:offset + n]


def kind(path):
    b = os.path.basename(path)
    if b.startswith('eng_') or b.startswith('roll_') or b.startswith('piston'): return 'sfx'
    if b == 'amb_tension.ogg': return 'music'
    if b.startswith('amb_'): return 'amb'
    return 'music'


def band_db(x):
    mono = x.mean(axis=1)
    X = np.abs(np.fft.rfft(mono)) ** 2 / len(mono) ** 2
    f = np.fft.rfftfreq(len(mono), 1 / FS)
    return [10 * math.log10(X[(f >= lo) & (f < hi)].sum() * 2 + 1e-18) for lo, hi in BANDS]


def analyse(loops, shots=None):
    n = FS * SECONDS
    layers = []
    for i, l in enumerate(loops):
        x = asset(l['asset']) * l['vol']
        layers.append({'name': os.path.basename(l['asset']).rsplit('.', 1)[0], 'kind': kind(l['asset']),
                       'vol': l['vol'], 'x': tile(x, n, offset=int(FS * 1.37 * i))})
    def total(sel):
        s = [l['x'] for l in layers if sel(l)]
        return np.sum(s, axis=0) if s else np.zeros((n, 2))
    mix = total(lambda l: True)
    res = {
        'lufs': lufs(mix), 'rms': db(math.sqrt(float(np.mean(mix * mix)))), 'peak': db(float(np.max(np.abs(mix)))),
        'lufs_amb': lufs(total(lambda l: l['kind'] == 'amb')),
        'lufs_music': lufs(total(lambda l: l['kind'] == 'music')),
        'lufs_sfx': lufs(total(lambda l: l['kind'] == 'sfx')),
        'n_amb': sum(1 for l in layers if l['kind'] == 'amb'),
        'n_music': sum(1 for l in layers if l['kind'] == 'music'),
        'n_loops': len(layers),
    }
    # spectral crowding among ambience layers (how many within 8 dB of the loudest in each band)
    amb = [l for l in layers if l['kind'] == 'amb']
    crowd, wsum = 0.0, 0.0
    if amb:
        bd = np.array([band_db(l['x']) for l in amb])
        for b in range(len(BANDS)):
            top = bd[:, b].max()
            cnt = int(np.sum(bd[:, b] > top - 8))
            w = 10 ** (top / 10)
            crowd += cnt * w; wsum += w
        res['crowd'] = crowd / max(wsum, 1e-18)
    else:
        res['crowd'] = 0.0
    # vehicle loops vs the bed (100-1000 Hz)
    sfx = total(lambda l: l['kind'] == 'sfx')
    bed = total(lambda l: l['kind'] != 'sfx')
    if np.any(sfx):
        def mid(x):
            m = x.mean(axis=1); X = np.abs(np.fft.rfft(m)) ** 2 / len(m) ** 2; f = np.fft.rfftfreq(len(m), 1 / FS)
            return 10 * math.log10(X[(f >= 100) & (f < 1000)].sum() * 2 + 1e-18)
        res['veh_vs_bed'] = mid(sfx) - mid(bed)
    res['layers'] = [(l['name'], round(l['vol'], 3), round(lufs(l['x']), 1)) for l in layers]
    return res


def main():
    path = sys.argv[1]
    label = sys.argv[2] if len(sys.argv) > 2 else os.path.basename(path)
    data = json.load(open(path, encoding='utf8'))
    print(f"### {label}\n")
    print("| scenario | loops | amb | music | LUFS total | amb | music | sfx | peak dBFS | crowd | veh-bed dB |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
    detail = []
    for k, v in data.items():
        r = analyse(v['loops'], v.get('shots'))
        print(f"| {k} | {r['n_loops']} | {r['n_amb']} | {r['n_music']} | {r['lufs']:.1f} | {r['lufs_amb']:.1f} | {r['lufs_music']:.1f} | "
              f"{r['lufs_sfx']:.1f} | {r['peak']:.1f} | {r['crowd']:.1f} | {r.get('veh_vs_bed', float('nan')):.1f} |")
        detail.append((k, r['layers']))
    print("\nlayers (name, player volume, LUFS of the layer alone):")
    for k, l in detail:
        print(f"- {k}: " + ", ".join(f"{n} {v} ({d})" for n, v, d in l))


if __name__ == '__main__':
    main()
