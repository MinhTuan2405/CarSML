# Người đi bộ, xe máy có người lái

`models.json` là bảng mô tả, do `tools/build_models.sh people` ghi ra sau mỗi lần dựng: chiều cao, kích thước, số tam giác, clip và tốc độ, nguồn của từng món. Đừng sửa tay.
Số liệu gốc để sửa người, xe, màu nằm ở `tools/people/cast.py`. `--people test` (trong `scripts/test.sh`) kiểm bảng này với file.

File model ở `game/models/<tên>.glb`, **không có trong git**. Code dùng chúng phải tự lo lúc thiếu: hỏi `ResourceLoader.exists(...)` trước khi `load`, thiếu thì bỏ
người và xe máy đi, không `push_error`. Riêng người đi bộ trong giao thông (`game/traffic/walker_model.gd`, V04-03) thì dựng hình khối đơn giản, vì clone mới vẫn phải thấy và
thử được chỗ họ đứng. Tên file ghép bằng biến thì `scripts/build-windows.sh` không biết để đòi, nên ghi một dòng
`preload`-được dạng `res://models/<tên>.glb` cho mỗi file ở nơi dùng nếu muốn bản phát hành thiếu file là FAIL.

`sidewalk_<mạng đường>.json` (V04-03) là các vật trên vỉa hè mà người đi bộ phải tránh, do `game/dev/traffic_sidewalk.gd` ghi từ cảnh; đừng sửa tay.

`game/dev/people_kit.gd` có sẵn cách ghép: chọn bản gần/xa, đặt người lên xe, lái, đổi màu.

## Quy ước chung

- Mét, gốc ở mặt đất. **Mặt và đầu xe hướng +Z, tay trái là +X** (giống xe trong `game/traffic/`). Muốn đi về -Z thì xoay 180 độ.
- Mỗi file có node `Near` (dưới 12.000 tam giác) và `Far` (dưới 1.500). Khi nạp thì **cả hai đang hiện**: ẩn một, hoặc đặt tầm vẽ bằng `Lod.give`.
- Đổi màu bằng `albedo_color` của vật liệu, không nhân bản lưới. Mỗi màu làm một vật liệu rồi dùng chung cho mọi bản, gán bằng `set_surface_override_material`.

## Người

| File | Ai | Đi chậm, nhanh (m/s) |
|---|---|---|
| `nguoi_nam_tre` | nam trẻ, áo polo, quần jeans | 1,25; 1,65 |
| `nguoi_nu_tre` | nữ trẻ, áo thun, quần jeans, tóc buộc | 1,15; 1,50 |
| `nguoi_ong` | ông cụ, sơ mi, mũ phớt | 0,80; 1,15 |
| `nguoi_ba` | bà cụ, đồ bộ hoa, nón lá | 0,75; 1,05 |
| `nguoi_hoc_sinh` | học sinh, áo trắng, ba lô | 1,15; 1,60 |
| `nguoi_co` | cô trung niên, áo dài tay, mũ vải | 1,00; 1,40 |
| `lai_nam`, `lai_nu` | người đi xe máy, mũ bảo hiểm; `lai_nu` đeo khẩu trang. Chỉ có clip ngồi xe | |

- Node: `Rig` có `Skeleton3D`; `Near`, `Far` là hai lưới dùng chung bộ xương và chung một ảnh 1024. `AnimationPlayer` ở gốc.
- Vật liệu: `Person` (da, tóc, quần, giày; cắt theo alpha) và `Shirt` (áo, vải gần trắng nhân với `albedo_color`). Bốn màu gợi ý ở `shirts` trong bảng.
  Bản gần của `lai_nu` có thêm mặt lưới `Mask` (khẩu trang) ẩn được: `People.show_mask`; bản xa thì khẩu trang gộp luôn vào `Person`.
- Clip, đều lặp: `dung` 6 giây (đứng chờ, đổi chân trụ nhẹ), `di_cham`, `di_nhanh`.
- **Không trượt chân**: node phải tiến đúng `clips.<clip>.speed` (m/s) khi `speed_scale` là 1. Muốn đi nhanh gấp k thì đặt `speed_scale` là k (đẹp trong khoảng 0,85 tới 1,15).
- Nhiều người cùng clip thì cho mỗi người bắt đầu ở một giây khác nhau.

## Xe máy

`xe_so` và `xe_ga`. Kích thước đo từ lưới, m (dạng của `SIZES` trong `traffic.gd` là rộng, cao, dài):

| Xe | Rộng (cả gương) | Cao (đỉnh gương) | Dài | Bề ngang tay lái | Bán kính bánh | Khoảng cách trục |
|---|---|---|---|---|---|---|
| `xe_so` | 0,75 | 1,28 | 1,93 | 0,74 | 0,290 | 1,240 |
| `xe_ga` | 0,76 | 1,29 | 1,93 | 0,75 | 0,262 | 1,240 |

Có người lái thì cao khoảng 1,75 m: hình va chạm nên tính cả người.

- `Near` có `Body`, `WheelR`, `Steer`; trong `Steer` có `SteerBody` (ghi đông, gương, càng trước), `WheelF`, `Lamp_Low`.
- **Bánh**: gốc node ở tâm trục, quay quanh X; đi tới thì góc tăng `quãng đường / wheel_radius`. Áp cho `WheelF`, `WheelR`.
- **Lái**: trục Y riêng của `Steer` trùng trục lái (nghiêng). Giữ `basis` gốc rồi nhân `Basis(Vector3.UP, góc)`; góc dương là sang trái, tối đa `steer_limit` 30 độ.
- **Đèn**: node và vật liệu cùng tên `Lamp_Low` (pha và cốt chung một mặt), `Lamp_Tail` (hậu và phanh chung), `Lamp_Turn_L`, `Lamp_Turn_R` (mỗi bên gồm cả trước và sau).
  Bật bằng emission như `player/lights.gd`; phanh thì tăng năng lượng của `Lamp_Tail`. Bản xa có `FarLamp_*` cùng vật liệu.
- Vật liệu: `Paint` (vỏ sơn, bốn màu gợi ý ở `paints`), `Parts` (mọi thứ còn lại, bảng màu nhỏ). Biển số để trống.
- Bản xa là một lưới liền: bánh không quay, ghi đông không lái.

## Người trên xe

Đặt người làm con của node xe, vị trí 0: clip đã tính theo đúng xe đó.

| Clip | Việc |
|---|---|
| `lai_<xe>` | Lái. **Không phát theo thời gian**: `seek(0.5 - góc / 60, true)`, giây 0 là hết trái, 0,5 là thẳng, 1 là hết phải |
| `chong_chan_<xe>` | Dừng, chân trái chống đất |
| `ngoi_sau_<xe>` | Ngồi sau, tay vịn hông người lái |

Cả hai người đều có đủ sáu clip, nên ai cũng làm được người lái hay người ngồi sau.
