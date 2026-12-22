"""Spectral / repetition profile of the ambience assets: band levels relative to the file's total,
low-frequency (<60 Hz) share, and the strongest envelope periodicity (repetition of the loop)."""
import sys, os, math
import numpy as np
from audiolib import load, APP_ROOT
FS = 44100
BANDS = [(20, 60), (60, 120), (120, 250), (250, 500), (500, 1000), (1000, 2000), (2000, 4000), (4000, 8000), (8000, 16000)]

def bands(x):
    X = np.abs(np.fft.rfft(x)) ** 2 / len(x) ** 2
    f = np.fft.rfftfreq(len(x), 1 / FS)
    tot = X[(f >= 20)].sum()
    return [10 * math.log10(X[(f >= lo) & (f < hi)].sum() / tot + 1e-12) for lo, hi in BANDS]

def period(x):
    hop = int(FS * 0.1)
    n = len(x) // hop
    env = np.sqrt(np.mean(x[:n * hop].reshape(n, hop) ** 2, axis=1))
    env = env - env.mean()
    if np.allclose(env, 0): return (0, 0)
    ac = np.correlate(env, env, 'full')[len(env) - 1:]
    ac = ac / ac[0]
    lo, hi = int(2 / 0.1), min(len(ac) - 1, int(20 / 0.1))
    k = lo + int(np.argmax(ac[lo:hi]))
    return (k * 0.1, float(ac[k]))

def rms(x): return 20 * math.log10(math.sqrt(float(np.mean(x * x))) + 1e-9)

if __name__ == '__main__':
    root = str(APP_ROOT / 'assets')
    print('file | dur | rms | ' + ' | '.join(f'{lo}-{hi}' for lo, hi in BANDS) + ' | env period (s, corr)')
    for p in sys.argv[1:]:
        x = load(os.path.join(root, p), sr=FS)
        b = bands(x)
        per = period(x) if len(x) > FS * 8 else (0, 0)
        print(f"{p} | {len(x)/FS:.1f} | {rms(x):.1f} | " + ' | '.join(f'{v:.0f}' for v in b) + f" | {per[0]:.1f} {per[1]:.2f}")
