# Trạng thái

Chỉ ghi điều đã thử thật. Cập nhật lần cuối: 2026-12-24, sau V01-10.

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

| Mô-đun tiếng xe `game/audio/car_audio.gd` | `scripts/test.sh`, driver âm thanh Dummy | PASS |
| Tiếng máy, lốp, gió khi nổ máy, tăng tốc, phanh gấp, trượt | `tools/record_car_audio.sh`: `CarSim` thật chạy 37 giây, thu ra WAV rồi đo bằng script | PASS, xem dưới |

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

### Số đo tiếng xe (bản thu, chưa ai nghe bằng tai)

| Phép đo | Kết quả |
|---|---|
| Đỉnh của bản trộn | -6.2 dBFS, không vỡ tiếng |
| Tần số nổ đo được so với vòng tua / 30 | 250/250 cửa sổ lệch dưới 5%, từ 23 đến 214 Hz |
| Máy không tải / hết ga | -34.4 / -24.1 dBFS |
| Giọng rít nhô hơn nền: lăn bình thường / phanh gấp có ABS / bánh khóa | 8.7 / 20.0 / 26.0 dB (trung vị) |
| Gió ở 10-30 / 50-70 / trên 90 km/h | -49.9 / -39.4 / -30.4 dBFS |

Đạp hết ga từ lúc đứng yên cũng có tiếng rít nhỏ tới khoảng 50 km/h, vì bánh trước trong `CarSim` trượt thật (kiểm soát lực kéo giữ quanh 9%).

## Chưa kiểm chứng

- Tiếng xe nghe có giống thật và dễ chịu không: server không có loa, mới đo bằng script.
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
- `CarAudio` chưa gắn vào cảnh chơi; cách gắn ghi ở đầu `game/audio/car_audio.gd`. Tải máy đang lấy từ bàn đạp ga vì `CarSim` chưa trả
  mô-men máy, nên lúc hộp số cắt ga hay kiểm soát lực kéo can thiệp thì tiếng máy chưa đổi. Chưa có tiếng chuyển số, má phanh, đường ướt.
- Góc lái không tự giảm theo tốc độ: giữ phím lái hết cỡ ở tốc độ cao thì xe trượt đầu. V01-08 lo phần này cho bàn phím.
- Chưa có hệ thống treo, lắc thân xe, lật xe, đường ướt (V02-01); chưa có tắt nổ máy. Tốc độ tối đa mô phỏng khoảng 267 km/h, cao hơn 230 km/h của
  xe tham chiếu.
