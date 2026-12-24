#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy==2.2.6", "scipy==1.15.3", "matplotlib==3.10.3"]
# ///
"""Kiểm bản thu của game/audio/audio_test.tscn và vẽ ảnh phổ. Dùng: analyze_car_audio.py <thư mục>; thoát 1 nếu FAIL."""

import csv
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy.io import wavfile
from scipy.signal import spectrogram

folder = Path(sys.argv[1])
rows = list(csv.DictReader((folder / "state.csv").open()))
T = np.array([float(r["t"]) for r in rows])
step = np.array([r["step"] for r in rows])
S = {k: np.array([float(r[k]) for r in rows]) for k in rows[0] if k not in ("t", "step")}
wav = {}
for bus in ("master", "engine", "tires", "wind"):
    rate, x = wavfile.read(folder / f"{bus}.wav")
    # Bản thu 32 bit còn giữ cả các vòng lặp đang phát ở mức câm (-80 dB). Đo ở 16 bit, tức phần thật sự ra tới loa.
    x = np.trunc(np.clip(x, -1, 1) * 32767) / 32768
    wav[bus] = x
mono = {k: v.mean(axis=1) if v.ndim == 2 else v for k, v in wav.items()}
# mix_recorder.gd khóa bản thu với kịch bản theo số mẫu, nên hai bên chỉ được lệch phần lẻ của khối trộn cuối.
extra = len(mono["master"]) / rate - T[-1]
assert 0 <= extra < 0.2, f"bản thu dài hơn kịch bản {extra:.3f} s"
failures = 0


def check(name, ok, detail):
    global failures
    failures += not ok
    print(f"[AUDIO] {'PASS' if ok else 'FAIL'} {name}: {detail}")


def db(v):
    return 20 * np.log10(max(v, 1e-9))


def rms(bus, a, b):
    x = mono[bus][int(a * rate) : int(b * rate)]
    return np.sqrt(np.mean(x**2)) if len(x) else 0.0


def at(name, t):
    return np.interp(t, T, S[name])


def span(name):
    t = T[step == name]
    return t[0], t[-1]


# 1. Có tín hiệu, không vỡ tiếng.
peak = np.max(np.abs(wav["master"]))
check("no_clipping", peak < 0.95, f"đỉnh {db(peak):.1f} dBFS")
a, b = span("silence")
check("silent_before_start", rms("master", a + 0.1, b - 0.1) < 1e-4, f"{db(rms('master', a + 0.1, b - 0.1)):.0f} dBFS")
quiet = min(rms("master", t, t + 0.25) for t in np.arange(2.2, span("engine_off")[0] - 0.3, 0.25))
check("signal_present", quiet > 0.01, f"đoạn nhỏ nhất khi máy nổ {db(quiet):.1f} dBFS")
a, b = span("start")
check("starter_audible", rms("engine", a + 0.15, a + 0.6) > 0.01, f"{db(rms('engine', a + 0.15, a + 0.6)):.1f} dBFS")
b = span("engine_off")[1]
check("silent_after_stop", rms("engine", b - 0.3, b) < 0.003, f"{db(rms('engine', b - 0.3, b)):.0f} dBFS")

# 2. Tần số nổ đo từ bản thu máy so với vòng tua: bốn xi lanh nổ rpm / 30 lần mỗi giây.
def firing_hz(t, window):
    """Tự tương quan: chu kỳ lặp ngắn nhất gần như mạnh nhất. Không dùng vòng tua của mô phỏng."""
    n = int(window * rate)
    i = int(t * rate)
    x = mono["engine"][i : i + n] * np.hanning(n)
    spectrum = np.abs(np.fft.rfft(x, 2 * n)) ** 2
    ac = np.fft.irfft(spectrum)[: rate // 20]
    ac /= np.fft.irfft(np.abs(np.fft.rfft(np.hanning(n), 2 * n)) ** 2)[: len(ac)]
    low = rate // 260
    seg = ac[low:]
    peaks = [k for k in range(1, len(seg) - 1) if seg[k] > seg[k - 1] and seg[k] >= seg[k + 1] and seg[k] > 0.8 * seg.max()]
    return rate / (peaks[0] + low) if peaks else 0.0


times, heard, wanted = [], [], []
for t in np.arange(2.8, span("engine_off")[0] - 0.2, 0.1):
    window = 0.14
    if np.ptp([at("heard_rpm", u) for u in np.linspace(t, t + window, 9)]) > 0.08 * at("heard_rpm", t):
        continue  # đang sang số, vòng tua đổi quá nhanh để đo
    times.append(t + window / 2)
    heard.append(firing_hz(t, window))
    wanted.append(at("heard_rpm", t + window / 2) / 30)
heard, wanted = np.array(heard), np.array(wanted)
good = np.abs(heard / wanted - 1) < 0.05
check("engine_pitch_follows_rpm", good.mean() > 0.9,
      f"{good.sum()}/{len(good)} cửa sổ lệch dưới 5%, {wanted.min():.0f}-{wanted.max():.0f} Hz, tương quan {np.corrcoef(heard, wanted)[0, 1]:.3f}")
idle = rms("engine", *(np.array(span("start")) + [2.5, 0]))
a, b = span("accel")
full = rms("engine", a + 2, a + 4)
check("engine_louder_under_load", full > 1.5 * idle, f"không tải {db(idle):.1f}, hết ga {db(full):.1f} dBFS")

# 3. Lốp rít là giọng có cao độ rõ, tiếng lăn là nhiễu phổ rộng: đo đỉnh phổ quanh giọng rít nhô hơn nền bao nhiêu dB.
f, ts, P = spectrogram(mono["tires"], rate, nperseg=4096, noverlap=3072)
band = P[(f > 600) & (f < 1300)]
prominence = 10 * np.log10((band.max(axis=0) + 1e-13) / (np.median(band, axis=0) + 1e-13))
ratio = np.interp(ts, T, S["slip"] / np.maximum(np.abs(S["speed_kmh"]) / 3.6, 4))
moving = np.abs(np.interp(ts, T, S["speed_kmh"])) > 10


def near(x, w, fn):
    return np.array([fn(x[max(0, i - w) : i + w + 1]) for i in range(len(x))])


calm = near(ratio, 25, np.max) < 0.075
hard = (near(ratio, 3, np.min) > 0.10) & (np.interp(ts, T, S["slip"]) > 1.5)
rolling, sliding = prominence[calm & moving], prominence[hard & moving]
check("no_squeal_without_sliding", np.percentile(rolling, 99) < 16,
      f"{len(rolling)} khung, độ nhô trung vị {np.median(rolling):.1f} dB, phân vị 99 {np.percentile(rolling, 99):.1f} dB")
# Đạp ga từ đứng yên: bánh trước trượt tới khoảng 9% do kiểm soát lực kéo, vẫn không được nghe rít.
for name in ("accel", "accel2"):
    a, b = span(name)
    x = prominence[(ts > a) & (ts < b)]
    level = S["squeal"][step == name].max()
    check(f"no_squeal_in_{name}", len(x) > 10 and np.percentile(x, 99) < 16 and level < 0.01,
          f"{len(x)} khung, độ nhô phân vị 99 {np.percentile(x, 99):.1f} dB, mức rít cao nhất {level:.3f}")
for name in ("brake", "slide"):
    a, b = span(name)
    x = prominence[hard & moving & (ts > a) & (ts < b)]
    check(f"squeal_in_{name}", len(x) > 10 and np.percentile(x, 10) > 16,
          f"{len(x)} khung, độ nhô trung vị {np.median(x):.1f} dB, phân vị 10 {np.percentile(x, 10):.1f} dB")

# 4. Gió và lốp lăn tăng theo tốc độ, đo theo từng khoảng tốc độ.
for bus, ok in (("wind", np.ones(len(ts), bool)), ("tires", calm)):
    level = []
    for lo in (10, 30, 50, 70, 90):
        v = np.abs(np.interp(ts, T, S["speed_kmh"]))
        pick = ts[(v >= lo) & (v < lo + 20) & ok]
        if len(pick):
            level.append((lo, np.sqrt(np.mean([rms(bus, t - 0.05, t + 0.05) ** 2 for t in pick]))))
    values = [v for _, v in level]
    check(f"{bus}_grows_with_speed", len(values) >= 4 and all(np.diff(values) > 0),
          ", ".join(f"{lo}+ km/h {db(v):.1f}" for lo, v in level) + " dBFS")

# 5. Lách tách: bước nhảy giữa hai mẫu so với mức quanh đó.
for bus in ("engine", "tires", "wind"):
    x = mono[bus]
    jump = np.abs(np.diff(x, 2))
    block = 1024
    n = len(jump) // block
    j = jump[: n * block].reshape(n, block)
    crest = j.max(axis=1) / (np.sqrt(np.mean(j**2, axis=1)) + 1e-4)
    check(f"no_clicks_{bus}", crest.max() < 12, f"đỉnh/RMS của đạo hàm bậc hai cao nhất {crest.max():.1f} ở {crest.argmax() * block / rate:.2f} s")

a, b = span("accel")
reach = T[(S["speed_kmh"] >= 100)]
print(f"[AUDIO] kịch bản: 100 km/h sau {reach[0] - a:.2f} s, trượt mạnh nhất {S['slip'].max():.1f} m/s, nhịp kịch bản {1 / np.diff(T).max():.0f} Hz")

fig, ax = plt.subplots(4, 1, figsize=(15, 13), sharex=True, constrained_layout=True)
for axis, bus, top in ((ax[0], "master", 4000), (ax[1], "engine", 800), (ax[2], "tires", 4000)):
    f, ts, P = spectrogram(mono[bus], rate, nperseg=4096, noverlap=3072)
    axis.pcolormesh(ts, f, 10 * np.log10(P + 1e-12), vmin=-100, vmax=-35, cmap="magma", rasterized=True)
    axis.set(ylim=(0, top), ylabel="Hz", title={"master": "Tổng", "engine": "Máy; nét đứt: tần số nổ tính từ vòng tua (rpm / 30)", "tires": "Lốp"}[bus])
ax[1].plot(T, S["heard_rpm"] / 30, "c--", lw=0.8)
ax[3].plot(T, S["speed_kmh"], label="Tốc độ, km/h")
ax[3].plot(T, S["rpm"] / 50, label="Vòng tua / 50")
ax[3].plot(T, S["slip"] * 10, label="Trượt x 10, m/s")
ax[3].legend(loc="upper right")
ax[3].set(xlabel="Giây", xlim=(0, T[-1]))
for t, name in ((T[step == n][0], n) for n in dict.fromkeys(step)):
    ax[3].axvline(t, color="gray", lw=0.5)
    ax[3].text(t + 0.1, 2, name, rotation=90, va="bottom", fontsize=8)
fig.savefig(folder / "spectrogram.png", dpi=90)
print(f"[AUDIO] RESULT {'PASS' if failures == 0 else 'FAIL'}")
sys.exit(failures > 0)
