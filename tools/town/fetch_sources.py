# /// script
# dependencies = []
# ///
"""Tải ảnh bề mặt (Poly Haven, CC0) và phông chữ (Google Fonts, OFL) để dựng ảnh cho khu phố.

Dùng: python3 tools/town/fetch_sources.py [thư mục]   (mặc định ~/opt/carsml-town, đổi bằng TOWN_SRC)
Phông chữ chỉ dùng để vẽ ra ảnh biển hiệu, không phát hành kèm game.
"""
import json
import os
import pathlib
import sys
import urllib.request

OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else os.environ.get("TOWN_SRC", "~/opt/carsml-town")).expanduser()
SURFACES = ["white_plaster_02", "worn_mossy_plasterwall", "concrete_layers_02", "long_white_tiles", "corrugated_iron_02", "roof_09",
            "square_concrete_pavers", "concrete_floor_worn_001", "japanese_hackberry_bark", "terrazzo_tiles", "brick_wall_006"]
FONTS = ["lobster/Lobster-Regular", "anton/Anton-Regular", "pacifico/Pacifico-Regular", "bungee/Bungee-Regular", "patrickhand/PatrickHand-Regular",
         "paytoneone/PaytoneOne-Regular", "bevietnampro/BeVietnamPro-ExtraBold", "bevietnampro/BeVietnamPro-Bold",
         "sairacondensed/SairaCondensed-Bold", "sigmarone/SigmarOne-Regular", "chonburi/Chonburi-Regular", "yesevaone/YesevaOne-Regular",
         "alfaslabone/AlfaSlabOne-Regular", "coiny/Coiny-Regular"]


def get(url):
    request = urllib.request.Request(url, headers={"User-Agent": "asset-fetch"})
    return urllib.request.urlopen(request, timeout=60).read()


def save(path, url):
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(get(url))
        print(path)


for name in SURFACES:
    if all((OUT / f"tex/{name}-{k}.jpg").exists() for k in ("col", "nor", "rough")):
        continue
    files = json.loads(get(f"https://api.polyhaven.com/files/{name}"))
    for key, short in (("Diffuse", "col"), ("nor_gl", "nor"), ("Rough", "rough")):
        save(OUT / f"tex/{name}-{short}.jpg", files[key]["1k"]["jpg"]["url"])
for font in FONTS:
    save(OUT / "fonts" / (font.split("/")[1] + ".ttf"), f"https://raw.githubusercontent.com/google/fonts/main/ofl/{font}.ttf")
