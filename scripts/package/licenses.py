"""Ghi LICENSES-THIRD-PARTY.txt cho gói phát hành (scripts/package.sh gọi). Không cần mạng.

Dùng: python3 -I licenses.py <thư mục gốc dự án> <file ra>
"""
import html.parser
import json
import pathlib
import subprocess
import sys

ROOT, OUT = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
TEXTS = ROOT / "scripts/package/licenses"
TARGET = "x86_64-pc-windows-gnu"
GDEXT = "https://github.com/godot-rust/gdext"


def run(*command):
    return subprocess.run(command, cwd=ROOT, check=True, capture_output=True, text=True).stdout


def read(path):
    return path.read_text(encoding="utf-8-sig", errors="replace").strip()


def section(title, *parts):
    return "\n\n".join(["=" * 78 + f"\n{title}\n" + "=" * 78, *parts])


def linked_crates():
    """Crate được liên kết vào carsml_godot.dll: không tính dev, build và proc-macro."""
    tree = run("cargo", "tree", "--locked", "--offline", "-p", "carsml-godot", "--target", TARGET,
               "-e", "normal,no-proc-macro", "--prefix", "none", "--format", "{p}")
    wanted = {tuple(line.split()[:2]) for line in tree.splitlines() if line.strip()}
    meta = json.loads(run("cargo", "metadata", "--locked", "--offline", "--format-version", "1"))
    by_id = {(p["name"], "v" + p["version"]): p for p in meta["packages"]}
    # source rỗng là crate của chính CarSML.
    return [by_id[k] for k in sorted(wanted) if by_id[k]["source"]]


def crate_sections():
    sections, missing = [], []
    for crate in linked_crates():
        folder = pathlib.Path(crate["manifest_path"]).parent
        files = sorted(f for f in folder.iterdir() if f.is_file()
                       and f.name.lower().startswith(("license", "licence", "copying", "unlicense", "notice", "copyright")))
        if crate["license_file"] and folder / crate["license_file"] not in files:
            files.append(folder / crate["license_file"])
        texts = [f"--- {f.name} ---\n\n{read(f)}" for f in files]
        note = []
        if not any(not f.name.lower().startswith(("notice", "copyright")) for f in files):
            # Các crate của gdext không kèm file giấy phép trong gói crates.io.
            if crate["repository"] == GDEXT and crate["license"] == "MPL-2.0":
                texts.append(f"--- MPL-2.0 ---\n\n{read(TEXTS / 'MPL-2.0.txt')}")
            else:
                missing.append(f"{crate['name']} {crate['version']}")
        if crate["repository"] == GDEXT:
            note = [f"Thuộc gdext (godot-rust), dùng nguyên bản, không sửa. Lấy mã nguồn tại {GDEXT} hoặc\n"
                    f"https://crates.io/crates/{crate['name']}/{crate['version']}"]
        head = f"{crate['name']} {crate['version']}\nGiấy phép: {crate['license']}"
        if crate["repository"]:
            head += f"\nMã nguồn: {crate['repository']}"
        sections.append(section(head, *note, *texts))
    if missing:
        sys.exit("LỖI: không tìm thấy văn bản giấy phép của crate: " + ", ".join(missing))
    return sections


class Text(html.parser.HTMLParser):
    """Bỏ thẻ HTML, giữ nguyên chữ."""

    def __init__(self):
        super().__init__()
        self.parts = []

    def handle_data(self, data):
        self.parts.append(data)


def rust_std():
    """Thư viện chuẩn Rust cũng nằm trong DLL; bản kê của nó đi kèm toolchain dùng để build."""
    page = pathlib.Path(run("rustc", "--print", "sysroot").strip()) / "share/doc/rust/COPYRIGHT-library.html"
    if not page.is_file():
        sys.exit(f"LỖI: không tìm thấy {page}, cần để ghi giấy phép của thư viện chuẩn Rust")
    parser = Text()
    parser.feed(page.read_text(encoding="utf-8"))
    lines = [line.rstrip() for line in "".join(parser.parts).splitlines()]
    text = "\n".join(line for i, line in enumerate(lines) if line or (i and lines[i - 1]))
    return section(f"Thư viện chuẩn Rust ({run('rustc', '--version').strip()})", text.strip())


font_note = """Phông Be Vietnam Pro (game/tex/font.ttf, đóng trong CarSML.pck)
Copyright 2021 The Be Vietnam Pro Project Authors (https://github.com/bettergui/BeVietnamPro)
Giấy phép: SIL Open Font License, Version 1.1; nguyên văn ở mục "License: OFL-1.1" trong bản kê của Godot bên dưới."""

crates = crate_sections()
document = "\n\n\n".join([
    "CarSML: giấy phép của phần mềm bên thứ ba\n\n"
    "Nguồn model, ảnh, phông và âm thanh của game ghi trong CREDITS.md.",
    section("Godot Engine 4.8-stable (MIT)\nMã nguồn: https://github.com/godotengine/godot",
            "This game uses Godot Engine, available under the following license:", read(TEXTS / "godot-LICENSE.txt"),
            "Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved."),
    section("Phông chữ", font_note),
    section("gdext (godot-rust, MPL-2.0) và các thư viện Rust trong carsml_godot.dll",
            f"gdext dùng nguyên bản; mã nguồn: {GDEXT}"),
    *crates,
    rust_std(),
    section("MinGW-w64 runtime (liên kết tĩnh vào carsml_godot.dll)", read(TEXTS / "mingw-w64-runtime.txt")),
    section("Thư viện bên thứ ba trong Godot Engine (COPYRIGHT.txt của tag 4.8-stable)",
            read(TEXTS / "godot-COPYRIGHT.txt")),
])
# BOM và CRLF để Notepad đọc đúng.
OUT.write_text("\ufeff" + document.replace("\r\n", "\n") + "\n", encoding="utf-8", newline="\r\n")
print(f"Giấy phép: {len(crates)} crate, {OUT.stat().st_size} byte")
