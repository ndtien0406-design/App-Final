"""Recompress Xuong Cau music/ambience loops (see docs/performance-assets.md).

Needs: numpy, an ffmpeg with libvorbis ($FFMPEG), $OUTDIR (output root), and the
sources + helper scripts of assets_dl/tools (audiolib.py, build_music.py).
"""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import numpy as np
import audiolib
from audiolib import *
import build_music as bm

M = OUT + "\\music"
Q_MUSIC = 1.5   # tonal music (was 2.0 - 2.5)
Q_AMB = 1.0     # noise-like ambience beds (was 2.0 - 2.5)
_orig = audiolib.save_ogg


def save(path, x, sr=SR, q=3.0):
    n = os.path.basename(path)
    x = np.asarray(x, dtype=np.float32)
    if n == 'build_oldwest.ogg' and x.ndim == 2:
        x = x.mean(axis=1)  # side/mid = -23.5 dB: near-mono source, keep it mono
    qq = Q_MUSIC if n.startswith(('build_', 'menu_', 'play_', 'win_')) else Q_AMB
    _orig(path, x, sr, qq)


bm.save_ogg = save
O = DL + r"\oga_music_candidates"
F = DL + r"\freesound_cc0_previews"
A = os.path.join(APP_ROOT, "assets", "music")   # shipped originals (backup copy is used when re-running)
if os.environ.get('SRC_MUSIC'):
    A = os.environ['SRC_MUSIC']

bm.stereo_music(O + r"\etirwer.ogg", "build_guitar.ogg", -19.0, 3.0)
bm.stereo_music(O + r"\old_west_style.ogg", "build_oldwest.ogg", -19.5, 2.5)
bm.stereo_music(O + r"\spaghetti_western.ogg", "win_trumpet.ogg", -18.0, 2.5)
bm.stereo_music(O + r"\desert_settlement.mp3", "menu_settlement.ogg", -19.4, 3.0, start=57.75, dur=138.0)
bm.mono_loop(F + r"\402710.mp3", "amb_wind_low.ogg", 36, -29.5, 2.5, wide=True)
bm.mono_loop(F + r"\848732.mp3", "amb_wind_high.ogg", 34, -28.5, 2.5, hp=140, wide=True)
bm.mono_loop(F + r"\528081.mp3", "amb_night.ogg", 40, -30.0, 2.5, lp=14000)
bm.mono_loop(F + r"\649866.mp3", "amb_birds.ogg", 40, -31.0, 2.5, pick='birds', hp=200)
bm.mono_loop(DL + r"\water-splash-slime-sfx\loop_rain.ogg", "amb_rain.ogg", 34, -27.0, 2.0, tile=True)
bm.mono_loop(DL + r"\water-splash-slime-sfx\loop_water_02.ogg", "amb_stream.ogg", 28, -29.0, 2.0, tile=True)
bm.synth_tension("amb_tension.ogg")

# Not reproducible from the scripts: re-encode the shipped file.
for name, mono, q in (("amb_desert.ogg", False, Q_AMB), ("amb_fire.ogg", True, Q_AMB),
                      ("play_wasteland.ogg", False, Q_MUSIC)):
    x = load(A + "\\" + name, mono=mono)
    _orig(M + "\\" + name, x, q=q)
    print(name, 're-encoded', len(x))
