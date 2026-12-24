# Trạng thái

Chỉ ghi điều đã thử thật. Cập nhật lần cuối: 2026-12-24, sau V01-05.

## Đã kiểm chứng

| Việc | Cách thử | Kết quả |
|---|---|---|
| Hàm Rust chạy trong Godot trên Linux | `scripts/test.sh`, Godot 4.8 headless | PASS |
| Xuất `CarSML.exe`, `CarSML.pck`, `carsml_godot.dll` | `scripts/build-windows.sh` | Đạt; DLL chỉ cần thư viện có sẵn của Windows |
| Bản Windows mở được, hàm Rust chạy đúng | `scripts/test-windows.sh`, Wine 10.0 headless, thư mục có dấu và khoảng trắng | PASS |
| Một lệnh từ clone mới | `scripts/build-all.sh` trong bản `git clone`, không có `game/models/` | Thoát 0, khoảng 73 giây |
| Test báo lỗi khi hỏng thật | Bỏ DLL khỏi bản Windows; để lệch version | Cả hai FAIL, thoát 1 |
| Cảnh mẫu vẫn mở qua `boot.tscn` | Chạy headless 30 khung hình với model của nhánh look-sample | Không có lỗi script |
| Vật lý xe trong lõi | `cargo test -p carsml-core`, số đo ở dưới | 33 test đạt |
| `CarSim` chạy trong Godot: tăng tốc, đụng tường, lùi | Smoke test, Linux và Wine | PASS |
| `CarSim` với hộ lan mỏng 2 cm và 30 cm, vào ở 132 km/h | Script tạm, Godot headless, cả Jolt và GodotPhysics | Không xuyên, lấn sâu nhất 1.5 mm |

Lần thử clone mới (ở V01-02) dùng lại cache cargo, toolchain, export template và image đã có trên server; máy chưa có các thứ đó sẽ lâu hơn.

### Số đo của sedan D (mô phỏng)

| Số đo | Kết quả | Bảng thông số xe tham chiếu |
|---|---|---|
| 0-50 km/h | 2.95 s | không có |
| 0-100 km/h | 7.00 s | 6.8 s |
| Phanh 100-0 km/h, gồm độ trễ chân phanh | 38.5 m | 35 m |
| Đường kính quay đầu giữa hai lề | 11.65 m | 11.4-11.8 m |
| Thả trôi 100-50 km/h ở N / ở D | 1575 m / 975 m | không có |
| Tự bò ở D | 6.4 km/h | không có |
| Tiêu hao ở 90 km/h đều | 5.8 l/100 km | không có số cùng điều kiện |
| Kịch bản 35 s ở 30 so với 60, 120, 144 FPS và FPS thất thường | lệch 0 (ngưỡng 1e-6 m, rad, m/s) | |

## Chưa kiểm chứng

- Cảm giác lái: chưa ai lái `CarSim` trong cảnh, mới có test tự động.

- Chạy trên Windows thật.
- Mở cửa sổ và vẽ hình ở bản Windows (Vulkan, Direct3D), âm thanh, tay cầm. Wine mới chạy headless.
- Bản Windows có kèm `game/models/`: các lần xuất tới giờ không có model xe, nên exe đó chưa mở được cảnh mẫu đầy đủ.
- FPS: chưa đo thêm. Mốc cũ là 27-30 FPS ở 1080p trên RTX 3060 khi bật ba gương (V01-04 xử lý).

## Lỗi và hạn chế còn lại

- `build-windows.sh` không báo khi thiếu `game/models/`. V01-12 cần chặn trường hợp này trước khi đóng gói.
- `game/project.godot` chưa đặt `physics/3d/physics_engine`, nên game đang chạy GodotPhysics chứ không phải Jolt như master prompt. `CarSim` chạy
  đúng với cả hai; cần thêm `3d/physics_engine="Jolt Physics"` khi gắn xe vào cảnh.
- `CarSim` chưa gắn vào `sample.tscn`.
- Góc lái không tự giảm theo tốc độ: giữ phím lái hết cỡ ở tốc độ cao thì xe trượt đầu. V01-08 lo phần này cho bàn phím.
- Chưa có hệ thống treo, lắc thân xe, lật xe, đường ướt (V02-01); chưa có tắt nổ máy. Tốc độ tối đa mô phỏng khoảng 267 km/h, cao hơn 230 km/h của
  xe tham chiếu.
