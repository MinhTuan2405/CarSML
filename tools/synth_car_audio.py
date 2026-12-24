#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy==2.2.6"]
# ///
"""Tổng hợp mọi file trong game/audio/*.wav bằng toán, không dùng bản thu nào. Chạy lại cho ra đúng các file cũ.

Dùng: uv run --script tools/synth_car_audio.py

Vòng lặp kín vì mọi thành phần đều tuần hoàn theo độ dài file (sóng sin nguyên chu kỳ, nhiễu dựng bằng FFT).
Các lớp máy dùng chung một bộ pha hài và chỉ khác biên độ, nên hai lớp trộn vào nhau không triệt tiêu.
"""

import struct
from pathlib import Path

import numpy as np

SR = 44100
OUT = Path(__file__).resolve().parent.parent / "game" / "audio"
# Phải khớp LAYER_RPM trong car_audio.gd. Mỗi số chia hết 120 * SR để một chu kỳ máy (hai vòng) dài đúng số mẫu nguyên.
ENGINE_RPM = [840, 1400, 2250, 3360, 4725, 6300]


def rng(seed):
    return np.random.default_rng(seed)


def bump(f, center, octaves):
    """Đỉnh cộng hưởng hình chuông trên thang quãng tám."""
    return np.exp(-0.5 * (np.log2(np.maximum(f, 1e-3) / center) / octaves) ** 2)


def lowpass(f, cut, order):
    return 1 / np.sqrt(1 + (f / cut) ** (2 * order))


def highpass(f, cut, order):
    return 1 / np.sqrt(1 + (cut / np.maximum(f, 1e-3)) ** (2 * order))


def noise(n, shape, seed):
    """Nhiễu tuần hoàn có phổ biên độ `shape(f)`, RMS bằng 1."""
    f = np.fft.rfftfreq(n, 1 / SR)
    spectrum = np.fft.rfft(rng(seed).standard_normal(n)) * shape(f)
    spectrum[0] = 0
    x = np.fft.irfft(spectrum, n)
    return x / np.sqrt(np.mean(x**2))


def wobble(n, max_hz, seed):
    """Dao động chậm tuần hoàn, RMS bằng 1."""
    return noise(n, lambda f: (f <= max_hz).astype(float), seed)


def level(x, rms_db, peak_db=-2.0):
    """Đưa về mức RMS, hạ xuống nếu đỉnh vượt `peak_db`."""
    x = x - np.mean(x)
    x = x * 10 ** (rms_db / 20) / np.sqrt(np.mean(x**2))
    return x * min(1.0, 10 ** (peak_db / 20) / np.max(np.abs(x)))


def write(name, x, loop):
    pcm = np.round(np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
    chunks = b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, SR, SR * 2, 2, 16)
    if loop:  # Godot đọc điểm lặp từ khối smpl khi import.
        smpl = struct.pack("<9I", 0, 0, 10**9 // SR, 60, 0, 0, 0, 1, 0)
        smpl += struct.pack("<6I", 0, 0, 0, len(x) - 1, 0, 0)
        chunks += b"smpl" + struct.pack("<I", len(smpl)) + smpl
    chunks += b"data" + struct.pack("<I", len(pcm)) + pcm
    (OUT / name).write_bytes(b"RIFF" + struct.pack("<I", len(chunks) + 4) + b"WAVE" + chunks)
    peak = 20 * np.log10(np.max(np.abs(x)))
    print(f"{name}: {len(x) / SR:.2f} s, đỉnh {peak:.1f} dBFS, RMS {10 * np.log10(np.mean(x**2)):.1f} dBFS")


def engine(rpm, loaded, seconds=1.6):
    """Máy bốn xi lanh bốn kỳ: mỗi chu kỳ (hai vòng quay) nổ bốn lần, nên bậc 2 và bội của nó trội nhất."""
    cycle = 120 * SR // rpm
    assert cycle * rpm == 120 * SR
    n = cycle * round(seconds * SR / cycle)
    t = np.arange(n) / cycle  # tính bằng chu kỳ máy
    phases = rng(1).uniform(0, 2 * np.pi, 400)
    x = np.zeros(n)
    for k in range(1, 400):  # k = 4 là tần số nổ, bậc = k / 2
        f = k * SR / cycle
        if f > 9000:
            break
        # Xi lanh không đều nhau nên còn lại chút ít các bậc lẻ; đạp ga thì lệch rõ hơn.
        order = 1.0 if k % 4 == 0 else (0.16 if k % 2 == 0 else 0.07) * (1.0 if loaded else 0.7)
        body = 0.35 + 1.2 * bump(f, 95, 0.55) + 0.8 * bump(f, 210, 0.45) + 0.5 * bump(f, 480, 0.4)
        body += (0.45 if loaded else 0.12) * bump(f, 1100, 0.6)
        tone = highpass(f, 40, 2) * lowpass(f, 620 if loaded else 330, 1.3)
        drift = 1 + (0.10 if k % 4 == 0 else 0.3) * wobble(n, 9, 1000 + k)
        x += order * body * tone * (k / 4) ** -0.35 * drift * np.cos(2 * np.pi * k * t + phases[k])
    x /= np.sqrt(np.mean(x**2))
    # Hơi hút và xả: nhiễu phập phồng theo từng lần nổ.
    puff = 0.45 + 0.55 * (0.5 + 0.5 * np.cos(2 * np.pi * 4 * t + phases[4])) ** 2
    air = noise(n, lambda f: highpass(f, 180, 1) * lowpass(f, 1500 if loaded else 800, 1.2), rpm + loaded)
    x += (0.20 if loaded else 0.13) * (0.7 + rpm / 9000) * puff * air
    return level(x, -17)


def starter():
    """Củ đề quay máy qua bốn lần nén rồi nhả. Máy nổ do car_audio.gd phát chồng lên đoạn cuối."""
    n = int(0.95 * SR)
    t = np.arange(n) / SR
    compress = 0.5 + 0.5 * np.cos(2 * np.pi * 7.5 * t)  # khoảng 225 vòng/phút, hai lần nén mỗi vòng
    speed = (1 - np.exp(-t / 0.05)) * (1 - 0.10 * compress)
    phase = 2 * np.pi * np.cumsum(speed) / SR
    whine = sum(a * np.sin(f * phase + i) for i, (f, a) in enumerate([(310, 0.5), (620, 0.45), (930, 0.25), (1550, 0.16)]))
    grind = noise(n, lambda f: bump(f, 1700, 0.7), 21) * 0.25
    thump = np.sin(2 * np.pi * 62 * t) * compress**3 * 0.6
    click = noise(n, lambda f: bump(f, 2400, 0.8), 22) * np.exp(-t / 0.008) * 1.2
    x = (whine + grind) * (0.65 + 0.35 * compress) + thump
    x = (x * np.minimum(1, t / 0.02) + click * np.minimum(1, t / 0.0005)) * np.clip((0.95 - t) / 0.18, 0, 1) ** 1.5
    return level(x, -17)


def tire_roll():
    n = 4 * SR
    x = noise(n, lambda f: highpass(f, 50, 1.5) * (0.9 * bump(f, 170, 0.8) + 0.55 * bump(f, 850, 0.55)) + 0.02 * lowpass(f, 5000, 2), 31)
    return level(x * (1 + 0.08 * wobble(n, 6, 32)), -17)


def tire_squeal():
    """Cao su dính rồi trượt: hai giọng rít hơi lệch nhau, cao độ rung nhẹ, thêm nhiễu cọ mặt đường."""
    n = 2 * SR
    x = np.zeros(n)
    for voice, (f0, amp) in enumerate([(820, 1.0), (1065, 0.55)]):
        bend = np.cumsum(wobble(n, 14, 41 + voice))
        bend = 2 * np.pi * f0 * 0.012 * (bend - bend[-1] * np.arange(1, n + 1) / n) / SR
        phase = 2 * np.pi * f0 * np.arange(n) / SR + bend
        rough = 1 + 0.28 * wobble(n, 45, 51 + voice)
        for h, a in [(1, 1.0), (2, 0.42), (3, 0.25), (4, 0.10), (5, 0.05)]:
            x += amp * a * rough * np.cos(h * phase + voice + h)
    x /= np.sqrt(np.mean(x**2))
    return level(x + 0.30 * noise(n, lambda f: bump(f, 1500, 0.9), 61), -17)


def wind():
    n = 6 * SR
    x = noise(n, lambda f: highpass(f, 90, 1) * lowpass(f, 420, 1.1) * (1 + 0.8 * bump(f, 520, 0.5)), 71)
    return level(x * (1 + 0.14 * wobble(n, 1.5, 72)), -17)


def relay(freq, seed):
    """Rơ-le xi nhan: một cú gõ ngắn, vang nhẹ trong hộp nhựa của táp-lô."""
    n = int(0.09 * SR)
    t = np.arange(n) / SR
    snap = noise(n, lambda f: bump(f, freq * 2.2, 0.6), seed) * np.exp(-t / 0.0022)
    body = sum(a * np.sin(2 * np.pi * freq * h * t + h) * np.exp(-t / d) for h, a, d in [(1, 0.8, 0.012), (1.63, 0.5, 0.007), (2.71, 0.3, 0.004)])
    return level((snap + body) * np.minimum(1, t / 0.0004) * np.minimum(1, (n - 1 - np.arange(n)) / 200), -24)


def horn():
    """Còi điện hai giọng 420 và 500 Hz: màng rung giàu hài, tắt dần từ khoảng 3 kHz. Mọi tần số tròn chu kỳ trong 1 giây."""
    n = SR
    t = np.arange(n) / SR
    x = np.zeros(n)
    for voice, f0 in enumerate([420, 500]):
        for h in range(1, 24):
            f = f0 * h
            amp = h**-0.45 * lowpass(np.array([f]), 3200, 1.6)[0] * (1 + 0.9 * bump(f, 2100, 0.45))
            x += amp * np.cos(2 * np.pi * f * t + 1.7 * h + voice)
    return level(x, -14)


def wiper():
    """Một lượt gạt: cao su miết trên kính, mô tơ rì nhẹ, và tiếng lật lưỡi ở cuối."""
    n = int(0.66 * SR)
    t = np.arange(n) / SR
    speed = np.sin(np.pi * np.minimum(t / 0.64, 1.0))
    rub = noise(n, lambda f: 0.9 * bump(f, 620, 0.7) + 0.35 * bump(f, 1900, 0.5), 81) * speed
    motor = sum(a * np.sin(2 * np.pi * f * t + f) for f, a in [(118, 0.5), (236, 0.3), (354, 0.12)]) * np.minimum(1, speed * 3) * 0.45
    flip = noise(n, lambda f: bump(f, 300, 0.7), 82) * np.exp(-((t - 0.6) / 0.018) ** 2) * 1.1
    x = (rub + motor + flip) * np.minimum(1, t / 0.02) * np.clip((0.66 - t) / 0.03, 0, 1)
    return level(x, -20)


def knock(n, at, freq, seed, gain=1.0):
    """Một cú va kim loại trong hộp số, truyền qua cần: tiếng gõ ngắn và phần rung trầm."""
    t = np.arange(n) / SR - at
    on = (t >= 0) * np.minimum(1, np.maximum(t, 0) / 0.0006)
    t = np.maximum(t, 0)
    snap = noise(n, lambda f: bump(f, freq * 5, 0.7), seed) * np.exp(-t / 0.005)
    ring = sum(a * np.sin(2 * np.pi * freq * h * t + h) * np.exp(-t / d) for h, a, d in [(1, 1.0, 0.030), (2.3, 0.5, 0.016), (4.1, 0.3, 0.009)])
    return gain * on * (0.8 * snap + ring)


def fade_out(x, seconds=0.02):
    n = int(seconds * SR)
    x[-n:] *= np.linspace(1, 0, n)
    return x


def gear_in():
    """Vào số sàn: rời số cũ, trượt trong rãnh, rồi bánh răng ăn khớp chắc hơn."""
    n = int(0.30 * SR)
    t = np.arange(n) / SR
    slide = noise(n, lambda f: bump(f, 1500, 0.6), 101) * np.exp(-(((t - 0.055) / 0.025) ** 2)) * 0.12
    return level(fade_out(knock(n, 0.002, 330, 102, 0.45) + slide + knock(n, 0.10, 240, 103)), -20)


def gear_out():
    n = int(0.18 * SR)
    return level(fade_out(knock(n, 0.002, 360, 104)), -22)


def gear_select():
    """Cần số tự động qua một nấc: lẫy nhựa và lò xo, sáng và ngắn hơn số sàn."""
    n = int(0.16 * SR)
    return level(fade_out(knock(n, 0.002, 520, 105, 0.6) + knock(n, 0.045, 410, 106)), -22)


def gear_grind():
    """Răng của hai bánh lệch tốc đập vào nhau: tần số răng tụt dần, giàu hài, giật cục, thêm tiếng kim loại xước."""
    n = int(0.50 * SR)
    t = np.arange(n) / SR
    mesh = 2 * np.pi * np.cumsum(430 - 90 * t / 0.5 + 9 * wobble(n, 30, 111)) / SR
    teeth = sum(h**-0.35 * np.cos(h * mesh + 2.1 * h) * (0.4 + 0.6 * bump(430 * h, 2600, 0.7)) for h in range(1, 14))
    chatter = 0.55 + 0.45 * np.sign(np.sin(2 * np.pi * 47 * t + 1.3 * wobble(n, 20, 112)))
    scrape = noise(n, lambda f: bump(f, 3200, 0.55), 113)
    x = (teeth / np.sqrt(np.mean(teeth**2)) + 0.8 * scrape) * chatter
    return level(x * np.minimum(1, t / 0.012) * np.clip((0.5 - t) / 0.09, 0, 1), -19)


def engine_stall():
    """Máy khựng: vài nhịp nén thưa dần làm rung thân xe, rồi một cú giật lại."""
    n = int(0.75 * SR)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for i, at in enumerate([0.0, 0.07, 0.155, 0.265, 0.41]):
        u = np.maximum(t - at, 0)
        on = (t >= at) * np.minimum(1, u / 0.004)
        x += on * (1 - 0.13 * i) * (np.sin(2 * np.pi * 58 * u) * np.exp(-u / 0.045) + 0.55 * np.sin(2 * np.pi * 121 * u) * np.exp(-u / 0.03))
        x += on * 0.10 * noise(n, lambda f: bump(f, 700, 0.8), 121 + i) * np.exp(-u / 0.02)
    return level(fade_out(x, 0.05), -17)


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    for r in ENGINE_RPM:
        write(f"engine_on_{r}.wav", engine(r, True), True)
        write(f"engine_off_{r}.wav", engine(r, False), True)
    write("starter.wav", starter(), False)
    write("tire_roll.wav", tire_roll(), True)
    write("tire_squeal.wav", tire_squeal(), True)
    write("wind.wav", wind(), True)
    write("signal_tick.wav", relay(1250, 91), False)
    write("signal_tock.wav", relay(930, 92), False)
    write("horn.wav", horn(), True)
    write("wiper.wav", wiper(), False)
    write("gear_in.wav", gear_in(), False)
    write("gear_out.wav", gear_out(), False)
    write("gear_select.wav", gear_select(), False)
    write("gear_grind.wav", gear_grind(), False)
    write("engine_stall.wav", engine_stall(), False)
