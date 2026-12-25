# /// script
# dependencies = ["pillow==12.0.0"]
# ///
"""Vẽ hai hình của bộ cài theo biểu trưng và màu của menu (game/ui/logo.gd, menu_theme.gd). Kết quả đã có trong git, chỉ chạy khi sửa hình.

Dùng: uv run installer/draw_art.py
Ra:   installer/welcome.bmp (164x314, cột trái của trang đầu và trang cuối), installer/header.bmp (150x57, góc trên các trang giữa)
"""
import pathlib

from PIL import Image, ImageDraw, ImageFont

HERE = pathlib.Path(__file__).resolve().parent
FONT = HERE.parent / "game/tex/font.ttf"
NAVY, AMBER, WHITE, MUTED = "#0d1a2d", "#f2a71b", "#f4f7fb", "#b3c0d2"
BIG = 4  # vẽ to rồi thu nhỏ cho nét mịn


def logo(draw, x, y, w, dash):
    """Con đường chạy về chân trời, góc trên trái ở (x, y), rộng w."""
    h = w * 62 / 110
    for side in (-1, 1):
        line = [(x + w / 2 + side * w * 0.47, y + h), (x + w / 2 + side * w * 0.2, y + h * 0.05), (x + w / 2 + side * w * 0.06, y + h * 0.05)]
        draw.line(line, fill=AMBER, width=round(w * 0.045), joint="curve")
    for top, bottom, half in ((0.12, 0.27, 0.018), (0.38, 0.6, 0.027), (0.72, 1.0, 0.041)):
        a, b = w * half * 0.7, w * half
        c = x + w / 2
        draw.polygon([(c - a, y + h * top), (c + a, y + h * top), (c + b, y + h * bottom), (c - b, y + h * bottom)], fill=dash)


def save(image, size, name):
    image.resize(size, Image.LANCZOS).save(HERE / name)


welcome = Image.new("RGB", (164 * BIG, 314 * BIG), NAVY)
draw = ImageDraw.Draw(welcome)
logo(draw, 27 * BIG, 92 * BIG, 110 * BIG, WHITE)
draw.text((82 * BIG, 188 * BIG), "CarSML", font=ImageFont.truetype(FONT, 27 * BIG), fill=WHITE, anchor="mm")
draw.text((82 * BIG, 214 * BIG), "Lái ô tô Việt Nam", font=ImageFont.truetype(FONT, 12 * BIG), fill=MUTED, anchor="mm")
save(welcome, (164, 314), "welcome.bmp")

header = Image.new("RGB", (150 * BIG, 57 * BIG), "white")
logo(ImageDraw.Draw(header), 62 * BIG, 9 * BIG, 70 * BIG, NAVY)
save(header, (150, 57), "header.bmp")
