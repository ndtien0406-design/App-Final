"""Small DSP toolkit for building the Xuong Cau audio assets (numpy + ffmpeg only)."""
import subprocess, os, math, numpy as np
from pathlib import Path

def _ffmpeg():
    if os.environ.get('FFMPEG'): return os.environ['FFMPEG']
    try:
        import imageio_ffmpeg  # pip install imageio-ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return 'ffmpeg'

FF = _ffmpeg()
SR = 44100
APP_ROOT = Path(__file__).resolve().parents[2]
DL = os.environ.get("ASSETS_SOURCE", str(APP_ROOT.parent / "assets_dl"))
OUT = os.environ.get("OUTDIR", str(APP_ROOT / "assets"))


def load(path, sr=SR, mono=True, start=None, dur=None):
    cmd = [FF, '-v', 'error']
    if start is not None: cmd += ['-ss', str(start)]
    if dur is not None: cmd += ['-t', str(dur)]
    cmd += ['-i', path, '-vn', '-ac', '1' if mono else '2', '-ar', str(sr), '-f', 'f32le', '-']
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    x = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    return x if mono else x.reshape(-1, 2)


def save_ogg(path, x, sr=SR, q=3.0):
    x = np.asarray(x, dtype=np.float32)
    ch = 1 if x.ndim == 1 else x.shape[1]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    subprocess.run([FF, '-v', 'error', '-y', '-f', 'f32le', '-ar', str(sr), '-ac', str(ch), '-i', '-',
                    '-c:a', 'libvorbis', '-q:a', str(q), path], input=x.tobytes(), check=True)


def save_wav(path, x, sr=SR):
    x = np.asarray(np.clip(x, -1, 1) * 32767, dtype='<i2')
    import wave
    with wave.open(path, 'wb') as w:
        w.setnchannels(1 if x.ndim == 1 else x.shape[1]); w.setsampwidth(2); w.setframerate(sr)
        w.writeframes(x.tobytes())


def rms_db(x):
    x = np.asarray(x)
    r = math.sqrt(float(np.mean(np.square(x)))) + 1e-12
    return 20 * math.log10(r)


def peak_db(x):
    return 20 * math.log10(float(np.max(np.abs(x))) + 1e-12)


def normalize_peak(x, db=-1.5):
    p = float(np.max(np.abs(x))) + 1e-12
    return x * (10 ** (db / 20) / p)


def normalize_rms(x, db, peak_db_max=-1.0):
    g = 10 ** ((db - rms_db(x)) / 20)
    y = x * g
    p = peak_db(y)
    if p > peak_db_max:
        y = y * 10 ** ((peak_db_max - p) / 20)
    return y


def fade(x, in_ms=3, out_ms=30, sr=SR):
    x = x.copy()
    a = int(sr * in_ms / 1000); b = int(sr * out_ms / 1000)
    if a > 0: x[:a] *= np.linspace(0, 1, a) if x.ndim == 1 else np.linspace(0, 1, a)[:, None]
    if b > 0: x[-b:] *= np.linspace(1, 0, b) if x.ndim == 1 else np.linspace(1, 0, b)[:, None]
    return x


def fft_filter(x, lo=None, hi=None, sr=SR, order=4):
    """Zero-phase Butterworth-shaped magnitude filter (works circularly -> loops stay seamless)."""
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / sr)
    m = np.ones_like(f)
    if hi is not None:
        m *= 1 / np.sqrt(1 + (f / hi) ** (2 * order))
    if lo is not None:
        ff = np.maximum(f, 1e-6)
        m *= 1 / np.sqrt(1 + (lo / ff) ** (2 * order))
    return np.fft.irfft(X * m, n)


def lowpass(x, hz, sr=SR, order=4): return fft_filter(x, None, hz, sr, order)
def highpass(x, hz, sr=SR, order=4): return fft_filter(x, hz, None, sr, order)
def bandpass(x, lo, hi, sr=SR, order=4): return fft_filter(x, lo, hi, sr, order)


def rate(x, r):
    """playback-rate change (pitch + speed), linear interpolation; r>1 = higher/faster."""
    n = len(x)
    m = max(1, int(n / r))
    idx = np.arange(m) * r
    i0 = np.minimum(idx.astype(int), n - 1)
    i1 = np.minimum(i0 + 1, n - 1)
    fr = idx - i0
    return x[i0] * (1 - fr) + x[i1] * fr


def trim_silence(x, thr_db=-50, pad_ms=5, sr=SR):
    a = np.abs(x)
    th = 10 ** (thr_db / 20)
    idx = np.where(a > th)[0]
    if len(idx) == 0: return x
    p = int(sr * pad_ms / 1000)
    return x[max(0, idx[0] - p): idx[-1] + p]


def mix(parts, n=None):
    """parts: list of (signal, offset_ms, gain)."""
    n = n or max(int(SR * off / 1000) + len(s) for s, off, g in parts)
    out = np.zeros(n)
    for s, off, g in parts:
        o = int(SR * off / 1000)
        e = min(n, o + len(s))
        if e > o: out[o:e] += s[:e - o] * g
    return out


def loop_crossfade(x, fade_s, sr=SR):
    """Make x loop seamlessly: blend its tail into its head (equal power), drop the tail."""
    f = int(fade_s * sr)
    n = len(x)
    assert n > 3 * f
    t = np.linspace(0, 1, f)
    wi = np.sin(t * math.pi / 2); wo = np.cos(t * math.pi / 2)
    if x.ndim == 2: wi = wi[:, None]; wo = wo[:, None]
    head = x[:f] * wi + x[n - f:] * wo
    return np.concatenate([head, x[f:n - f]]) if x.ndim == 1 else np.concatenate([head, x[f:n - f]], axis=0)


def stationary_window(x, win_s, sr=SR, hop_s=1.0):
    """start sample of the most stationary window (lowest level variation, no big peaks)."""
    hop = int(hop_s * sr)
    seg = [rms_db(x[i:i + hop]) for i in range(0, len(x) - hop, hop)]
    w = int(win_s / hop_s)
    best, bi = 1e9, 0
    for i in range(0, max(1, len(seg) - w)):
        s = seg[i:i + w]
        score = np.std(s) + 0.4 * (max(s) - np.mean(s))
        if score < best: best, bi = score, i
    return bi * hop


def to_stereo_wide(m, delay_ms=11):
    d = int(SR * delay_ms / 1000)
    r = np.concatenate([np.zeros(d), m[:len(m) - d]])
    return np.stack([m, r], axis=1)


def envelope(x, win_ms=20, sr=SR):
    w = max(1, int(sr * win_ms / 1000))
    return np.sqrt(np.convolve(x * x, np.ones(w) / w, mode='same'))
