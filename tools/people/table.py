"""Gộp số đo của từng model thành data/people/models.json. Dùng: table.py --names | table.py <thư mục số đo> <file ra>"""
import json
import pathlib
import sys

import cast


def main():
    names = [*cast.CAST, *cast.BIKES]
    if sys.argv[1] == "--names":
        print(*names)
        return
    folder, out = map(pathlib.Path, sys.argv[1:])
    about = {name: json.loads((folder / f"{name}.json").read_text()) for name in names}
    # Trục của Godot: mặt hướng +Z, tay trái +X, Y lên trên.
    for name, b in cast.BIKES.items():
        x, y, z = b["grip"]
        about[name]["grip"] = [x, z, -y]
    kinds = {
        "pedestrians": [n for n in cast.CAST if not cast.CAST[n].get("rides")],
        "riders": [n for n in cast.CAST if cast.CAST[n].get("rides")],
        "bikes": list(cast.BIKES)}
    table = {
        "note": "tools/build_models.sh people ghi file này; đừng sửa tay. Cách dùng: README.md cùng thư mục.",
        "limits": {"Near": cast.NEAR_LIMIT, "Far": cast.FAR_LIMIT}, "shirts": cast.SHIRTS, "paints": cast.PAINTS,
        **{kind: {n: about[n] for n in list_} for kind, list_ in kinds.items()}}
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(table, ensure_ascii=False, indent=1) + "\n")


main()
