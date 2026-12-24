"""Bảng nhân vật và kích thước xe máy: chỉ có số liệu, không có mã dựng. person.py, motion.py, bikes.py cùng đọc file này.

Trục trong Blender: mặt người và đầu xe hướng -Y, tay trái ở +X, Z lên trên, mét. Xuất GLB rồi thì mặt hướng +Z như xe giao thông.
"""

# Vải: ("flat", màu) một màu; ("image",) ảnh gốc; ("flower"|"stripe", màu nền, màu hoa văn) hoa văn tự vẽ, chiếu theo hình.
# `tint`: phần này nằm ở vật liệu `Shirt`, ảnh trắng xám, màu là albedo_color. `z`: chỉ lấy mảnh lưới nằm trên hay dưới của bộ đồ.
JEANS = {"asset": "clothes/male_casualsuit03", "z": "low", "cloth": ("image",), "tris": 1500}
JEANS_F = {"asset": "clothes/female_casualsuit01", "z": "low", "cloth": ("image",), "tris": 1500}
WOOL = "clothes/toigo_wool_pants"


def trousers(color):
    return {"asset": WOOL, "cloth": ("flat", color), "tris": 1500}


# Màu áo người chơi thấy lúc chưa đổi; bốn màu để đổi nằm ở SHIRTS.
SHIRTS = {"trang": "e4e3dc", "xanh_duong": "4a6f9e", "do_gach": "9c4438", "xanh_reu": "5d6b4c"}
PAINTS = {"do": "9d1519", "trang": "d6d7d6", "den": "17181b", "xanh": "1f4480"}

CAST = {
    # Đi bộ.
    "nguoi_nam_tre": {
        "body": {"gender": 1.0, "age": 0.52, "muscle": 0.55, "weight": 0.48, "height": 0.52}, "skin": "young_asian_male",
        "parts": [{"asset": "clothes/namuhekam_male_polo_shirt", "cloth": ("flat", "ffffff"), "tint": True, "tris": 1900}, JEANS,
                  {"asset": "clothes/shoes05", "cloth": ("flat", "c9c8c4"), "tris": 900}],
        "hair": ("short02", "1a1614"), "shirt": "4a6f9e", "walk": (1.25, 1.65)},
    "nguoi_nu_tre": {
        "body": {"gender": 0.0, "age": 0.5, "muscle": 0.45, "weight": 0.45, "height": 0.62}, "skin": "young_asian_female",
        "parts": [{"asset": "clothes/female_casualsuit01", "z": "high", "cloth": ("flat", "ffffff"), "tint": True, "tris": 1800}, JEANS_F,
                  {"asset": "clothes/toigo_ballet_flats", "cloth": ("flat", "3a3230"), "tris": 700}],
        "hair": ("ponytail01", "1c1512"), "shirt": "e4e3dc", "walk": (1.15, 1.5)},
    "nguoi_ong": {
        "body": {"gender": 1.0, "age": 0.86, "muscle": 0.4, "weight": 0.42, "height": 0.42}, "skin": "old_asian_male", "skin_color": 0.62,
        "parts": [{"asset": "clothes/male_casualsuit03", "z": "high", "cloth": ("flat", "ffffff"), "tint": True, "tris": 2000}, trousers("4a4640"),
                  {"asset": "clothes/shoes04", "cloth": ("image",), "tris": 900}, {"asset": "clothes/fedora01", "cloth": ("flat", "6b6353"), "tris": 600}],
        "hair": ("short04", "8d8a86"), "shirt": "b9b6a4", "walk": (0.8, 1.15), "stoop": 9.0},
    "nguoi_ba": {
        "body": {"gender": 0.0, "age": 0.84, "muscle": 0.4, "weight": 0.52, "height": 0.42}, "skin": "old_asian_female",
        "parts": [{"asset": "clothes/female_casualsuit01", "z": "high", "cloth": ("flower", "ffffff", "6d5a63"), "tint": True, "tris": 1800},
                  {"asset": "clothes/toigo_harem_pants", "cloth": ("flower", "6f5a78", "d9c9b8"), "tris": 1700},
                  {"asset": "clothes/toigo_mj_cloth_shoes", "cloth": ("flat", "2c2624"), "tris": 700}],
        "hair": ("ponytail01", "9a9691"), "shirt": "8d7599", "extra": ["non_la"], "walk": (0.75, 1.05), "stoop": 13.0},
    "nguoi_hoc_sinh": {
        "body": {"gender": 1.0, "age": 0.27, "muscle": 0.45, "weight": 0.42, "height": 0.5}, "skin": "young_asian_male",
        "parts": [{"asset": "clothes/namuhekam_male_polo_shirt", "cloth": ("flat", "ffffff"), "tint": True, "tris": 1900}, trousers("1f2a44"),
                  {"asset": "clothes/shoes05", "cloth": ("flat", "d6d4ce"), "tris": 900}],
        "hair": ("short02", "17120f"), "shirt": "eeeeea", "extra": ["ba_lo"], "walk": (1.15, 1.6)},
    "nguoi_co": {
        "body": {"gender": 0.0, "age": 0.64, "muscle": 0.45, "weight": 0.55, "height": 0.58}, "skin": "middleage_asian_female",
        "parts": [{"asset": "clothes/female_elegantsuit01", "z": "high", "cloth": ("flat", "ffffff"), "tint": True, "tris": 2000},
                  trousers("2b2a2e"), {"asset": "clothes/toigo_flats", "cloth": ("flat", "5a4136"), "tris": 700},
                  {"asset": "clothes/aethelraed_unraed_cloche_hat", "cloth": ("flat", "b7a78a"), "tris": 600}],
        "hair": ("ponytail01", "201a18"), "shirt": "9c4438", "longer": 0.05, "walk": (1.0, 1.4), "stoop": 3.0},
    # Đi xe máy: lái hoặc ngồi sau.
    "lai_nam": {
        "body": {"gender": 1.0, "age": 0.58, "muscle": 0.5, "weight": 0.52, "height": 0.5}, "skin": "middleage_asian_male",
        "parts": [{"asset": "clothes/male_casualsuit03", "z": "high", "cloth": ("flat", "ffffff"), "tint": True, "tris": 2000}, trousers("33343a"),
                  {"asset": "clothes/shoes04", "cloth": ("image",), "tris": 900}],
        "hair": ("short04", "1a1614"), "shirt": "4a6f9e", "extra": ["mu_bao_hiem"], "longer": 0.05, "helmet": "d8d8d4", "rides": True},
    "lai_nu": {
        "body": {"gender": 0.0, "age": 0.52, "muscle": 0.45, "weight": 0.46, "height": 0.62}, "skin": "young_asian_female",
        "parts": [{"asset": "clothes/female_elegantsuit01", "z": "high", "cloth": ("flat", "ffffff"), "tint": True, "tris": 2000}, JEANS_F,
                  {"asset": "clothes/toigo_ballet_flats", "cloth": ("flat", "57463f"), "tris": 700}],
        "hair": ("ponytail01", "1c1512"), "shirt": "9c4438", "extra": ["mu_bao_hiem", "khau_trang"], "longer": 0.09, "helmet": "7d2a3a", "rides": True},
}

# Nét mặt chung, tham số có sẵn của MakeHuman (0 tới 1); người nào cần khác thì thêm `face`.
FACE = {
    "expression/units/asian/eyebrows-left-inner-up": 0.8, "expression/units/asian/eyebrows-right-inner-up": 0.8, "eyebrows/eyebrows-trans-up": 0.2,
    "expression/units/asian/eye-left-opened-up": 0.12, "expression/units/asian/eye-right-opened-up": 0.12,
    "expression/units/asian/mouth-corner-puller": 0.12, "expression/units/asian/mouth-compression": 0.3, "mouth/mouth-angles-up": 0.25}

# Kích thước xe dùng chung cho lưới xe và dáng ngồi: (y, z) hay (x, y, z), gốc trên mặt đất ở giữa hai trục bánh.
BIKES = {
    "xe_so": {
        "wheel": 0.29, "tire": (0.036, 0.042), "front": -0.625, "rear": 0.615,
        # Trục lái đi qua điểm này, nghiêng về sau chừng này độ.
        "steer_at": (-0.36, 0.86), "rake": 26.0, "grip": (0.305, -0.215, 1.015),
        "seat": (0.17, 0.765), "peg": (0.215, 0.03, 0.30), "back_seat": (0.52, 0.80), "back_peg": (0.20, 0.36, 0.37)},
    "xe_ga": {
        "wheel": 0.262, "tire": (0.045, 0.05), "front": -0.64, "rear": 0.60,
        "steer_at": (-0.40, 0.86), "rake": 25.0, "grip": (0.31, -0.235, 1.02),
        "seat": (0.175, 0.765), "peg": (0.125, -0.16, 0.315), "back_seat": (0.55, 0.80), "back_peg": (0.21, 0.40, 0.33)},
}
# Góc lái hết tầm của clip `lai_*`, độ.
STEER = 30.0
NEAR_LIMIT, FAR_LIMIT = 12000, 1500
