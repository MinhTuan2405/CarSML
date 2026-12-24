# Trạng thái

Chỉ ghi điều đã thử thật. Cập nhật lần cuối: 2026-12-24, sau V01-02.

## Đã kiểm chứng

| Việc | Cách thử | Kết quả |
|---|---|---|
| Hàm Rust chạy trong Godot trên Linux | `scripts/test.sh`, Godot 4.8 headless | PASS |
| Xuất `CarSML.exe`, `CarSML.pck`, `carsml_godot.dll` | `scripts/build-windows.sh` | Đạt; DLL chỉ cần thư viện có sẵn của Windows |
| Bản Windows mở được, hàm Rust chạy đúng | `scripts/test-windows.sh`, Wine 10.0 headless, thư mục có dấu và khoảng trắng | PASS |
| Một lệnh từ clone mới | `scripts/build-all.sh` trong bản `git clone`, không có `game/models/` | Thoát 0, khoảng 73 giây |
| Test báo lỗi khi hỏng thật | Bỏ DLL khỏi bản Windows; để lệch version | Cả hai FAIL, thoát 1 |
| Cảnh mẫu vẫn mở qua `boot.tscn` | Chạy headless 30 khung hình với model của nhánh look-sample | Không có lỗi script |

Lần thử clone mới dùng lại cache cargo, toolchain, export template và image đã có trên server; máy chưa có các thứ đó sẽ lâu hơn.

## Chưa kiểm chứng

- Chạy trên Windows thật.
- Mở cửa sổ và vẽ hình ở bản Windows (Vulkan, Direct3D), âm thanh, tay cầm. Wine mới chạy headless.
- Bản Windows có kèm `game/models/`: các lần xuất tới giờ không có model xe, nên exe đó chưa mở được cảnh mẫu đầy đủ.
- FPS: chưa đo thêm. Mốc cũ là 27-30 FPS ở 1080p trên RTX 3060 khi bật ba gương (V01-04 xử lý).

## Lỗi và hạn chế còn lại

- `build-windows.sh` không báo khi thiếu `game/models/`. V01-12 cần chặn trường hợp này trước khi đóng gói.
- Lõi Rust mới có đổi đơn vị và số phiên bản; vật lý xe bắt đầu ở V01-05.
