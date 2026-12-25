# /// script
# dependencies = ["pillow==12.0.0"]
# ///
"""Vẽ tấm ảnh biển báo từ hình vectơ tự viết theo kích thước trong phụ lục M, P của QCVN 41:2024/BGTVT.

Dùng: uv run tools/signs/draw_atlas.py [--sheet ảnh.png]
      uv run tools/signs/draw_atlas.py --check   chỉ kiểm: mọi chữ nằm gọn trong ô, ảnh và bảng tra đúng là bản vẽ từ mã này
Đọc:  data/signs/signs.json (mã, hình dạng, màu), game/tex/font.ttf (Be Vietnam Pro)
Ra:   game/world/signs/tex/atlas.png
      game/world/signs/atlas.json {"faces": {mã hoặc mã/số: {"rect", "half"}}, "marks": {tên: ...}, "glyphs": {chữ: {"rect", "advance"}}}
rect là [x, y, rộng, cao] theo phần của ảnh; half là nửa cạnh của ô, cùng đơn vị với kích thước biển (z hoặc cm).
Trong hình: gốc ở tâm biển (biển tam giác: trọng tâm), x sang phải, y lên trên, đơn vị z = cạnh ô lưới của phụ lục M.
"""
import json
import math
import pathlib
import sys
import unicodedata

from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
LIB = json.loads((ROOT / "data/signs/signs.json").read_text())
FONT = str(ROOT / "game/tex/font.ttf")
OUT = ROOT / "game/world/signs"
SIZE = (4096, 2048)
CELL, PAD, OVER = 232, 12, 4
COLORS = {k: tuple(int(v[i:i + 2], 16) for i in (1, 3, 5)) for k, v in LIB["colors_srgb"].items()}
SIGNS = {s["code"]: s for s in LIB["signs"]}
# Chiều cao chữ hoa trong ô chữ, px; ô cao CAP * LINE, đường chân chữ cách đáy ô CAP * DROP. Phải đủ chỗ cho chữ hoa hai dấu chồng (Ẵ, Ỗ).
CAP, LINE, DROP = 56, 2.1, 0.42
# Quanh mỗi chữ còn ít nhất chừng này điểm ảnh đen, để mức mipmap nhỏ không cắt cụt nét.
CLEAR = 2


class Tile:
    """Một ô vuông, vẽ to gấp OVER lần rồi thu lại."""

    def __init__(self, half, ground):
        self.half, self.n = half, (CELL + 2 * PAD) * OVER
        self.k = CELL * OVER / (2 * half)
        self.image = Image.new("RGB", (self.n, self.n), COLORS[ground])
        self.draw = ImageDraw.Draw(self.image)

    def at(self, p):
        return (self.n / 2 + p[0] * self.k, self.n / 2 - p[1] * self.k)

    def poly(self, points, color):
        self.draw.polygon([self.at(p) for p in points], fill=COLORS[color])

    def disc(self, center, r, color):
        x, y = self.at(center)
        r *= self.k
        self.draw.ellipse((x - r, y - r, x + r, y + r), fill=COLORS[color])

    def box(self, x0, y0, x1, y1, color):
        self.poly([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], color)

    def band(self, a, b, width, color):
        d = math.dist(a, b)
        n = (-(b[1] - a[1]) / d * width / 2, (b[0] - a[0]) / d * width / 2)
        self.poly([(a[0] + n[0], a[1] + n[1]), (b[0] + n[0], b[1] + n[1]), (b[0] - n[0], b[1] - n[1]), (a[0] - n[0], a[1] - n[1])], color)

    def path(self, points, width, color):
        """Nét gãy khúc, khớp tròn."""
        for a, b in zip(points, points[1:]):
            self.band(a, b, width, color)
        for p in points[1:-1]:
            self.disc(p, width / 2, color)

    def text(self, text, center, width, height, color):
        """Chữ hoa, số cao `height`, nén ngang cho vừa `width` (phông của quy chuẩn hẹp hơn Be Vietnam Pro)."""
        font = ImageFont.truetype(FONT, 600)
        x0, y0, x1, y1 = font.getbbox(text)
        mask = Image.new("L", (x1 - x0, y1 - y0))
        ImageDraw.Draw(mask).text((-x0, -y0), text, fill=255, font=font)
        w, h = round(width * self.k), round(height * self.k)
        x, y = self.at(center)
        self.image.paste(COLORS[color], (round(x - w / 2), round(y - h / 2)), mask.resize((w, h), Image.LANCZOS))

    def done(self):
        return self.image.resize((CELL + 2 * PAD,) * 2, Image.LANCZOS)


def arrow(tail, tip, width=1.0, head=1.5, wide=2.0):
    d = math.dist(tail, tip)
    u = ((tip[0] - tail[0]) / d, (tip[1] - tail[1]) / d)
    n = (-u[1], u[0])
    neck = (tip[0] - u[0] * head, tip[1] - u[1] * head)
    p = lambda c, k: (c[0] + n[0] * k, c[1] + n[1] * k)
    return [p(tail, width / 2), p(neck, width / 2), p(neck, wide / 2), tip, p(neck, -wide / 2), p(neck, -width / 2), p(tail, -width / 2)]


def mirrored(points, on):
    return [(-x, y) for x, y in points] if on else points


def corner(tail, elbow, tip, r, width=1.0):
    """Mũi tên gập góc vuông, mép ngoài bo bán kính r: trả đường tim để vẽ bằng `path`, và phần mũi."""
    r -= width / 2
    out = [tail]
    a = (elbow[0], elbow[1] - r)
    s = 1 if tip[0] > elbow[0] else -1
    out.append(a)
    for i in range(1, 9):
        t = math.pi / 2 * i / 8
        out.append((elbow[0] + s * r * (1 - math.cos(t)), a[1] + r * math.sin(t)))
    return out, arrow(out[-1], tip, width)


def circle(sign):
    t = Tile(5.0, sign["colors"]["border"] if sign["colors"]["border"] != "none" else sign["colors"]["ground"])
    border = {"red": 1.43, "blue": 0.71}.get(sign["colors"]["border"], 0)
    if border:
        t.disc((0, 0), 5 - border, sign["colors"]["ground"])
    return t


def no_entry(sign, _):
    t = circle(sign)
    t.box(-3.5, -0.715, 3.5, 0.715, "white")
    return t


def slash(t):
    k = 3.7 / math.sqrt(2)
    t.band((-k, k), (k, -k), 0.7, "red")


def no_turn(right):
    def make(sign, _):
        t = circle(sign)
        line, head = corner((1.5, -3), (1.5, 1.5), (-3, 1.5), 1.0)
        t.path(mirrored(line, right), 1.0, "black")
        t.poly(mirrored(head, right), "black")
        slash(t)
        return t
    return make


def no_u_turn(sign, _):
    t = circle(sign)
    line = [(1.0, -3.0), (1.0, 1.0)] + [(math.cos(a) * 1.0, 1.0 + math.sin(a) * 1.0) for a in (math.pi * i / 12 for i in range(1, 13))]
    t.path(line, 1.0, "black")
    t.poly(arrow((-1.0, 1.0), (-1.0, -2.5)), "black")
    slash(t)
    return t


def speed(sign, value):
    t = circle(sign)
    t.text(str(value), (0, 0), 4.0 if value < 100 else 5.6, 4.0, "black")
    return t


def circle_number(sign, value):
    """R.306: số cao 6,1 z, rộng 5,6 z, giữa đĩa xanh."""
    t = circle(sign)
    t.text(str(value), (0, 0), 5.6, 6.1, "white")
    return t


def two_cars(sign, value):
    """P.121: hai xe đo theo lưới của phụ lục M (bản màu trang 224), nằm từ -1 z tới 1 z, hai đầu chạm vòng đỏ. Số cao 1,5 z, chân ở 1 z."""
    t = circle(sign)
    t.poly([(-3.7, 1.0), (-2.09, 1.0), (-1.55, 0.3), (-1.42, 0.22), (-1.42, -0.24), (-2.05, -0.55), (-2.2, -0.9), (-2.33, -1.0), (-2.75, -1.0), (-3.02, -0.77), (-3.7, -0.77)], "black")
    t.poly([(-2.65, 0.82), (-2.29, 0.78), (-1.98, 0.47), (-2.65, 0.47)], "white")
    t.poly([(-3.7, 0.82), (-2.85, 0.82), (-2.85, 0.47), (-3.7, 0.47)], "white")
    t.poly([(0.58, -0.67), (0.58, -0.3), (0.82, 0.13), (2.4, 0.46), (3.22, 0.9), (3.7, 0.9), (3.7, 0.72), (3.3, 0.72), (2.73, 0.36), (3.7, 0.36), (3.7, -0.78),
            (2.03, -0.78), (1.8, -1.0), (1.44, -1.0), (1.1, -0.67)], "black")
    r = 5 * t.k
    t.draw.ellipse((t.n / 2 - r, t.n / 2 - r, t.n / 2 + r, t.n / 2 + r), outline=COLORS["red"], width=round(1.43 * t.k))
    # Một chữ số: cả cụm "8 m" rộng 2,25 z, lệch trái như hình; nhiều chữ số thì đặt giữa.
    digits = 0.75 * len(str(value))
    whole = digits + 0.55 + 0.95
    left = (-0.58 if value < 10 else 0.0) - whole / 2
    t.text(str(value), (left + digits / 2, 1.75), digits, 1.5, "black")
    t.text("m", (left + whole - 0.475, 1.475), 0.95, 0.95, "black")
    return t


# Dãy nhà của R.420, R.421: đỉnh đo theo lưới 24 z x 20 z của phụ lục M (bản màu trang 288), gốc ở góc dưới trái của biển.
HOUSES = [(1, 5), (1, 8.4), (2.95, 10.4), (4.85, 8.5), (4.85, 7), (5.42, 7), (5.42, 10.5), (5.86, 11), (5.86, 14.6), (7.05, 17), (8.08, 14.6), (8.08, 11), (8.35, 10.75),
          (8.35, 9.1), (9.68, 9.75), (12.15, 8.4), (12.15, 6.15), (12.88, 6.15), (12.88, 11.5), (13.18, 11.5), (13.18, 13.8), (13.33, 13.8), (13.33, 16.1), (15.67, 16.1),
          (15.67, 13), (15.96, 13), (15.96, 9.3), (16.85, 9.3), (16.85, 7), (17.15, 7), (17.15, 10.75), (18.75, 12.05), (20.5, 10.5), (20.5, 8.75), (21.83, 9.75), (23, 8.6), (23, 5)]


def town(ends):
    def make(sign, _):
        t = Tile(12.0, "blue")
        frame(t, 12, 10, 0.1, 0.2)
        t.poly([(x - 12, y - 10) for x, y in HOUSES], "white")
        if ends:
            # Vạch đỏ rộng 1,2 z theo đường chéo, nằm trong viền trắng.
            w, h = 11.7, 9.7
            dx, dy = (0.6 * math.hypot(w, h) / v for v in (h, w))
            t.poly([(-w, -h), (-w + dx, -h), (w, h - dy), (w, h), (w - dx, h), (-w, -h + dy)], "red")
        return t
    return make


def stripes(t):
    k = 8.57 / 2 / math.sqrt(2)
    t.band((-k, -k), (k, k), 1.29, "white")
    for i in range(5):
        d = (i - 2) * 0.2875 / math.sqrt(2)
        t.band((-k - d, -k + d), (k - d, k + d), 0.14, "black")


def end_speed(sign, value):
    t = circle(sign)
    t.text(str(value), (0, 0), 4.6 if value < 100 else 6.2, 5.0, "black")
    stripes(t)
    return t


def end_all(sign, _):
    t = circle(sign)
    stripes(t)
    return t


def no_stopping(sign, _):
    t = circle(sign)
    k = 3.7 / math.sqrt(2)
    t.band((-k, k), (k, -k), 0.7, "red")
    t.band((-k, -k), (k, k), 0.7, "red")
    return t


def stop(sign, _):
    t = Tile(5.0, "white")
    r = 4.7 / math.cos(math.pi / 8)
    t.poly([(r * math.cos(a), r * math.sin(a)) for a in (math.pi / 8 + i * math.pi / 4 for i in range(8))], "red")
    t.text("STOP", (0, 0), 6.65, 3.04, "white")
    return t


def go(*parts):
    def make(sign, _):
        t = circle(sign)
        for part in parts:
            if len(part) == 3:
                line, head = corner(*part, 1.0)
                t.path(line, 1.0, "white")
                t.poly(head, "white")
            else:
                t.poly(arrow(*part), "white")
        return t
    return make


HEIGHT = 10 * math.sqrt(3) / 2


def triangle(sign, _=None, down=False):
    """Nền đỏ, trong là tam giác vàng lùi vào: 0,71 z viền, tính từ mép ngoài của biển đã bo góc."""
    t = Tile(HEIGHT * 2 / 3, "red")
    inner = HEIGHT / 3 - 0.71
    s = -1 if down else 1
    t.poly([(0, s * inner * 2), (inner * math.sqrt(3), -s * inner), (-inner * math.sqrt(3), -s * inner)], "yellow")
    return t


def give_way(sign, _):
    return triangle(sign, down=True)


def bend(right):
    def make(sign, _):
        t = triangle(sign)
        line = [(1.0, -1.66), (1.0, -0.16)]
        # Cung bán kính ngoài 1,25 z, quay 57 độ sang trái.
        turn, r = math.radians(57), 0.87
        for i in range(1, 9):
            a = turn * i / 8
            line.append((1.0 - r * (1 - math.cos(a)), -0.16 + r * math.sin(a)))
        d = (-math.sin(turn), math.cos(turn))
        line.append((line[-1][0] + d[0] * 1.25, line[-1][1] + d[1] * 1.25))
        t.path(mirrored(line, right), 0.76, "black")
        e, n = line[-1], (-d[1], d[0])
        tip = [(e[0] + n[0] * 0.38, e[1] + n[1] * 0.38), (e[0] - n[0] * 0.38, e[1] - n[1] * 0.38), (e[0] + d[0] * 0.3 - n[0] * 0.05, e[1] + d[1] * 0.3 - n[1] * 0.05)]
        t.poly(mirrored(tip, right), "black")
        return t
    return make


def narrow(left, right):
    def make(sign, _):
        t = triangle(sign)
        for side, on in ((-1, left), (1, right)):
            x = [(side * v) for v in ((1.25, 0.62, 0.94, 0.31) if on else (0.94, 0.31, 0.94, 0.31))]
            y0, y1, y2, y3 = -1.72, 0.16, 0.78, 2.03
            t.poly([(x[0], y0), (x[0], y1), (x[2], y2), (x[2], y3), (x[3], y3), (x[3], y2), (x[1], y1), (x[1], y0)], "black")
        return t
    return make


def signals(sign, _):
    t = triangle(sign)
    t.disc((0, 0.84), 0.56, "black")
    t.disc((0, -1.16), 0.56, "black")
    t.box(-0.56, -1.16, 0.56, 0.84, "black")
    for y, c in ((0.84, "red"), (-0.16, "flash_yellow"), (-1.16, "green")):
        t.disc((0, y), 0.43, c)
    return t


def walker(t, foot, height, left):
    """Người đang bước, tự vẽ: cao `height`, chân ở `foot`."""
    k = height / 10
    m = -1 if left else 1
    q = lambda x, y: (foot[0] + m * x * k, foot[1] + y * k)
    t.disc(q(0.15, 9.05), 0.95 * k, "black")
    t.poly([q(-1.0, 7.9), q(1.0, 7.9), q(0.95, 4.6), q(-0.95, 4.6)], "black")
    limbs = [([(-0.35, 4.9), (-1.1, 2.6), (-2.6, 0.45)], 1.05), ([(0.4, 4.9), (1.35, 2.9), (1.75, 0.45)], 1.05),
             ([(-0.75, 7.5), (-1.95, 5.9), (-2.2, 4.4)], 0.72), ([(0.75, 7.5), (1.9, 6.2), (3.0, 5.2)], 0.72),
             ([(-2.75, 0.4), (-2.0, 0.15)], 0.6), ([(1.6, 0.3), (2.7, 0.3)], 0.6)]
    for line, w in limbs:
        t.path([q(*p) for p in line], w * k, "black")
        for p in (line[0], line[-1]):
            t.disc(q(*p), w * k / 2, "black")


def crossing(sign, _):
    t = triangle(sign)
    for y, w in ((-1.6, 2.24), (-0.84, 1.755)):
        t.box(-w, y - 0.07, w, y + 0.07, "black")
    walker(t, (0, -1.5), 3.42, True)
    return t


def crossing_place(left):
    def make(sign, _):
        t = Tile(6.0, "blue")
        frame(t, 6, 6, 0.1, 0.12)
        t.poly([(-5.4, -3.9), (5.4, -3.9), (0, 5.0)], "white")
        for y in (-3.35, -2.1):
            x = -3.9 if y < -3 else -3.0
            while x < -x + 0.01 and x < (3.9 if y < -3 else 3.0):
                t.box(x, y - 0.12, x + 0.6, y + 0.12, "black")
                x += 0.95
            while x < (3.9 if y < -3 else 3.0) - 0.3:
                t.box(x, y - 0.12, x + 0.6, y + 0.12, "black")
                x += 0.95
        walker(t, (0, -3.2), 5.9, left)
        return t
    return make


def parking(sign, _):
    """Chữ P cao 6 z, rộng 5 z, cách mép trên 3 z; bề rộng nét 1,3 z đo theo lưới của hình."""
    t = Tile(6.0, "blue")
    frame(t, 6, 6, 0.1, 0.2)
    pen, bowl, right = 1.3, 2.0, 4.0
    for r, color in ((bowl, "white"), (bowl - pen, "blue")):
        left = -1.0 if color == "white" else -1.0 + pen
        t.disc((right - bowl, 3 - bowl), r, color)
        t.box(left, 3 - bowl - r, right - bowl, 3 - bowl + r, color)
    t.box(-1.0, -3.0, -1.0 + pen, 3.0, "white")
    return t


def merge(sign, _):
    """Biểu tượng nhập làn của IE.467, cm, ô 200 x 200: hai làn thẳng, nhánh nhập xiên 45 độ từ bên phải."""
    t = Tile(100.0, "black")
    p = lambda pts: [(x - 100, 100 - y) for x, y in pts]
    t.poly(p([(120, 0), (200, 0), (200, 125), (120, 45)]), "green")
    t.poly(p([(120, 120), (200, 200), (120, 200)]), "green")
    t.poly(p([(0, 0), (6, 0), (6, 200), (0, 200)]), "white")
    t.poly(p([(114, 0), (120, 0), (120, 45), (200, 125), (200, 133.5), (114, 47.5)]), "white")
    t.poly(p([(114, 120), (120, 120), (200, 200), (191.5, 200), (120, 128.5), (120, 200), (114, 200)]), "white")
    for i in range(7):
        t.poly(p([(57, 30 * i), (60, 30 * i), (60, 30 * i + 15), (57, 30 * i + 15)]), "white")
    for x in (31.5, 87):
        t.poly(p(arrow((x, 200), (x, 120), 20, 38, 46)), "white")
    d = 80 / math.sqrt(2)
    t.poly(p(arrow((190, 152), (190 - d, 152 - d), 20, 38, 46)), "flash_yellow")
    return t


def frame(t, w, h, inset, width, color="white", ground="blue"):
    t.box(-w + inset, -h + inset, w - inset, h - inset, color)
    t.box(-w + inset + width, -h + inset + width, w - inset - width, h - inset - width, ground)


def priority(sign, _):
    """Hình thoi: tính theo khoảng cách từ tâm tới cạnh. Nét đen 0,4 z, trắng, nét đen 0,4 z, lõi vàng 5,2 z."""
    t = Tile(5 * math.sqrt(2), "black")
    for d, c in ((4.6, "white"), (3.0, "black"), (2.6, "yellow")):
        r = d * math.sqrt(2)
        t.poly([(0, r), (r, 0), (0, -r), (-r, 0)], c)
    return t


def road(t, color, k=1.0):
    """Biểu tượng đường cao tốc, cm, gốc ở tâm tấm 175 x 250."""
    p = lambda pts: [((x - 87.5) * k, (y - 125) * k) for x, y in pts]
    for m in (False, True):
        for part in ([(25, 25), (75, 25), (81, 153), (56, 153)], [(63, 175), (82, 175), (85, 226), (75, 226)]):
            t.poly(p([(175 - x, y) if m else (x, y) for x, y in part]), color)
    t.poly(p([(12, 172), (163, 172), (163, 160), (152, 153), (152, 149), (143, 149), (143, 153), (130, 156), (87, 158), (45, 156), (32, 153), (32, 149), (23, 149), (23, 153), (12, 160)]), color)


def end_expressway(sign, _):
    t = Tile(125.0, "green")
    frame(t, 87.5, 125, 0, 4, ground="green")
    road(t, "white")
    t.poly([(-83.5, -121), (-73, -121), (83.5, 105), (83.5, 121), (73, 121), (-83.5, -105)], "red")
    return t


def direction(sign, _):
    t = Tile(5.0, "white")
    t.box(-5, -2, 5, 2, "black")
    t.box(-4.8, -1.8, 4.8, 1.8, "white")
    t.poly(arrow((-3.5, 0), (3.5, 0), 0.6, 1.5, 1.8), "black")
    return t


def main_road(down):
    def make(sign, _):
        t = Tile(5.0, "white")
        frame(t, 5, 5, 0, 0.2, "black", "white")
        s = 1 if down else -1
        # Đường ưu tiên đi từ trái, rẽ xuống (a) hoặc lên (b); hai nhánh kia nét mảnh.
        t.path([(-4.8, -0.4 * s), (-0.8, -0.4 * s), (-0.4, -0.8 * s), (-0.4, -4.8 * s)], 0.8, "black")
        t.box(0.8, 0.2 * s - 0.2, 4.6, 0.2 * s + 0.2, "black")
        t.box(-0.4, min(1.0 * s, 4.8 * s), 0.0, max(1.0 * s, 4.8 * s), "black")
        return t
    return make


def either_way(sign, _):
    t = circle(sign)
    t.box(-0.5, -4, 0.5, 1.5, "white")
    t.poly(arrow((0, 1.5), (3.5, 1.5)), "white")
    t.poly(arrow((0, 1.5), (-3.5, 1.5)), "white")
    return t


FACES = {
    "R.301h": either_way,
    "P.102": no_entry, "P.123a": no_turn(False), "P.123b": no_turn(True), "P.124a": no_u_turn, "P.127": speed, "P.130": no_stopping,
    "P.121": two_cars, "R.306": circle_number, "R.420": town(False), "R.421": town(True),
    "DP.134": end_speed, "DP.135": end_all, "R.122": stop,
    "R.301a": go(((0, -4), (0, 4))), "R.301b": go(((-4, 0), (4, 0))), "R.301c": go(((4, 0), (-4, 0))),
    "R.301d": go(((-2.5, -3), (-2.5, 2.5), (3.73, 2.5))), "R.301e": go(((2.5, -3), (2.5, 2.5), (-3.73, 2.5))),
    "R.301f": go(((-2.5, -3), (-2.5, 3.5)), ((-2.5, 0), (4, 0))), "R.301g": go(((2.5, -3), (2.5, 3.5)), ((2.5, 0), (-4, 0))),
    "W.201a": bend(False), "W.201b": bend(True), "W.203a": narrow(True, True), "W.203b": narrow(True, False), "W.203c": narrow(False, True),
    "W.208": give_way, "W.209": signals, "W.224": crossing, "I.401": priority, "I.408": parking, "I.423a": crossing_place(False), "I.423b": crossing_place(True),
    "IE.453c": end_expressway, "IE.467b": merge, "S.503a": direction, "S.506a": main_road(True), "S.506b": main_road(False),
}


def mark(points_or_draw, half):
    """Hình một màu: trắng trên đen, màu thật do người dựng biển chọn."""
    t = Tile(half, "black")
    COLORS["mark"] = (255, 255, 255)
    t.draw.rectangle((0, 0, t.n, t.n), fill=(0, 0, 0))
    if callable(points_or_draw):
        points_or_draw(t)
    else:
        t.poly(points_or_draw, "mark")
    return t


def fork(t):
    """Mũi tên xiên 45 độ tách khỏi thân đứng của IE.454, cm: cao 180, rộng 150."""
    t.box(-75, -90, -55, 90, "mark")
    t.poly(arrow((-67, -48), (72, 88), 20, 42, 52), "mark")


def disc(t):
    t.disc((0, 0), 1.0, "mark")


R2 = math.sqrt(0.5)
MARKS = {
    "white": (lambda t: t.draw.rectangle((0, 0, t.n, t.n), fill=(255, 255, 255)), 1.0),
    "up": (arrow((0, -2.0), (0, 2.0), 1.1, 1.7, 2.6), 2.0),
    "left": (arrow((2.0, 0), (-2.0, 0), 1.1, 1.7, 2.6), 2.0),
    "right": (arrow((-2.0, 0), (2.0, 0), 1.1, 1.7, 2.6), 2.0),
    "up_right": (arrow((-2 * R2, -2 * R2), (2 * R2, 2 * R2), 1.1, 1.7, 2.6), 2.0),
    "up_left": (arrow((2 * R2, -2 * R2), (-2 * R2, 2 * R2), 1.1, 1.7, 2.6), 2.0),
    "tall_up": (arrow((0, -2.5), (0, 2.5), 0.4, 1.0, 1.2), 2.5),
    "fork": (fork, 92.0), "road": (lambda t: road(t, "mark"), 125.0), "disc": (disc, 1.0),
}


def glyphs():
    marks = "aăâeêioôơuưy"
    letters = "".join(chr(c) for c in range(33, 127)) + "đĐ·–°"
    for v in marks:
        for tone in "\u0300\u0301\u0303\u0309\u0323":
            letters += unicodedata.normalize("NFC", v + tone)
        letters += v
    letters += letters.upper()
    return sorted(set(c for c in letters if len(c) == 1))


def check(glyphs, table, sheet):
    """Các chỗ sai: chữ chạm mép ô, bảng tra hay ảnh trong repo không phải bản vẽ từ mã này."""
    bad = []
    for c, ink in glyphs.items():
        box = ink.point(lambda v: 255 if v > 8 else 0).getbbox()
        gaps = (box[0], box[1], ink.width - box[2], ink.height - box[3])
        if min(gaps) < CLEAR:
            bad.append(f"chữ {c}: cách mép trái, trên, phải, dưới {gaps} điểm ảnh, cần {CLEAR}")
    if json.loads((OUT / "atlas.json").read_text()) != table:
        bad.append("atlas.json khác bản vẽ từ mã: chạy lại draw_atlas.py")
    old = Image.open(OUT / "tex/atlas.png").convert("RGB")
    # Bản Pillow khác làm lệch vài mức xám ở mép nét; quá mức đó là hình đã khác.
    if old.size != sheet.size or max(high for _, high in ImageChops.difference(old, sheet).getextrema()) > 40:
        bad.append("atlas.png khác bản vẽ từ mã: chạy lại draw_atlas.py")
    return bad


def main():
    sheet = Image.new("RGB", SIZE, (128, 128, 128))
    table = {"faces": {}, "marks": {}, "glyphs": {}}
    x = y = 0
    cell = CELL + 2 * PAD

    def place(kind, name, tile):
        nonlocal x, y
        if x + cell > SIZE[0]:
            x, y = 0, y + cell
        sheet.paste(tile.done(), (x, y))
        table[kind][name] = {"rect": [round(v, 6) for v in ((x + PAD) / SIZE[0], (y + PAD) / SIZE[1], CELL / SIZE[0], CELL / SIZE[1])], "half": round(tile.half, 4)}
        x += cell

    for code, sign in SIGNS.items():
        # Biển có chữ thì game xếp chữ; chỉ vẽ phần hình của nó, nếu có.
        if "layout" in sign and code not in FACES:
            continue
        values = sign.get("value", {}).get("allowed", [None])
        for v in values:
            place("faces", code if v is None else f"{code}/{v}", FACES[code](sign, v))
    for name, (shape, half) in MARKS.items():
        place("marks", name, mark(shape, half))
    # Khe đen trước và giữa các hàng chữ, để mức mipmap nhỏ không lấy nhầm nét của hàng bên cạnh.
    gap = 8
    x, y = 0, y + cell + gap
    font = ImageFont.truetype(FONT, 100)
    cap = -font.getbbox("H", anchor="ls")[1]
    font = ImageFont.truetype(FONT, 100 * CAP * OVER / cap)
    high, edge = round(CAP * LINE), 8
    ImageDraw.Draw(sheet).rectangle((0, y - gap, *SIZE), fill=(0, 0, 0))
    drawn = {}
    for c in glyphs():
        advance = font.getlength(c) / OVER
        wide = math.ceil(advance) + 2 * edge
        if x + wide > SIZE[0]:
            x, y = 0, y + high + gap
        big = Image.new("L", (wide * OVER, high * OVER))
        ImageDraw.Draw(big).text((edge * OVER, (high - CAP * DROP) * OVER), c, fill=255, font=font, anchor="ls")
        drawn[c] = big.resize((wide, high), Image.LANCZOS)
        sheet.paste(Image.merge("RGB", [drawn[c]] * 3), (x, y))
        # Đơn vị là chiều cao chữ hoa: ô rộng `width`, chữ kế tiếp cách `advance`.
        table["glyphs"][c] = {"rect": [round(v, 6) for v in (x / SIZE[0], y / SIZE[1], wide / SIZE[0], high / SIZE[1])], "width": round(wide / CAP, 4), "advance": round(advance / CAP, 4)}
        x += wide
    assert y + high <= SIZE[1], f"ảnh không đủ chỗ: cần {y + high}"
    table["glyph_box"] = {"height": round(high / CAP, 4), "drop": DROP, "edge": round(edge / CAP, 4)}
    bad = check(drawn, table, sheet) if "--check" in sys.argv else []
    if "--check" in sys.argv:
        print("\n".join(bad) if bad else f"{len(drawn)} chữ nằm gọn trong ô, ảnh và bảng tra đúng bản")
        sys.exit(1 if bad else 0)
    (OUT / "tex").mkdir(parents=True, exist_ok=True)
    sheet.save(OUT / "tex/atlas.png", optimize=True)
    (OUT / "atlas.json").write_text(json.dumps(table, ensure_ascii=False, separators=(",", ":")) + "\n")
    print(f"{len(table['faces'])} mặt biển, {len(table['marks'])} hình, {len(table['glyphs'])} chữ, dùng tới hàng {y + high}/{SIZE[1]}")
    if "--sheet" in sys.argv:
        sheet.save(sys.argv[sys.argv.index("--sheet") + 1])


main()
