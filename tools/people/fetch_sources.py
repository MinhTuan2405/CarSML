"""Tải nguồn dựng người: MPFB (MakeHuman cho Blender) và các gói quần áo, tóc, da của MakeHuman Community, đều CC0.

Dùng: python3 -I tools/people/fetch_sources.py [thư mục]      (mặc định ~/opt/objaverse/makehuman, cạnh model xe của fetch_models.py)
File nào có rồi và đúng checksum thì không tải lại. Checksum sai thì dừng: nguồn đã đổi, phải xem lại giấy phép và hình trước khi sửa số ở đây.
"""
import concurrent.futures
import hashlib
import pathlib
import sys
import urllib.request
import zipfile

PACKS = "https://files.makehumancommunity.org/asset_packs/{0}/{0}_cc0.zip"
MPFB_SHA = "c075b3e9b94b8e5556a5f03f4653602d02ea306de08126e8f55ed6dee28a2dad"
# tên -> [địa chỉ, sha256]. MPFB 2.0.18: mã nguồn GPL-3.0, chỉ dùng làm công cụ lúc dựng; lưới, xương, trọng số nó kèm theo là CC0.
SOURCES = {"mpfb-2.0.18": [f"https://extensions.blender.org/download/sha256:{MPFB_SHA}/add-on-mpfb-v2.0.18.zip", MPFB_SHA]}
CHECKSUMS = {
    "makehuman_system_assets": "b542127a8e25547c7c29c19f2d1d2adb9a664c80396ecd694095dbc8028a0107",
    "shirts01": "a5a723b0e84a109bb190fcfeac7f1de4138d875da3e30fe5b3340eac9f38bcd3",
    "pants01": "e4e0ec60db34f279be291a83cfd7b342a7c5cf09bb7676682a5f39f4f6ac4ad9",
    "shoes01": "ded3f70428505eabbf1f6d7b5f61196a7366ef20757103d276ad0ed336c35ada",
    "hats01": "97b70d7bd90e74ee87a49faeb7c4a1b2762b311902974db575851daaae05b50e",
    "hats02": "838b9b51ba31d27f21198ad4506eb9b23e1c03eb246fe68f26da99e26b40e1aa",
    "hair01": "49445d69848a313ec41a9970f6a0fe4bcf925c9f1c6ef40a76f119c2e07940c9",
    "skirts01": "293fa0c15e28e8dcea8dfff20cae31aa4b0d1268a6e6ba0a53a92ebb0f36c882",
    "skins01": "7495ab99287053bd19ff1636114e64b608994d9f7437fea6cc75ea387f96dba9",
    "skins02": "1613f1ef3afca53094511d26620ed7cf1d2dedc29ed3d384d60bdebe250698ae",
}
SOURCES.update({name: [PACKS.format(name), sha] for name, sha in CHECKSUMS.items()})


def digest(path):
    with open(path, "rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def fetch(folder, name):
    url, sha = SOURCES[name]
    archive = folder / f"{name}.zip"
    if not archive.is_file() or digest(archive) != sha:
        part = archive.with_suffix(".part")
        request = urllib.request.Request(url, headers={"User-Agent": "asset-fetch"})
        with urllib.request.urlopen(request, timeout=60) as reply, open(part, "wb") as file:
            while block := reply.read(1 << 20):
                file.write(block)
        found = digest(part)
        if found != sha:
            raise SystemExit(f"LỖI: {name} có sha256 {found}, chờ {sha or '(chưa ghi)'}; file nằm ở {part}")
        part.replace(archive)
    # Các gói giải nén chung vào assets/ (cây thư mục clothes, hair, skins...); MPFB thì Blender tự cài từ file .zip.
    target = folder / "assets"
    done = folder / f".{name}.done"
    if not name.startswith("mpfb") and (not done.is_file() or done.read_text() != sha):
        with zipfile.ZipFile(archive) as pack:
            pack.extractall(target)
        done.write_text(sha)
    return f"{name}: {archive.stat().st_size / 1e6:.0f} MB"


if __name__ == "__main__":
    folder = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path.home() / "opt/objaverse/makehuman").absolute()
    folder.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        for line in pool.map(lambda name: fetch(folder, name), SOURCES):
            print(line, flush=True)
