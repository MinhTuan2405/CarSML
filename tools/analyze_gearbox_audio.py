#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy==2.2.6", "scipy==1.15.3", "matplotlib==3.10.3"]
# ///
"""Kiểm bản thu của game/audio/gearbox_audio_test.tscn: mỗi sự kiện của lõi có tiếng của nó, đúng lúc, nghe được trong bản trộn.
Dùng: analyze_gearbox_audio.py <thư mục>; thoát 1 nếu FAIL.

Với mỗi sự kiện, đo năng lượng trong dải tần của tiếng đó ngay trước và ngay sau sự kiện: ở bus hộp số (chỉ có tiếng này) và ở bản
trộn cuối (có cả tiếng máy)."""

import csv
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfiltfilt, spectrogram

folder = Path(sys.argv[1])
rows = [(float(r["t"]), r["event"]) for r in csv.DictReader((folder / "events.csv").open())]
wav = {}
for bus in ("master", "engine", "gearbox"):
    rate, x = wavfile.read(folder / f"{bus}.wav")
    wav[bus] = x.astype(float).reshape(len(x), -1).mean(axis=1) / 32768
end = rows.pop()[0]
# Driver Dummy trộn lệch đồng hồ thật một chút, như trong analyze_car_audio.py.
clock = len(wav["master"]) / rate / end
assert 0.95 < clock < 1.02, f"bản thu dài {clock:.3f} lần kịch bản"
events = [(t * clock, name) for t, name in rows]
failures = 0
DRIFT = 0.15

# Tiếng -> (dải tần Hz, độ dài s, bus có riêng tiếng đó, mức tăng tối thiểu trong bản trộn dB)
SOUND = {
    "gear": ((900, 4000), 0.16, "gearbox", 6),
    "neutral": ((900, 4000), 0.06, "gearbox", 6),
    "select": ((1200, 5000), 0.08, "gearbox", 6),
    "grind": ((1500, 5000), 0.45, "gearbox", 10),
    "stalled": ((40, 160), 0.45, "gearbox", None),  # cùng dải với tiếng máy đang tắt nên không so được trong bản trộn
    "cranking": ((250, 2000), 0.60, "engine", 10),
}
EXPECTED = ["cranking", "grind", "gear", "gear", "neutral", "gear", "stalled", "cranking", "neutral", "select", "select", "select"]


def check(name, ok, detail):
    global failures
    failures += not ok
    print(f"[AUDIO] {'PASS' if ok else 'FAIL'} {name}: {detail}")


def db(v):
    return 20 * np.log10(max(v, 1e-6))


def band(bus, lo, hi):
    return sosfiltfilt(butter(4, (lo, hi), "bandpass", fs=rate, output="sos"), wav[bus])


def rms(x, a, b):
    return np.sqrt(np.mean(x[int(a * rate) : int(b * rate)] ** 2))


check("events_follow_the_script", [n for _, n in events] == EXPECTED, " ".join(f"{n}@{t:.2f}" for t, n in events))
peak = np.max(np.abs(wav["master"]))
check("no_clipping", peak < 0.95, f"đỉnh {db(peak):.1f} dBFS")
for t, name in events:
    (lo, hi), length, bus, gain = SOUND[name]
    alone, mix = band(bus, lo, hi), band("master", lo, hi)
    # Đồng hồ bộ trộn trôi vài chục mili giây so với đồng hồ thật khi máy bận, nên tìm chỗ tiếng bắt đầu quanh sự kiện rồi đo từ đó.
    # Đúng khung hình hay không thì --drive-test shifter kiểm.
    loud = np.abs(wav[bus][int((t - DRIFT) * rate) : int((t + 0.3) * rate)])
    onset = np.argmax(loud > 0.1 * loud.max()) / rate - DRIFT
    at = t + onset - 0.005
    own = db(rms(alone, at, at + length)), db(rms(alone, at - 0.35, at - 0.05))
    both = db(rms(mix, at, at + length)), db(rms(mix, at - 0.35, at - 0.05))
    ok = own[0] > -50 and own[0] > own[1] + 15 and (gain is None or both[0] > both[1] + gain) and abs(onset) < DRIFT - 0.01
    check(f"{name}_at_{t:.2f}s", ok, f"{lo}-{hi} Hz, bus {bus} {own[1]:.1f} -> {own[0]:.1f} dBFS, bản trộn {both[1]:.1f} -> {both[0]:.1f} dBFS, lệch {onset * 1000:+.0f} ms")

# Ngoài lúc có sự kiện thì bus hộp số phải câm.
quiet = np.ones(len(wav["gearbox"]), bool)
for t, _ in events:
    quiet[int((t - DRIFT) * rate) : int((t + 1.0) * rate)] = False
rest = np.sqrt(np.mean(wav["gearbox"][quiet] ** 2))
check("silent_between_events", rest < 1e-4, f"{db(rest):.0f} dBFS trong {quiet.sum() / rate:.1f} s")

fig, ax = plt.subplots(2, 1, figsize=(15, 9), sharex=True, constrained_layout=True)
for axis, bus, title in ((ax[0], "gearbox", "Bus hộp số"), (ax[1], "master", "Bản trộn")):
    f, ts, P = spectrogram(wav[bus], rate, nperseg=1024, noverlap=768)
    axis.pcolormesh(ts, f, 10 * np.log10(P + 1e-12), vmin=-100, vmax=-40, cmap="magma", rasterized=True)
    axis.set(ylim=(0, 6000), ylabel="Hz", title=title)
    for t, name in events:
        axis.axvline(t, color="cyan", lw=0.5)
        axis.text(t + 0.05, 5900, name, color="cyan", rotation=90, va="top", fontsize=8)
ax[1].set_xlabel("Giây")
fig.savefig(folder / "spectrogram.png", dpi=90)
print(f"[AUDIO] RESULT {'PASS' if failures == 0 else 'FAIL'}")
sys.exit(failures > 0)
