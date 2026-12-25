# `data/signs/`: biển báo

`signs.json` là thư viện biển: mỗi biển một mục, đủ các trường của mục 28 trong MASTER_PROMPT. Lõi đọc và kiểm bằng `crates/core/src/signs.rs`,
game vẽ bằng `game/world/signs/`. Hình biển do `tools/signs/draw_atlas.py` vẽ từ số đo, không chép ảnh của ai.

Nguồn: **QCVN 41:2024/BGTVT**, ban hành kèm Thông tư 51/2024/TT-BGTVT (hiệu lực 01/01/2025), đọc ngày 2026-12-24 từ
[bản Công báo](https://congbao.chinhphu.vn/noi-dung-van-ban-so-51-2024-tt-bgtvt-43387?cbid=53148) số 1359+1360 đến 1367+1368 (I.408, IE.464a, IE.467b đọc ngày 2026-12-25). Bản Công báo in hình xám, nên
màu được đối chiếu ngày 2026-12-25 (ticket V05-01) với **bản màu** kèm Thông tư trên
[Cổng thông tin điện tử Chính phủ](https://vanban.chinhphu.vn/?pageid=27160&docid=211908) (file `51-bgtvt-kem.pdf`, 403 trang; "bản màu trang" trong
`legal_reference.figure` là trang của file này). URL, ngày tải và SHA-256 của các file đã đọc nằm ở [`data/laws/vietnam/sources.json`](../laws/vietnam/sources.json).
Ngày 2026-12-25 tìm trên Công báo các văn bản ban hành từ 01/11/2024 không thấy văn bản nào sửa hay thay QCVN 41:2024/BGTVT; QCVN 41:2026/BXD
vẫn là **dự thảo**. Có bản mới thì phải đối chiếu lại.

`standard_numbers.json` là danh sách số hiệu biển có trong quy chuẩn (180 số ba chữ số, đếm bằng `tools/laws/count_signs.py`, không tách biến thể a, b, c), để màn hình
Thư viện biển nói đúng còn thiếu bao nhiêu.

## Mã biển

CÓ là mọi trường đã đối chiếu với văn bản gốc. CHƯA là còn ít nhất một trường chưa đối chiếu hoặc game làm khác quy chuẩn, ghi ở `unverified` của biển
(35 CÓ, 15 CHƯA sau V05-06, 2026-12-25).

| Mã | Tên | Đối chiếu |
|---|---|---|
| `P.102` | Cấm đi ngược chiều | CÓ |
| `P.121` | Cự ly tối thiểu giữa hai xe | CHƯA |
| `P.123a` | Cấm rẽ trái | CÓ |
| `P.123b` | Cấm rẽ phải | CÓ |
| `P.124a` | Cấm quay đầu xe | CÓ |
| `P.127` | Tốc độ tối đa cho phép | CÓ |
| `P.130` | Cấm dừng xe và đỗ xe | CÓ |
| `DP.134` | Hết tốc độ tối đa cho phép | CHƯA |
| `DP.135` | Hết tất cả các lệnh cấm | CHƯA |
| `R.122` | Dừng lại | CHƯA |
| `R.301a` | Hướng đi phải theo: chỉ được đi thẳng | CÓ |
| `R.301b` | Hướng đi phải theo: chỉ được rẽ phải | CÓ |
| `R.301c` | Hướng đi phải theo: chỉ được rẽ trái | CÓ |
| `R.301d` | Hướng đi phải theo: chỉ được rẽ phải | CÓ |
| `R.301e` | Hướng đi phải theo: chỉ được rẽ trái | CÓ |
| `R.301f` | Hướng đi phải theo: chỉ được đi thẳng và rẽ phải | CÓ |
| `R.301g` | Hướng đi phải theo: chỉ được đi thẳng và rẽ trái | CÓ |
| `R.301h` | Hướng đi phải theo: chỉ được rẽ trái và rẽ phải | CÓ |
| `R.306` | Tốc độ tối thiểu cho phép | CÓ |
| `R.420` | Bắt đầu khu đông dân cư | CÓ |
| `R.421` | Hết khu đông dân cư | CÓ |
| `W.201a` | Chỗ ngoặt nguy hiểm vòng bên trái | CÓ |
| `W.201b` | Chỗ ngoặt nguy hiểm vòng bên phải | CÓ |
| `W.203a` | Đường bị thu hẹp cả hai bên | CÓ |
| `W.203b` | Đường bị thu hẹp về phía trái | CÓ |
| `W.203c` | Đường bị thu hẹp về phía phải | CÓ |
| `W.209` | Giao nhau có tín hiệu đèn | CÓ |
| `W.224` | Đường người đi bộ cắt ngang | CHƯA |
| `W.208` | Giao nhau với đường ưu tiên | CÓ |
| `I.401` | Bắt đầu đường ưu tiên | CÓ |
| `I.408` | Nơi đỗ xe | CHƯA |
| `I.414c` | Chỉ hướng đường: hai hướng, nhiều địa danh | CÓ |
| `I.414d` | Chỉ hướng đường: ba hướng, nhiều địa danh | CÓ |
| `I.423a` | Vị trí người đi bộ sang ngang | CHƯA |
| `I.423b` | Vị trí người đi bộ sang ngang | CHƯA |
| `I.449` | Biển tên đường (tuyến đối ngoại) | CÓ |
| `TEN_PHO` | Tên phố (biển đô thị, không có mã trong quy chuẩn) | CHƯA |
| `IE.452` | Bắt đầu đường cao tốc | CHƯA |
| `IE.453c` | Hết đường cao tốc | CÓ |
| `IE.454` | Khoảng cách đến lối ra phía trước | CHƯA |
| `IE.464a` | Địa điểm và phương hướng trước lối ra | CHƯA |
| `IE.464b` | Hướng ra tại lối ra | CHƯA |
| `IE.467b` | Khoảng cách đến vị trí nhập làn | CHƯA |
| `IE.474` | Lối ra | CHƯA |
| `S.501` | Phạm vi tác dụng của biển | CÓ |
| `S.502` | Khoảng cách đến đối tượng báo hiệu | CÓ |
| `S.503a` | Hướng tác dụng của biển | CÓ |
| `S.506a` | Hướng đường ưu tiên | CÓ |
| `S.506b` | Hướng đường ưu tiên | CÓ |
| `S.509b` | Thuyết minh biển chính | CÓ |

Mã màu RGB của mọi biển là số [ước]: quy chuẩn chỉ gọi tên màu (tên màu của từng biển thì đã đối chiếu với bản màu). Chữ dùng phông Be Vietnam Pro nén ngang, không phải phông
gt1, gt2 của quy chuẩn. Thư viện không ghi mức phạt.

## Đặt biển lên đường

Khai trong `slots` của đoạn, ở `data/roads/*.json`:

```json
{"id": "bien_40", "kind": "sign", "s": 112, "side": "right", "signs": [
  {"code": "P.127", "value": 40, "extra": {"code": "S.502", "text": "10 m"}}
]}
```

| Khóa của chỗ | Ý nghĩa |
|---|---|
| `kind` | `sign` (biển), `signal` (dời cột đèn khỏi chỗ tự sinh, phải trong 15 m quanh vạch dừng), `camera` (chỉ giữ chỗ) |
| `side`, `direction` | Bên đường. Biển quay về chiều xe ở bên đó; đường một chiều thì cả hai bên đều quay về chiều đi. `direction: -1` để quay ngược lại, như P.102 |
| `offset` | Cách bó vỉa hoặc hộ lan, mặc định 0,8 m. Game tự đẩy ra thêm nếu mép biển chưa cách mép đường 0,5 m |
| `size` | `cao_toc`, `duong_doi`, `thong_thuong`, `do_thi`; mặc định theo loại đường (`expressway`, `ramp` là `thong_thuong`, `street` là `do_thi`) |
| `mount` | `post` (cột), `gantry` (giá long môn), `gore` (mũi tách, vẽ như `post`; không dùng cho IE.474, Điều 47.25 đặt nó ở bên lề hoặc trên giá, trước lối ra); mặc định theo biển |

| Khóa của biển | Dùng cho |
|---|---|
| `code` | Mã trong bảng trên |
| `value` | P.127, DP.134 và IE.452: số km/h. Phải khớp giới hạn của đoạn ngay sau biển (DP.134: ngay trước). R.306: số km/h, phải bằng `min_kmh` của mặt cắt. P.121: số mét, chỉ các số trong `allowed` |
| `extra` | Biển phụ `{"code", "text"}`. S.502 dưới P.127 thì số trên biển được so ở chỗ cách biển chừng đó mét |
| `groups` | I.414c, I.414d: `[{"arrow": "up"/"left"/"right"/"up_left"/"up_right", "lines": ["HẢI PHÒNG 96 km"]}]`. Trong một hướng, nơi xa hơn viết dưới |
| `text` | TEN_PHO, I.449: một dòng. IE.452: tên đường, dòng cuối là `EXPRESSWAY`. IE.454: tên lối ra rồi tới các địa danh. IE.464a, IE.464b: địa danh. IE.467b: số mét, như `400` |
| `number`, `km` | IE.452: số hiệu `CT.01`. IE.454: số km tới lối ra |

Biển tốc độ tự sinh cho từng chiều ở mỗi chỗ `speeds` đổi giới hạn, trừ khi trong 20 m đã khai biển tốc độ cho chiều đó.

Lõi báo lỗi, nêu dòng trong file, khi: mã không có, biển thiếu chữ hoặc số, biển tốc độ không khớp giới hạn, R.306 khác `min_kmh`, quá 3 biển một cột. Đèn tín hiệu khai ở
`junction.signals`, xem [README của data/roads](../roads/README.md).

## Thêm biển

1. Thêm một mục vào `signs.json`. Trường nào không đọc được từ văn bản gốc thì ghi vào `unverified` và để `chua_doi_chieu`; test không cho ghi `da_doi_chieu` khi `unverified` còn chữ.
2. Biển hình cố định: thêm hàm vẽ vào `FACES` của `tools/signs/draw_atlas.py` rồi chạy lại. Biển có chữ: chọn `layout` có sẵn trong `game/world/signs/face.gd`.
   `draw_atlas.py --check` (nằm trong `scripts/test.sh`) báo FAIL khi chữ chạm mép ô hoặc ảnh cũ hơn mã.
