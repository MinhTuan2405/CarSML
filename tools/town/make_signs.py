# /// script
# dependencies = ["pillow"]
# ///
"""Vẽ tấm ảnh biển hiệu của khu phố và bảng tra vị trí từng biển.

Dùng: uv run tools/town/make_signs.py   (chạy fetch_sources.py trước)
Ra: game/world/town/tex/signs.webp   4096 x 4096
    game/world/town/signs.json       {"loại": [{"text", "shop", "rect": [x, y, rộng, cao]}]}, rect tính bằng phần của ảnh
Tên hiệu, tên phố, số điện thoại đều tự đặt: đầu số 024.0000 không có thật.
"""
import json
import os
import pathlib
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
FONTS = pathlib.Path(os.environ.get("TOWN_SRC", "~/opt/carsml-town")).expanduser() / "fonts"
SIZE = 4096
rng = random.Random(9)
sheet = Image.new("RGBA", (SIZE, SIZE), (128, 128, 128, 255))
table = {}

SANS, BOLD, LOBSTER, ANTON, PACIFICO, BUNGEE, HAND, PAYTONE, SAIRA, SIGMAR, CHONBURI, YESEVA, SLAB, COINY = (
    "BeVietnamPro-ExtraBold", "BeVietnamPro-Bold", "Lobster-Regular", "Anton-Regular", "Pacifico-Regular", "Bungee-Regular", "PatrickHand-Regular",
    "PaytoneOne-Regular", "SairaCondensed-Bold", "SigmarOne-Regular", "Chonburi-Regular", "YesevaOne-Regular", "AlfaSlabOne-Regular", "Coiny-Regular")
RED, YELLOW, WHITE, BLUE, GREEN, DARK, CREAM, ORANGE, BROWN, PINK, TEAL, NAVY = (
    "#c4161c", "#ffd91a", "#ffffff", "#0b4ea2", "#0c7a3d", "#1c1a18", "#f5ead0", "#e8641b", "#4a2a18", "#d63a78", "#0d8a8f", "#12264d")

# [loại cửa hàng, dòng chính, dòng phụ, nền, chữ, chữ phụ, phông]
BOARDS = [
    ["an", "PHỞ BÒ HƯƠNG QUÊ", "Tái · Chín · Nạm · Gầu — Mở cửa từ 6 giờ sáng", RED, YELLOW, WHITE, SANS],
    ["an", "Bún Chả Ngõ Nhỏ", "Bún chả · Nem rán · Bia hơi", "#f3c623", RED, DARK, LOBSTER],
    ["an", "CƠM BÌNH DÂN CÔ TƯ", "Cơm phần · Cơm văn phòng · Nhận đặt suất", GREEN, WHITE, YELLOW, SANS],
    ["an", "BÁNH MÌ PATÊ BÀ SÁU", "Nóng giòn — Trứng, chả, thịt nướng", YELLOW, RED, DARK, SIGMAR],
    ["an", "Bún Bò Huế Cô Hạnh", "Giò heo · Chả cua · Bò tái", "#8f1d14", "#ffe9a8", WHITE, YESEVA],
    ["an", "XÔI CHÈ CÔ MÂY", "Xôi xéo · Xôi gà · Chè bưởi · Chè thập cẩm", PINK, WHITE, YELLOW, PAYTONE],
    ["an", "LẨU GÀ LÁ É ĐỒI SIM", "Đặt bàn 024.0000.118", "#23402a", "#f7d774", WHITE, CHONBURI],
    ["an", "HỦ TIẾU MÌ GIA ĐÌNH", "Hủ tiếu · Mì hoành thánh · Bánh bao", WHITE, RED, BLUE, SLAB],
    ["ca_phe", "Cà Phê Góc Phố", "cà phê phin · trà đá · sinh tố", BROWN, CREAM, "#e0b36a", PACIFICO],
    ["ca_phe", "cà phê MỘT CHÚT NẮNG", "từ 7:00 đến 22:30", "#e9e1d2", "#3c5a46", BROWN, YESEVA],
    ["ca_phe", "TRÀ CHANH SÂN GẠCH", "trà chanh · nước mía · hạt hướng dương", "#f4d23a", "#1d5c2f", RED, COINY],
    ["ca_phe", "Cà Phê Mái Hiên", "rang xay tại chỗ", "#24211e", "#e8c48a", WHITE, LOBSTER],
    ["ca_phe", "TRÀ SỮA MÂY TRÔI", "giao tận nơi 024.0000.126", "#f6c9d3", "#7a2948", DARK, COINY],
    ["tap_hoa", "TẠP HÓA CÔ BA", "Bánh kẹo · Nước ngọt · Gạo · Mắm muối", BLUE, YELLOW, WHITE, SANS],
    ["tap_hoa", "TẠP HÓA HẠNH PHÚC", "Bán buôn, bán lẻ — có giao hàng", RED, WHITE, YELLOW, PAYTONE],
    ["tap_hoa", "ĐẠI LÝ GẠO BẮC HƯƠNG", "Gạo tám · Gạo nếp · Trứng gà ta", GREEN, YELLOW, WHITE, SAIRA],
    ["tap_hoa", "Siêu Thị Mini Đầu Ngõ", "Mở cửa 6:30 – 22:00", WHITE, GREEN, RED, SANS],
    ["tap_hoa", "ĐỒ KHÔ BÀ LÝ", "Miến dong · Măng khô · Mộc nhĩ · Nấm hương", "#7c1f16", YELLOW, WHITE, ANTON],
    ["thuoc", "NHÀ THUỐC MINH TÂM", "Bán thuốc theo đơn — Đo huyết áp miễn phí", "#0a8f4b", WHITE, WHITE, SANS],
    ["thuoc", "Nhà Thuốc Lá Xanh", "Dược sĩ tư vấn 024.0000.133", WHITE, "#0a7d44", BLUE, SANS],
    ["thuoc", "QUẦY THUỐC SỐ 27", "Thuốc tân dược · Dụng cụ y tế", "#1572b8", WHITE, YELLOW, SAIRA],
    ["sua_xe", "SỬA XE MÁY ANH TƯ", "Thay dầu · Vá săm · Rửa xe — 024.0000.141", YELLOW, RED, DARK, ANTON],
    ["sua_xe", "SỬA CHỮA XE MÁY HÙNG", "Phụ tùng · Ắc quy · Lốp các loại", BLUE, WHITE, YELLOW, SAIRA],
    ["sua_xe", "RỬA XE – VÁ LỐP", "Ô tô · Xe máy · Làm cả ngày lễ", WHITE, BLUE, RED, ANTON],
    ["vat_lieu", "VẬT LIỆU XÂY DỰNG ĐẠI PHÁT", "Xi măng · Sắt thép · Gạch ốp lát", ORANGE, WHITE, YELLOW, SAIRA],
    ["vat_lieu", "SƠN – ĐIỆN NƯỚC HẢI YẾN", "Ống nhựa · Bóng đèn · Khóa cửa", WHITE, RED, BLUE, SAIRA],
    ["vat_lieu", "NHÔM KÍNH TIẾN ĐẠT", "Cửa cuốn · Cửa nhôm · Lan can inox", "#c9ced2", NAVY, RED, SANS],
    ["vat_lieu", "KIM KHÍ TỔNG HỢP", "Đinh vít · Dụng cụ cầm tay · Khóa", "#1f3f77", YELLOW, WHITE, ANTON],
    ["thoi_trang", "Thời Trang Bống", "Váy đầm · Đồ công sở", "#f7e7e4", PINK, DARK, PACIFICO],
    ["thoi_trang", "GIÀY DÉP HỒNG NGỌC", "Hàng mới về — Giảm giá cuối mùa", "#2a2a2c", "#ffce3a", WHITE, YESEVA],
    ["thoi_trang", "MAY ĐO ÁO DÀI THU HÀ", "Nhận may gấp trong tuần", "#6d1631", "#f3d9a4", WHITE, CHONBURI],
    ["thoi_trang", "VẢI SỢI PHƯƠNG LIÊN", "Lụa · Cotton · Rèm cửa", "#eadfca", "#8a2b1f", DARK, SLAB],
    ["dich_vu", "CẮT TÓC NAM ÚT", "Cạo mặt · Gội đầu · Lấy ráy tai", WHITE, BLUE, RED, SAIRA],
    ["dich_vu", "Hair Salon Mai Lan", "Cắt · Uốn · Nhuộm · Hấp dầu", "#1d1d22", "#ff8db4", WHITE, LOBSTER],
    ["dich_vu", "GIẶT LÀ NHANH 24H", "Nhận và trả tại nhà 024.0000.152", TEAL, WHITE, YELLOW, SANS],
    ["dich_vu", "PHOTOCOPY – IN MÀU", "Đóng sách · Ảnh thẻ lấy ngay", "#fff3b0", BLUE, RED, SAIRA],
    ["dich_vu", "NHA KHOA NỤ CƯỜI PHỐ", "Khám và tư vấn miễn phí", "#e8f3f8", "#0f6ea8", ORANGE, SANS],
    ["dich_vu", "SỬA ĐIỆN THOẠI NAM ANH", "Thay màn hình · Ép kính · Lấy liền", "#d81f26", WHITE, YELLOW, SANS],
    ["dich_vu", "KÍNH MẮT PHỐ NHỎ", "Đo mắt miễn phí", "#0e3d78", WHITE, "#8fd0ff", SANS],
    ["dich_vu", "VĂN PHÒNG PHẨM BÚT MỰC", "Sách vở · Đồ dùng học sinh", "#2f8f3a", WHITE, YELLOW, PAYTONE],
    ["dich_vu", "HOA TƯƠI NGỌC LAN", "Hoa cưới · Lẵng hoa · Điện hoa", "#f9eef2", "#b3245c", GREEN, LOBSTER],
    ["dich_vu", "ĐIỆN MÁY QUANG VINH", "Quạt · Nồi cơm · Bếp từ — Sửa tại nhà", "#ffcc00", "#b01116", NAVY, ANTON],
    ["dich_vu", "TRUNG TÂM NGOẠI NGỮ SAO MAI", "Tiếng Anh · Tiếng Nhật · Luyện thi", "#143f86", WHITE, YELLOW, SAIRA],
    ["dich_vu", "CẦM ĐỒ – ĐỔI SIM THẺ", "Thủ tục nhanh gọn", "#fbe21d", "#c0121a", BLUE, ANTON],
    ["dich_vu", "ĐỒ GỖ NỘI THẤT MỘC AN", "Giường tủ · Bàn ghế · Đóng theo yêu cầu", "#5a3218", "#f3d79a", WHITE, SLAB],
    ["dich_vu", "CHIM CẢNH – CÁ CẢNH THANH", "Lồng chim · Thức ăn · Bể cá", "#0c6f7c", "#ffe14d", WHITE, PAYTONE],
]
# Biển vẫy treo vuông góc với mặt nhà: [loại, các dòng, nền, chữ, phông]
BLADES = [
    ["an", ["PHỞ", "BÒ"], RED, YELLOW, SANS], ["an", ["BÚN", "CHẢ"], YELLOW, RED, SIGMAR], ["an", ["CƠM", "PHỞ"], GREEN, WHITE, SANS],
    ["an", ["BIA", "HƠI"], "#f0b81c", "#7a1a10", ANTON], ["an", ["BÁNH", "MÌ"], ORANGE, WHITE, SIGMAR], ["ca_phe", ["Cà", "phê"], BROWN, CREAM, PACIFICO],
    ["ca_phe", ["CÀ", "PHÊ"], "#1e4a34", "#ffe2a0", SANS], ["ca_phe", ["TRÀ", "SỮA"], PINK, WHITE, COINY], ["tap_hoa", ["TẠP", "HÓA"], BLUE, YELLOW, SANS],
    ["tap_hoa", ["GẠO", "NGON"], GREEN, YELLOW, SAIRA], ["thuoc", ["+", "THUỐC"], "#0a8f4b", WHITE, SANS], ["thuoc", ["+", "NHÀ", "THUỐC"], WHITE, "#0a8f4b", SANS],
    ["sua_xe", ["SỬA", "XE"], YELLOW, RED, ANTON], ["sua_xe", ["RỬA", "XE"], BLUE, WHITE, ANTON], ["vat_lieu", ["SƠN", "NƯỚC"], ORANGE, WHITE, SAIRA],
    ["vat_lieu", ["KHÓA", "CỬA"], NAVY, YELLOW, SAIRA], ["thoi_trang", ["ÁO", "DÀI"], "#6d1631", "#f3d9a4", CHONBURI], ["thoi_trang", ["GIÀY", "DÉP"], DARK, YELLOW, YESEVA],
    ["dich_vu", ["CẮT", "TÓC"], WHITE, BLUE, SANS], ["dich_vu", ["GIẶT", "LÀ"], TEAL, WHITE, SANS], ["dich_vu", ["IN", "MÀU"], "#fff3b0", RED, SAIRA],
    ["dich_vu", ["NHÀ", "NGHỈ"], "#7a1d6d", YELLOW, SANS], ["dich_vu", ["KÍNH", "MẮT"], "#0e3d78", WHITE, SANS], ["dich_vu", ["HOA", "TƯƠI"], WHITE, PINK, LOBSTER],
]
STREETS = ["PHỐ CÂY SẤU", "PHỐ BẾN GẠO", "PHỐ HÀNG MÂY TRE", "NGÕ 12 CÂY SẤU", "PHỐ ĐỒNG CAU", "PHỐ LÒ GỐM", "PHỐ VƯỜN DÂU", "PHỐ GIẾNG ĐÁ"]
# Chữ phun sơn, tờ rơi dán tường, dán cột.
STENCILS = ["KHOAN CẮT\nBÊ TÔNG\n024.0000.165", "CHO THUÊ\nNHÀ\n024.0000.171", "THÔNG TẮC\nBỂ PHỐT\n024.0000.187", "KHÔNG ĐỂ XE\nTRƯỚC CỬA", "CẤM ĐỔ RÁC", "TUYỂN\nNHÂN VIÊN\nBÁN HÀNG"]


def font(name, size):
    return ImageFont.truetype(str(FONTS / f"{name}.ttf"), size)


def fit(text, name, width, height):
    """Cỡ chữ lớn nhất để cả dòng nằm trong khung, tính cả dấu."""
    size = 400
    box = font(name, size).getbbox(text)
    size = int(size * min(width / (box[2] - box[0]), height / (box[3] - box[1])))
    return font(name, size)


def write(d, text, name, box, fill, stroke=None):
    x0, y0, x1, y1 = box
    f = fit(text, name, x1 - x0, y1 - y0)
    b = f.getbbox(text)
    at = ((x0 + x1 - b[2] + b[0]) / 2 - b[0], (y0 + y1 - b[3] + b[1]) / 2 - b[1])
    if stroke:
        d.text(at, text, font=f, fill=stroke, stroke_width=max(2, f.size // 22), stroke_fill=stroke)
    d.text(at, text, font=f, fill=fill)


def mix(a, b, t):
    a, b = (tuple(int(c[i:i + 2], 16) for i in (1, 3, 5)) for c in (a, b))
    return tuple(int(p + (q - p) * t) for p, q in zip(a, b))


def worn(im, amount):
    """Bạc màu, vệt nước chảy và bụi ở mép dưới, để biển không mới tinh."""
    w, h = im.size
    small = Image.new("L", (max(4, w // 26), 5))
    small.putdata([rng.randint(0, 255) for _ in range(small.width * 5)])
    streak = small.resize((w, h), Image.BICUBIC).point(lambda v: int(max(0, v - 120) * amount))
    im = Image.composite(Image.new("RGB", (w, h), (116, 104, 88)), im, streak)
    return Image.blend(im, Image.new("RGB", (w, h), (188, 180, 166)), rng.uniform(0.0, 0.14))


def place(kind, im, x, y, text, shop=""):
    sheet.paste(im, (x, y))
    # Chừa 2 điểm ảnh mỗi bên để ảnh thu nhỏ không lẫn màu của biển kề.
    rect = [(x + 2) / SIZE, (y + 2) / SIZE, (im.width - 4) / SIZE, (im.height - 4) / SIZE]
    table.setdefault(kind, []).append({"text": text, "shop": shop, "rect": [round(v, 6) for v in rect]})


def icon(d, shop, cx, cy, r, color, back):
    """Hình nhỏ ở đầu biển, vẽ bằng nét đơn giản."""
    def e(x0, y0, x1, y1, **k):
        d.ellipse([cx + x0 * r, cy + y0 * r, cx + x1 * r, cy + y1 * r], **k)

    def q(x0, y0, x1, y1, **k):
        d.rectangle([cx + x0 * r, cy + y0 * r, cx + x1 * r, cy + y1 * r], **k)
    line = max(3, int(r * 0.12))
    if shop == "an":  # tô phở và đôi đũa
        d.pieslice([cx - r, cy - r * 0.9, cx + r, cy + r * 0.9], 0, 180, fill=color)
        q(-0.45, 0.8, 0.45, 0.95, fill=color)
        for k in (0.0, 0.22):
            d.line([cx + (0.1 + k) * r, cy - 0.05 * r, cx + (0.75 + k) * r, cy - 0.95 * r], fill=color, width=line)
    elif shop == "ca_phe":  # cốc và khói
        d.rounded_rectangle([cx - 0.75 * r, cy - 0.2 * r, cx + 0.45 * r, cy + 0.85 * r], int(r * 0.25), fill=color)
        e(0.25, -0.05, 0.95, 0.55, outline=color, width=line)
        for k in (-0.45, -0.15, 0.15):
            d.arc([cx + (k - 0.14) * r, cy - 0.95 * r, cx + (k + 0.14) * r, cy - 0.35 * r], 60, 300, fill=color, width=line)
    elif shop == "thuoc":
        q(-0.3, -0.9, 0.3, 0.9, fill=color)
        q(-0.9, -0.3, 0.9, 0.3, fill=color)
    elif shop == "sua_xe":  # bánh xe
        e(-0.95, -0.95, 0.95, 0.95, outline=color, width=line * 2)
        e(-0.25, -0.25, 0.25, 0.25, fill=color)
        for k in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            d.line([cx, cy, cx + k[0] * r * 0.85, cy + k[1] * r * 0.85], fill=color, width=line)
    elif shop == "tap_hoa":  # giỏ hàng
        d.polygon([(cx - 0.9 * r, cy - 0.1 * r), (cx + 0.9 * r, cy - 0.1 * r), (cx + 0.65 * r, cy + 0.85 * r), (cx - 0.65 * r, cy + 0.85 * r)], fill=color)
        d.arc([cx - 0.6 * r, cy - 0.95 * r, cx + 0.6 * r, cy + 0.75 * r], 180, 360, fill=color, width=line)
    elif shop == "vat_lieu":  # hàng gạch
        for i, row in enumerate((-0.8, -0.2, 0.4)):
            for k in (-1, -0.32, 0.36):
                x = k + (0.16 if i % 2 else 0)
                q(x, row, x + 0.6, row + 0.5, fill=color)
    else:  # hoa tám cánh
        import math
        for k in range(8):
            a = k * math.pi / 4
            e(math.cos(a) * 0.6 - 0.32, math.sin(a) * 0.6 - 0.32, math.cos(a) * 0.6 + 0.32, math.sin(a) * 0.6 + 0.32, fill=color)
        e(-0.3, -0.3, 0.3, 0.3, fill=back)


def board(row, w=1024, h=208):
    shop, main, sub, back, ink, second, name = row
    k = 2
    w, h = w * k, h * k
    im = Image.new("RGB", (w, h), back)
    d = ImageDraw.Draw(im)
    style = rng.randrange(4)
    if style == 0:  # nền chuyển màu
        for y in range(h):
            d.line([0, y, w, y], fill=mix(back if back.startswith("#") else "#888888", "#000000", 0.28 * y / h))
    elif style == 1:  # dải màu dưới
        d.rectangle([0, h * 0.7, w, h], fill=mix(back, "#000000", 0.35) if ink != DARK else mix(back, "#ffffff", 0.4))
    elif style == 2:  # khung viền
        d.rectangle([14, 14, w - 15, h - 15], outline=ink, width=8)
    left = 40
    if rng.random() < 0.72:
        r = h * 0.3
        icon(d, shop, 60 + r, h * 0.46, r, ink, back)
        left = 60 + 2 * r + 50
    write(d, main, name, (left, h * 0.1, w - 50, h * 0.66), ink, stroke=mix(back, "#000000", 0.45) if ink in (YELLOW, WHITE) else None)
    write(d, sub, SAIRA, (left + 30, h * 0.73, w - 80, h * 0.92), second)
    return worn(im.resize((w // k, h // k), Image.LANCZOS), rng.uniform(0.25, 0.75))


def blade(row, w=248, h=376):
    shop, lines, back, ink, name = row
    k = 2
    w, h = w * k, h * k
    im = Image.new("RGB", (w, h), back)
    d = ImageDraw.Draw(im)
    d.rectangle([10, 10, w - 11, h - 11], outline=ink, width=8)
    top = 30
    if lines[0] == "+":
        icon(d, "thuoc", w / 2, h * 0.24, w * 0.24, ink, back)
        lines, top = lines[1:], h * 0.46
    step = (h - 30 - top) / len(lines)
    for i, text in enumerate(lines):
        write(d, text, name, (34, top + i * step + step * 0.08, w - 34, top + (i + 1) * step - step * 0.08), ink)
    return worn(im.resize((w // k, h // k), Image.LANCZOS), rng.uniform(0.2, 0.6))


def street(text, w=512, h=160):
    """Biển tên phố: nền xanh lam, viền trắng, chữ trắng."""
    im = Image.new("RGB", (w, h), "#0a3f94")
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([6, 6, w - 7, h - 7], 14, outline="white", width=5)
    write(d, text, BOLD, (34, 38, w - 34, h - 38), "white")
    return im


def number(text, w=128, h=84):
    im = Image.new("RGB", (w, h), "#0a3f94")
    d = ImageDraw.Draw(im)
    d.rectangle([4, 4, w - 5, h - 5], outline="white", width=3)
    write(d, text, SAIRA, (18, 16, w - 18, h - 16), "white")
    return im


def stencil(text, i, w=248, h=168):
    paper = ["#e9e4d6", "#f3e36b", "#e8e8e8"][i % 3]
    im = Image.new("RGB", (w, h), paper)
    d = ImageDraw.Draw(im)
    lines = text.split("\n")
    for k, t in enumerate(lines):
        write(d, t, SAIRA, (14, 10 + k * (h - 20) / len(lines), w - 14, 10 + (k + 0.86) * (h - 20) / len(lines)), ["#1a2a6b", "#b01116", "#222222"][i % 3])
    return worn(im, 0.7)


def flag(w=384, h=256):
    import math
    im = Image.new("RGB", (w * 2, h * 2), "#d3121b")
    c, r = (w, h), h * 0.6
    pts = [(c[0] + math.sin(k * math.pi / 5) * (r if k % 2 == 0 else r * 0.382), c[1] - math.cos(k * math.pi / 5) * (r if k % 2 == 0 else r * 0.382)) for k in range(10)]
    ImageDraw.Draw(im).polygon(pts, fill="#ffdd00")
    return im.resize((w, h), Image.LANCZOS)


assert len({b[1] for b in BOARDS}) == len(BOARDS)
for i, row in enumerate(BOARDS):
    place("board", board(row), i % 4 * 1024, i // 4 * 208, row[1], row[0])
y = -(-len(BOARDS) // 4) * 208
for i, row in enumerate(BLADES):
    place("blade", blade(row), i % 16 * 256, y + i // 16 * 384, " ".join(row[1]), row[0])
y += -(-len(BLADES) // 16) * 384
for i, text in enumerate(STREETS):
    place("street", street(text), i * 512, y, text)
y += 160
for i, text in enumerate(STENCILS):
    place("poster", stencil(text, i), i * 256, y, text.replace("\n", " "))
place("flag", flag(), 6 * 256, y, "Quốc kỳ")
y += 260
for i in range(64):
    place("number", number(str(1 + i) if i % 5 else f"{1 + i}A"), i % 32 * 128, y + i // 32 * 88, str(1 + i) if i % 5 else f"{1 + i}A")
y += 2 * 88
assert y <= SIZE, y
out = ROOT / "game/world/town"
sheet.convert("RGB").save(out / "tex/signs.webp", quality=88, method=6)
(out / "signs.json").write_text(json.dumps(table, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
print("cao tới", y, "|", {k: len(v) for k, v in table.items()}, "|", (out / "tex/signs.webp").stat().st_size // 1024, "KB")
