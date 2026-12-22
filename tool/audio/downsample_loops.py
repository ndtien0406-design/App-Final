"""Halve the sample rate of band-limited loop WAVs (circular FFT decimation keeps loops seamless)."""
import sys, wave, os
import numpy as np

src, dst = sys.argv[1], sys.argv[2]
names = sys.argv[3:]
for n in names:
    w = wave.open(os.path.join(src, n))
    sr, nf = w.getframerate(), w.getnframes()
    x = np.frombuffer(w.readframes(nf), dtype='<i2').astype(np.float64) / 32768
    w.close()
    n2 = nf // 2
    X = np.fft.rfft(x)
    k = n2 // 2 + 1
    Y = X[:k].copy() * (n2 / nf)
    # cosine roll-off over the top 12% of the new band (avoid ringing at the new Nyquist)
    r = int(k * 0.12)
    Y[k - r:] *= 0.5 * (1 + np.cos(np.linspace(0, np.pi, r)))
    y = np.fft.irfft(Y, n2)
    pk = np.max(np.abs(y))
    if pk > 0.999:
        y *= 0.999 / pk
    out = np.asarray(np.round(y * 32767), dtype='<i2')
    with wave.open(os.path.join(dst, n), 'wb') as o:
        o.setnchannels(1); o.setsampwidth(2); o.setframerate(sr // 2)
        o.writeframes(out.tobytes())
    rms0 = 10 * np.log10(np.mean(x * x)); rms1 = 10 * np.log10(np.mean((out / 32768.0) ** 2))
    print(n, nf, '->', n2, f'rms {rms0:.2f} -> {rms1:.2f} dB, seam jump {abs(out[0] - out[-1]) / 32768:.4f}')
