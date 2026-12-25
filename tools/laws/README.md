# `tools/laws/`: dựng bảng luật từ văn bản gốc

Các script này dựng `data/laws/vietnam/*.json` (ticket V05-01, đưa vào repo ở V05-02). Câu trích được **cắt** từ văn bản đã tải, mức tiền và điểm trừ đọc
từ chính văn bản, nên không ai phải gõ lại một con số. Không cần chạy khi chỉ dùng game.

```
uv run --with pymupdf python tools/laws/fetch.py     # tải 19 file (khoảng 104 MB) về .scratch/laws/, so SHA-256 với sources.json, trích chữ
python3 tools/laws/build_laws.py [thư mục ra]        # dựng bảng; không ghi thư mục thì ghi đè data/laws/vietnam/
git diff data/laws                                   # không sửa gì thì không được có khác biệt
cargo test -p carsml-core --test law                 # công cụ kiểm dữ liệu của game
```

| File | Việc |
|---|---|
| `sources.py` | Danh sách văn bản: khóa, tên file, URL ở nguồn chính thức |
| `fetch.py` | Tải và trích chữ. SHA-256 lệch là cơ quan ban hành đã thay file: thoát 1, phải đọc lại |
| `build_laws.py` | Bảng luật. Dừng khi câu trích không có trong văn bản, hoặc mức tiền, điểm trừ khác số ghi để so |
| `norm.py` | Ghép dòng, bỏ đầu trang của chữ trích từ PDF |
| `find.py` | Tìm một mẫu trong toàn văn, in số trang: `python3 tools/laws/find.py <mẫu> .scratch/laws/text/*.txt` |
| `law_diff.py` | So Luật gốc với văn bản hợp nhất, từng điều |
| `congbao_search.py` | Tìm văn bản trên Công báo, để biết có văn bản sửa đổi mới hay không |
| `count_signs.py` | Đếm số hiệu biển trong quy chuẩn, ghi `data/signs/standard_numbers.json` |

File tải về và toàn văn nằm trong `.scratch/laws/`, **không đưa vào git**: repo chỉ giữ URL, SHA-256 và câu trích ngắn.

Sửa một dòng luật thì sửa trong `build_laws.py` rồi dựng lại, hoặc sửa thẳng file JSON và sửa script theo cho khớp; đừng để hai bên lệch nhau. Các bước thêm một
văn bản mới ở [data/laws/README.md](../../data/laws/README.md).
