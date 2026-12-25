#!/usr/bin/env python3
"""Không file nào phát hành được chứa dữ liệu của máy dựng này: tên tài khoản ở bất kỳ dạng nào, và HOME, CARGO_HOME, RUSTUP_HOME, gốc repo,
cả dạng đã đổi mọi ký tự không phải chữ, số thành _ (tên ký hiệu trong DLL). Không phân biệt hoa thường; tìm cả chữ 1 byte lẫn UTF-16.
File do NSIS dựng thì tìm thêm trong phần đầu đã nén, nơi có mọi chuỗi và lệnh của bộ cài.

  find_private.py <file hoặc thư mục>... -- <tên tài khoản> <đường dẫn riêng>...

Đường dẫn của máy khác (CarSML.exe là export template của Godot, có /home/runner) không tính. Có thì in từng file và thoát 1.
"""
import os
import re
import struct
import sys
import zlib

NSIS = b"\xef\xbe\xad\xdeNullsoftInst"


def nsis_header(data):
    """Phần đầu của file NSIS nén zlib từng khối, đã giải nén; rỗng khi không phải file NSIS."""
    at = data.find(NSIS)
    if at < 0:
        return b""
    start = at + len(NSIS) + 8
    size = struct.unpack_from("<I", data, start)[0]
    block = data[start + 4 : start + 4 + (size & 0x7FFFFFFF)]
    if not size & 0x80000000:
        return block
    out = zlib.decompressobj(-15).decompress(block)
    if len(out) != struct.unpack_from("<I", data, at + len(NSIS))[0]:
        sys.exit("LỖI: không đọc được phần đầu của file NSIS, xem lại SetCompressor trong installer/carsml.nsi")
    return out


def main():
    cut = sys.argv.index("--")
    tops, (user, *dirs) = sys.argv[1:cut], sys.argv[cut + 1 :]
    # Trùng đúng đường dẫn trung tính của scripts/lib.sh và build-windows.sh thì không phải dữ liệu riêng.
    neutral = ("", "/", "/home/build", "/cargo", "/rustup", "/carsml")
    needles = [d for d in dirs if d not in neutral]
    needles += [re.sub(r"[^0-9A-Za-z]", "_", d) for d in needles]
    # Tên chung thì có sẵn trong nhiều file; HOME vẫn được tìm ở trên.
    if user.lower() not in ("build", "runner", "root", "user", "admin"):
        needles.append(user)
    patterns = [re.compile(re.escape(n.encode(code)), re.IGNORECASE) for n in needles for code in ("utf-8", "utf-16-le")]
    bad = count = 0
    for top in tops:
        files = [os.path.join(d, f) for d, _, names in os.walk(top) for f in names] if os.path.isdir(top) else [top]
        for path in files:
            count += 1
            with open(path, "rb") as f:
                data = f.read()
            parts = [data, nsis_header(data)]
            hits = sum(len({m.start() for p in patterns for m in p.finditer(part)}) for part in parts)
            if hits:
                bad += 1
                name = os.path.relpath(path, top) if os.path.isdir(top) else os.path.basename(path)
                print(f"FAIL đường dẫn máy dựng: {name}: {hits} chuỗi")
    if bad or not count:
        sys.exit(1)
    print(f"PASS đường dẫn máy dựng: không file nào chứa ({count} file)")


main()
