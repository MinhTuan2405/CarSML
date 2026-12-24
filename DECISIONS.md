# Quyết định kỹ thuật

Các quyết định lớn về sản phẩm nằm ở mục 2 của [MASTER_PROMPT.md](tickets/master-prompt/MASTER_PROMPT.md). File này ghi quyết định khi làm.

## 2026-12-24: gdext 0.5.6 với API 4.7 trên Godot 4.8

Dùng crate `godot` `=0.5.6` từ crates.io, bật `api-4-7`. Bản này chưa có `api-4-8`, chỉ nhánh `master` có. Godot nạp được extension build
theo API cũ hơn, và smoke test đã chạy đúng trên runtime 4.8. Chọn bản phát hành thay vì ghim một commit git để `Cargo.lock` có checksum
và dễ nâng cấp. Khi crates.io có bản hỗ trợ `api-4-8`, hoặc khi cần API chỉ có ở 4.8, thì nâng lên.

## 2026-12-24: Build DLL bằng MinGW trong Docker

Server không có sudo nên MinGW và Wine nằm trong image dựng từ `scripts/docker/Dockerfile` (Ubuntu 26.04, ghim digest).

- Container mount toolchain Rust và cache cargo của máy, nên cả hai phía dùng đúng một bản Rust. Cargo chạy `--offline`, container không có mạng.
- `target/windows` tách khỏi `target/`: build script biên dịch trong container có thể không chạy được trên máy có glibc khác.
- Tag image lấy từ hash của Dockerfile, sửa Dockerfile là tự dựng lại. Gói apt không ghim bản, vì Ubuntu gỡ bản cũ khỏi kho.
- Script kiểm tra DLL không cần `libgcc`, `libwinpthread`, `libstdc++`, vì Windows không có sẵn.
- Script viết cho Docker rootless. Với Docker thường, file trong `target/windows` sẽ thuộc root.

## 2026-12-24: Thử bản Windows bằng Wine, headless

`CarSML.exe --headless --smoke-test` chạy bằng Wine trong container không có mạng, đặt trong thư mục `Trò chơi/CarSML`, gọi từ thư mục khác.
Cách này chứng minh exe mở được, tìm đúng PCK và DLL, hàm Rust chạy đúng. Nó không thay việc thử trên Windows thật: chưa đụng tới Vulkan
hay Direct3D, cửa sổ, âm thanh, tay cầm.

## 2026-12-24: Cảnh khởi động `boot.tscn`

`--smoke-test` phải chạy được trong bản đã xuất và không nạp model. Autoload không ngăn được cảnh chính nạp theo, nên cảnh chính là
`boot.tscn`, rồi mới chuyển sang `sample.tscn`. Smoke test gọi lớp Rust qua `ClassDB` để khi thiếu DLL thì báo FAIL, không hỏng script.

## 2026-12-24: Hai crate, `.so` bản dev và `.dll` bản release

Lõi và cầu nối là hai crate, chưa tách thêm. `.so` để thử dùng profile dev (`opt-level = 1`) để giữ kiểm tra tràn số và các kiểm tra chặt của
gdext; `.dll` cho người chơi dùng profile release. `carsml.gdextension` chỉ khai báo hai thư viện mà script có build. PCK để rời, không nhúng
vào exe.

## 2026-12-24: Lõi tự tích phân chuyển động xe, Godot chỉ trả lời câu hỏi về thế giới

Có hai cách chia việc: lõi tính lực rồi Godot tích phân một `RigidBody3D`, hoặc lõi tự tích phân. Chọn cách sau.

- Lõi chạy nhịp cố định 60 Hz, mỗi nhịp 8 bước con cho lốp, phanh, truyền động. Phần lẻ của khung hình được để dành, nên quỹ đạo không phụ thuộc
  FPS và cũng không phụ thuộc `physics_ticks_per_second` của Godot.
- Mỗi nhịp lõi hỏi qua trait `World`: độ cao mặt đường dưới từng bánh, và các điểm thân xe lún vào vật cản. `CarSim` trả lời bằng tia dò và
  `collide_shape` của Godot. Phát hiện va chạm vẫn do engine vật lý của Godot lo, còn lõi tính xung lực bật ra và đẩy hết phần lún trong cùng nhịp.
- Test tăng tốc, phanh, cua, đụng lan can chạy được bằng `cargo test`, với thế giới giả. Đây là điều cách kia không làm được.
- Đánh đổi: xe không tự đẩy được `RigidBody3D` khác. Giao thông sau này cũng nằm trong lõi nên chưa cần. Muốn vật khác va vào xe thì gắn một
  `AnimatableBody3D` theo xe và truyền RID của nó vào `exclude`.

Xe chỉ được đặt vị trí khi `reset`; lúc chạy, vị trí luôn là kết quả của lực và xung lực.

## 2026-12-24: Mức chi tiết của vật lý xe v0.1

- Chuyển động phẳng (dọc, ngang, xoay), có chuyển tải bốn bánh. Thân xe bám theo mặt phẳng dưới bốn bánh, rơi tự do khi hết đường. Chưa có lò xo,
  giảm chấn, lắc thân xe hay lật xe: đó là V02-01.
- Lốp trượt kết hợp dọc và ngang, có đỉnh bám rồi giảm khi trượt hẳn. Tốc độ bánh, động cơ và biến mô giải ẩn, vì lốp rất cứng so với quán tính bánh.
- Biến mô thật (nhân mô-men, tự bò) và ly hợp khóa từ số 2. ABS và kiểm soát lực kéo có trong file xe, tắt được.
- Mặt đường nào cũng là nhựa khô. Cỏ, đường ướt để V02-01.

## 2026-12-24: Thông số xe trong `data/vehicles/*.toml`

Sedan đầu tiên lấy theo model đang dùng. Số ghi `[hãng]` lấy từ
[bảng thông số Volvo S90 T5 dẫn động cầu trước](https://mb.cision.com/Public/23622/4196265/bf819da236b24d9c.pdf); số ghi `[ước]` là ước lượng, chỉnh
để kết quả gần 0-100 km/h 6.8 s, phanh 100-0 trong 35 m và vòng quay 11.4-11.8 m của bảng đó. Không coi mô phỏng là chính xác tuyệt đối.

TOML vì cho phép ghi chú nguồn ngay cạnh từng số. Bản xuất chép `data/` ra cạnh exe chứ không gói vào PCK, để lõi đọc bằng một đường dẫn thường và
sửa thông số không phải build lại. Bộ ZIP phát hành phải gồm thư mục `data`.

## 2026-12-24: Bật lại default-features của gdext

Tắt đi thì gdext chỉ sinh vài lớp cơ bản, thiếu các lớp truy vấn vật lý mà `CarSim` cần. Lần build đầu lâu hơn khoảng một phút.

## 2026-12-24: Repo chuyển sang công khai

Chủ dự án yêu cầu mở public repo `MinhTuan2405/CarSML` để game tự cập nhật từ GitHub Release mà không cần token và không phải tạo repo thứ hai.
Hệ quả: code, ticket và mọi bản ZIP đều công khai. Vì vậy xe người chơi phải đổi dáng đầu và đuôi trước bản ZIP đầu tiên (V01-15), và không được
đưa token, mật khẩu hay dữ liệu riêng vào repo hoặc vào bản phát hành.
