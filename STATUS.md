# Trạng thái

Chỉ ghi điều đã thử thật. Cập nhật lần cuối: 2026-12-24, sau V01-11 và V01-14.

## Đã kiểm chứng

| Việc | Cách thử | Kết quả |
|---|---|---|
| Hàm Rust chạy trong Godot trên Linux | `scripts/test.sh`, Godot 4.8 headless | PASS |
| Xuất `CarSML.exe`, `CarSML.pck`, `carsml_godot.dll` | `scripts/build-windows.sh` | Đạt; DLL chỉ cần thư viện có sẵn của Windows |
| Bản Windows mở được, hàm Rust chạy đúng, tài xế máy lái hết tuyến | `scripts/test-windows.sh`, Wine 10.0 headless, thư mục có dấu và khoảng trắng | PASS, số đo trùng bản Linux |
| Một lệnh từ clone mới | `scripts/build-all.sh` trong bản `git clone`, không có `game/models/` | Thoát 0, 104 giây (máy đang bận) |
| Test báo lỗi khi hỏng thật | Bỏ DLL khỏi bản Windows; để lệch version | Cả hai FAIL, thoát 1 |
| Vật lý xe trong lõi | `cargo test -p carsml-core`, số đo ở dưới | 33 test đạt |
| `CarSim` chạy trong Godot: tăng tốc, đụng tường, lùi | Smoke test, Linux và Wine | PASS |
| Lái hết đoạn cao tốc mẫu (2.6 km) | `scripts/test.sh`: tài xế máy lái bằng `CarSim.set_input`, có xe giao thông | PASS: 111 s, cao nhất 90 km/h, không nhịp nào ra khỏi mặt đường hay hẫng bánh, không khựng (giảm tốc mạnh nhất 0.4 m/s²) |
| Đâm chéo vào hộ lan ngoài và dải phân cách | `scripts/test.sh`: 12 lần, 45-125 km/h, nhiều góc | PASS: không xuyên, không rơi, lấn sâu nhất 1.6 cm; cà nhẹ thì xe vẫn trượt đi tiếp |
| Bàn phím: ga, phanh, lái, P R N D, phanh tay | `scripts/test.sh`: gửi phím giả vào game | PASS |
| Hình ở góc cabin, dọc tuyến và trong ba gương | `tools/shoot.sh`, `close`, `drive`, đã mở ảnh xem | Không còn bóng gợn sóng; gương khớp vỏ, thấy xe phía sau và hông xe mình |
| `CarSim` với hộ lan mỏng 2 cm và 30 cm, vào ở 132 km/h | Script tạm, Godot headless, cả Jolt và GodotPhysics | Không xuyên, lấn sâu nhất 1.5 mm |
| Menu chính, tạm dừng, cài đặt: bấm từng nút và thanh trượt, Esc, dừng thật | `scripts/test.sh` (`--menu-test buttons`), chuột giả trong Godot headless; lặp lại dưới Wine | PASS |
| Cài đặt giữ qua lần mở sau, tác động thật lên RenderingServer, AudioServer, Viewport | `--menu-test write` rồi `read` ở tiến trình khác, Linux và Wine (thư mục có dấu và khoảng trắng) | PASS |
| File cài đặt hỏng hoặc sai kiểu thì về mặc định | `--menu-test broken`, Linux và Wine | PASS |
| Chữ và nút nằm trọn trong cửa sổ | `--menu-test layout`: sáu cỡ, có 1280x720, 1920x1080, 2560x1440 | PASS |
| Hình của mọi menu ở ba cỡ cửa sổ, cabin ở ba mức đồ họa, toàn màn hình | `scripts/shoot-menus.sh` trên Xvfb có openbox, đã mở ảnh xem | Đạt |
| Tự cập nhật trọn vòng: 0.1.0 thấy 99.0.0, tải, kiểm checksum, thay file, mở lại đúng bản mới | `scripts/test-update.sh`, bản Windows bằng Wine headless, máy chủ giả, thư mục có dấu, ngoặc và `&` | PASS; cài đặt và file người chơi còn nguyên |
| Cập nhật lỗi: checksum sai, ZIP có `../`, hết đĩa (tmpfs nhỏ), JSON hỏng, không có mạng | `scripts/test-update.sh`, Wine | PASS: báo lỗi hoặc im lặng, bản cũ còn nguyên |
| Đang thay file mà lỗi thì trả lại bản cũ | `scripts/test-update.sh`: chạy `apply.cmd` với gói thiếu một file | PASS |
| Đứt mạng giữa chừng, hủy, máy chủ đứng, bản mới thấp hơn, địa chỉ ngoài danh sách | `--menu-test update`, Godot headless trên Linux | PASS |

Lần thử clone mới dùng lại cache cargo, toolchain, export template và image đã có trên server; máy chưa có các thứ đó sẽ lâu hơn.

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

### FPS trong cabin (V01-04)

`scripts/benchmark.sh`, 1920x1080, tắt vsync, ba gương bật, xe chạy 750 m trong giao thông. Máy: server huyqdinh, RTX 3060, Ryzen 9 5950X.
Server dùng chung: GPU rảnh trước mọi lần đo (0-1 %), nhưng CPU thì người khác dùng nhiều. Dưới đây là đủ 12 lần đo, không bỏ lần nào.

| Loạt | Lần | Trung bình | 1% thấp | Thấp nhất | Tải CPU trước khi đo (32 luồng) |
|---|---|---|---|---|---|
| 12:45 | 1 | 66.0 | 31.6 | 25.1 | 9.9 |
| | 2 | 70.0 | 56.5 | 50.1 | 9.6 |
| | 3 | 67.4 | 55.1 | 50.5 | 6.9 |
| 12:51 | 1 | 65.2 | 28.4 | 9.8 | 7.5 |
| | 2 | 37.6 | 9.8 | 4.0 | 9.1, lên 34 trong lúc đo |
| | 3 | 71.4 | 46.5 | 34.4 | 34.1, xuống 21 trong lúc đo |
| 12:59 | 1 | 43.5 | 16.5 | 12.5 | 27.7 |
| | 2 | 42.0 | 17.9 | 13.2 | 36.5 |
| | 3 | 38.5 | 13.6 | 11.4 | 37.4 |
| 13:06 | 1 | 59.8 | 44.4 | 33.6 | 16.7 |
| | 2 | 42.0 | 21.8 | 18.4 | 14.8, lên 29 trong lúc đo |
| | 3 | 40.9 | 18.2 | 9.4 | 29.5, lên 40 trong lúc đo |

Khi tải CPU dưới 10 suốt lúc đo thì trung bình 65-70 FPS, đạt mốc 60. Khi máy bị chiếm gần hết CPU thì còn 38-44 FPS. Chưa có loạt nào đo lúc máy rảnh hẳn;
nên chạy lại `scripts/benchmark.sh` khi server vắng.

Mỗi khung hình: 3.32 triệu tam giác, khoảng 820 lượt vẽ, một gương được vẽ lại, giống nhau ở mọi lần. GPU mất 7.0-8.2 ms cho camera chính, 0.5-0.7 ms cho
một gương. Trước V01-04, góc cabin đứng yên đo được 30.8 FPS với 31.9 triệu tam giác. Các số này gồm 5-6.5 ms mỗi khung do server không có màn hình (xem
DECISIONS.md).

## Chưa kiểm chứng

- Tiếng xe nghe có giống thật và dễ chịu không: server không có loa, mới đo bằng script.
- Cảm giác lái: mới có tài xế máy và phím giả, chưa có người ngồi lái.
- Xe giao thông húc xe người chơi vào hộ lan.
- FPS trên máy có màn hình thật.
- Chạy trên Windows thật, gồm cả toàn màn hình không viền, thanh taskbar và cảnh báo SmartScreen khi game tự cập nhật.
- Tự cập nhật từ một bản phát hành thật trên GitHub (chưa có bản nào).
- FPS ở mức đồ họa Thấp và Vừa. Mức Cao, đang là mặc định, chưa đo trên RTX 3050 Laptop.
- Thanh âm lượng nghe có vừa tai không: mới kiểm giá trị trên AudioServer.
- Mở cửa sổ và vẽ hình ở bản Windows (Vulkan, Direct3D), âm thanh, tay cầm. Wine mới chạy headless.
- Hình ảnh của bản Windows có kèm `game/models/`: đã xuất được (`.pck` 170 MB) và lái hết tuyến dưới Wine headless, chưa ai nhìn hình.

## Lỗi và hạn chế còn lại

- `ui/key_table.gd` là bảng phím tạm, xóa được khi `ui/key_guide.gd` (V01-08) có mặt; menu tự dùng `key_guide.gd` nếu thấy file.
- `build-windows.sh` không báo khi thiếu `game/models/`. V01-12 cần chặn trường hợp này trước khi đóng gói.
- `CarAudio` chưa gắn vào cảnh chơi; cách gắn ghi ở đầu `game/audio/car_audio.gd`. Tải máy đang lấy từ bàn đạp ga vì `CarSim` chưa trả
  mô-men máy, nên lúc hộp số cắt ga hay kiểm soát lực kéo can thiệp thì tiếng máy chưa đổi. Chưa có tiếng chuyển số, má phanh, đường ướt.
- 1% thấp dưới 60 FPS ở mọi lần đo (cao nhất 56.5), và FPS tụt mạnh khi CPU bị chiếm.
- Bảng đồng hồ vẫn là ảnh tĩnh, luôn hiện số 0 (V01-07); tốc độ đang xem ở góc dưới màn hình.
- Bóng hộ lan trên dải phân cách còn răng cưa khi nhìn gần từ ngoài xe.
- Hông xe trong gương ngoài là lưới rút gọn nên còn thấy mặt phẳng gãy ở tay nắm và góc kính sau.
- Mỗi gương được 20 hình một giây ở 60 FPS, nên vật lướt nhanh sát xe trông hơi giật trong gương. Hướng nhìn gương cố định, chưa chỉnh được.
- Xe giao thông chỉ giữ làn, giữ khoảng cách và phanh; chưa chuyển làn.
- Jolt có lần in cảnh báo "exceeded the maximum number of jobs" khi chạy test lái; kết quả test không đổi.
- `volvo.glb` dựng trước V01-06 thiếu mặt kính gương tách riêng: checkout khác phải chạy lại `tools/build_models.sh volvo`.
- Góc lái không tự giảm theo tốc độ: giữ phím lái hết cỡ ở tốc độ cao thì xe trượt đầu. V01-08 lo phần này cho bàn phím.
- Chưa có hệ thống treo, lắc thân xe, lật xe, đường ướt (V02-01); chưa có tắt nổ máy. Tốc độ tối đa mô phỏng khoảng 267 km/h, cao hơn 230 km/h của
  xe tham chiếu.
