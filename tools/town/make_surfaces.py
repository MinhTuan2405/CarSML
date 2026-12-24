# /// script
# dependencies = ["numpy", "pillow"]
# ///
"""Ghép ảnh bề mặt của khu phố thành hai tấm 4x4 ô, mỗi ô 1024 điểm ảnh; Godot nhập thành mảng ảnh (Texture2DArray).

Dùng: uv run tools/town/make_surfaces.py   (chạy fetch_sources.py trước)
Ra: game/world/town/tex/surfaces-col.webp   màu; các ô nhuộm được đã đưa về gần trắng
    game/world/town/tex/surfaces-nor.webp   R, G là pháp tuyến x, y; B là độ nhám
Thứ tự ô phải khớp `Surface` trong game/world/town/kit.gd.
"""
import os
import pathlib

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = pathlib.Path(os.environ.get("TOWN_SRC", "~/opt/carsml-town")).expanduser() / "tex"
OUT = ROOT / "game/world/town/tex"
N = 1024
rng = np.random.default_rng(5)


def load(name, kind):
    im = Image.open(SRC / f"{name}-{kind}.jpg").convert("RGB").resize((N, N), Image.LANCZOS)
    return np.asarray(im).astype(np.float32) / 255


def photo(name, white=None, keep=1.0, rough=None, saturation=1.0):
    """`white`: kéo độ sáng trung bình về mức này để nhuộm màu; `keep`: giữ bao nhiêu độ tương phản của vết bẩn."""
    col, nor, rgh = load(name, "col"), load(name, "nor"), load(name, "rough")[..., 0]
    gray = col.mean(axis=2, keepdims=True)
    col = gray + (col - gray) * saturation
    if white:
        mean = col.mean(axis=(0, 1))
        col = white * (1 + (col / mean - 1) * keep)
    if rough is not None:
        rgh = np.clip(rgh * rough / rgh.mean(), 0, 1)
    return pack(col, nor[..., 0], nor[..., 1], rgh)


def pack(col, nx, ny, rough):
    rough = np.broadcast_to(np.asarray(rough, np.float32), (N, N))
    return np.clip(col, 0, 1), np.clip(np.stack([nx, ny, rough], axis=2), 0, 1)


def noise(cells, seed):
    """Nhiễu mềm lặp lại được theo cả hai chiều, 0..1."""
    r = np.random.default_rng(seed)
    out = np.zeros((N, N), np.float32)
    weight = 0
    for octave in range(4):
        c = cells * 2 ** octave
        grid = r.random((c, c)).astype(np.float32)
        big = np.tile(grid, (3, 3))
        im = Image.fromarray(big).resize((N * 3, N * 3), Image.BICUBIC).crop((N, N, 2 * N, 2 * N))
        out += np.asarray(im) / 2 ** octave
        weight += 1 / 2 ** octave
    out /= weight
    return (out - out.min()) / (out.max() - out.min())


def from_height(col, height, strength, rough):
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    length = np.sqrt(dx * dx + dy * dy + 1)
    return pack(col, -dx / length * 0.5 + 0.5, dy / length * 0.5 + 0.5, rough)


def gray3(a):
    return np.repeat(a[..., None], 3, axis=2)


def slats(count, sharp, dark, grime, seed):
    """Nan ngang: cửa cuốn, cửa chớp. `sharp`: phần của mỗi nan là khe tối."""
    y = np.linspace(0, count, N, endpoint=False) % 1
    body = np.clip(np.sin(np.pi * np.clip(y / (1 - sharp), 0, 1)), 0, 1) ** 0.45
    height = np.repeat(body[:, None], N, axis=1)
    shade = np.where(y < 1 - sharp, 0.78 + 0.22 * (1 - y), dark)
    # Bụi đọng từng vệt dọc và từng nan khác nhau một chút.
    streak = noise(6, seed) * 0.5 + np.repeat(noise(24, seed + 1)[:1], N, axis=0) * 0.5
    each = np.repeat(rng.uniform(0.95, 1.0, count), int(np.ceil(N / count)))[:N]
    value = shade[:, None] * each[:, None] * (1 - grime * streak)
    warm = np.array([1.0, 0.985, 0.95])
    return from_height(gray3(value) * (1 - (1 - warm) * streak[..., None]), height, 9.0, 0.5 + 0.25 * streak)


def plain(seed, grime, rough):
    n = noise(5, seed)
    streaks = np.repeat(noise(32, seed + 1)[:1], N, axis=0)
    value = 0.97 - grime * (0.6 * n + 0.4 * streaks)
    return pack(gray3(value), np.full((N, N), 0.5), np.full((N, N), 0.5), rough + 0.15 * n)


def canvas():
    """Bạt mái hiên: sợi dệt, nếp chùng nhẹ, ố mưa."""
    x = np.arange(N) / N
    folds = 0.5 + 0.5 * np.sin(2 * np.pi * (x * 5 + 0.15 * np.sin(2 * np.pi * x * 2)))
    height = np.repeat(folds[None, :], N, axis=0) * 14 + noise(9, 41) * 9
    stain = noise(5, 42)
    value = 0.95 - 0.12 * np.clip(stain - 0.45, 0, 1) * 2 - 0.05 * noise(90, 43)
    return from_height(gray3(value), height, 0.35, 0.8)


def goods():
    """Kệ hàng nhìn thẳng, 2 x 2 m: năm tầng, hộp, chai, túi nhiều màu. Vẽ gấp đôi rồi thu nhỏ cho mịn."""
    s = 2
    size = N * s
    im = Image.new("RGB", (size, size), (38, 34, 30))
    d = ImageDraw.Draw(im)
    palette = [(196, 44, 38), (228, 178, 40), (32, 92, 168), (44, 134, 70), (232, 226, 210), (222, 112, 36), (118, 56, 130), (240, 208, 96),
               (30, 34, 44), (178, 206, 224), (206, 60, 108), (92, 60, 38), (240, 240, 236), (24, 138, 152)]
    rows = 5
    step = size // rows
    for r in range(rows):
        base = (r + 1) * step - 26
        x = 0
        while x < size - 20:
            color = palette[rng.integers(len(palette))]
            second = palette[rng.integers(len(palette))]
            kind = rng.random()
            count = int(rng.integers(2, 6))
            w = int(rng.integers(52, 130)) if kind < 0.62 else int(rng.integers(38, 58))
            h = int(rng.uniform(0.42, 0.84) * step)
            for _ in range(count):
                if x + w >= size:
                    break
                light = rng.uniform(0.75, 1.0)
                c = tuple(int(v * light) for v in color)
                if kind < 0.62:
                    d.rectangle([x, base - h, x + w - 5, base], fill=c)
                    d.rectangle([x + w * 0.1, base - h * 0.75, x + w * 0.82, base - h * 0.42], fill=second)
                    d.rectangle([x + w * 0.2, base - h * 0.3, x + w * 0.7, base - h * 0.24], fill=(236, 232, 222))
                    d.line([x, base - h, x + w - 5, base - h], fill=tuple(min(255, int(v * 1.35)) for v in c), width=4)
                else:
                    d.rounded_rectangle([x, base - h * 0.72, x + w - 6, base], 10, fill=c)
                    d.rectangle([x + w * 0.32, base - h, x + w * 0.58, base - h * 0.7], fill=second)
                    d.rectangle([x, base - h * 0.5, x + w - 6, base - h * 0.2], fill=(238, 234, 220))
                x += w
            x += int(rng.integers(4, 30))
        # Bóng dưới mặt kệ trên, và mép kệ.
        for k in range(46):
            d.line([0, r * step + k, size, r * step + k], fill=tuple(int(v * k / 46) for v in (52, 46, 40)))
        d.rectangle([0, base, size, base + 26], fill=(152, 146, 136))
        d.rectangle([0, base + 18, size, base + 26], fill=(92, 88, 82))
    col = np.asarray(im.resize((N, N), Image.LANCZOS)).astype(np.float32) / 255
    y = (np.arange(N) / N * rows) % 1
    dim = 0.5 + 0.5 * np.clip(y * 2.2, 0, 1)
    return pack(col * dim[:, None, None], np.full((N, N), 0.5), np.full((N, N), 0.5), 0.6)


def paving():
    """Gạch vỉa hè: ảnh gạch vuông, thay phiên từng ô 40 cm đỏ nâu và xám hồng, có viên thay mới."""
    col, extra = photo("square_concrete_pavers", white=0.62, keep=1.35, saturation=0.5)
    cells = 4
    tint = np.zeros((cells, cells, 3), np.float32)
    for i in range(cells):
        for j in range(cells):
            base = np.array([0.95, 0.70, 0.62]) if (i + j) % 2 else np.array([0.91, 0.75, 0.68])
            tint[i, j] = base * rng.uniform(0.93, 1.04)
    big = np.repeat(np.repeat(tint, N // cells, 0), N // cells, 1)
    dirt = noise(4, 77)
    return np.clip(col * big * (1.05 - 0.3 * dirt[..., None]), 0, 1), extra


LAYERS = [
    photo("white_plaster_02", white=0.84, keep=0.9, saturation=0.5),  # PLASTER
    photo("worn_mossy_plasterwall", white=0.74, keep=0.95, saturation=0.8),  # OLD_PLASTER
    photo("concrete_layers_02", white=0.66, keep=1.1, saturation=0.6),  # CONCRETE
    photo("long_white_tiles", white=0.8, keep=1.0, rough=0.35),  # TILE
    slats(13, 0.14, 0.3, 0.26, 21),  # SHUTTER
    photo("corrugated_iron_02", white=0.72, keep=0.9, rough=0.5, saturation=0.4),  # TIN
    photo("roof_09", white=None, saturation=0.9),  # ROOF_TILE
    paving(),  # PAVING
    slats(20, 0.3, 0.22, 0.2, 31),  # LOUVER
    plain(51, 0.12, 0.45),  # PLAIN
    goods(),  # GOODS
    photo("concrete_floor_worn_001", white=0.66, keep=1.2, saturation=0.6),  # KERB
    photo("japanese_hackberry_bark", white=0.6, keep=0.9, saturation=0.45),  # BARK
    canvas(),  # CANVAS
    photo("terrazzo_tiles", white=0.7, keep=1.0, saturation=0.5, rough=0.4),  # FLOOR
    photo("brick_wall_006", white=None, saturation=0.9),  # BRICK
]
assert len(LAYERS) == 16
sheets = [np.zeros((4 * N, 4 * N, 3), np.float32) for _ in range(2)]
for i, layer in enumerate(LAYERS):
    y, x = i // 4 * N, i % 4 * N
    for sheet, part in zip(sheets, layer):
        sheet[y:y + N, x:x + N] = part
OUT.mkdir(parents=True, exist_ok=True)
for sheet, name, quality in zip(sheets, ("col", "nor"), (88, 90)):
    path = OUT / f"surfaces-{name}.webp"
    Image.fromarray((sheet * 255 + 0.5).astype(np.uint8)).save(path, quality=quality, method=6)
    print(path, path.stat().st_size // 1024, "KB")
