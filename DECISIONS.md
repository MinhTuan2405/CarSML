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
`boot.tscn`, rồi mới chuyển sang `main.tscn` (trước V01-06 là `sample.tscn`). Smoke test gọi lớp Rust qua `ClassDB` để khi thiếu DLL thì báo FAIL, không hỏng script.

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

## 2026-12-24: Tuyến đường là dữ liệu JSON, cảnh dựng bằng code

`data/roads/cao_toc_mau.json` ghi các đoạn thẳng, cong (độ cong đổi đều nên có đường cong chuyển tiếp), cao độ, mặt cắt, biển và xe. Lưới và va chạm
sinh từ đó lúc mở cảnh. JSON vì Godot đọc được sẵn, Rust sau này cũng đọc được; GDScript không có bộ đọc TOML. Mọi vật đặt theo (lý trình, lệch
ngang) nên đổi tuyến không phải dời từng vật.

Hai đầu tuyến không có tường chắn: đi quá `limits` thì xe được đưa về điểm đầu. Đường còn kéo dài thêm vài trăm mét và cong khuất nên không thấy mép.

## 2026-12-24: Va chạm của đường

- Mỗi hàng hộ lan là một lưới liền suốt tuyến, mặt va chạm trùng chỗ gân tôn nhô ra nhất. Ghép từng hộp thì xe cà dọc dễ vấp vào đầu hộp kế tiếp.
- Dải phân cách giữa là một khối đặc giữa hai mặt hộ lan.
- Mặt đường có hai lớp tam giác cùng độ cao, lệch nhau nửa nhịp. Với một lớp, tia dò của bánh xe thỉnh thoảng lọt đúng khe giữa hai tam giác và bánh
  bị coi là hẫng trong một nhịp (test đâm hộ lan bắt được, 3 lần trong 12 xe).

## 2026-12-24: Bóng đổ bốn tầng, tầng đầu chỉ 2.2 m

Bóng gợn sóng trên tấm cửa, vô lăng, trụ A là do tầng bóng gần nhất dài 16 m, mỗi điểm bóng khoảng 2 cm. Giờ các tầng kết thúc ở 2.2, 14, 60 và 220 m: cabin
nằm trọn trong tầng đầu, cảnh xa vẫn có bóng. Bóng của xe người chơi do bản rút gọn đổ. Bản rút gọn phải kín: bỏ màn hình giữa hay nắp hộc là có đốm nắng lọt vào cabin.

## 2026-12-24: Giảm tải gương

Trước đây mỗi khung hình vẽ 31.9 triệu tam giác, vì xe gần hai triệu tam giác bị vẽ lại cho ba gương và cho bốn tầng bóng của từng khung nhìn.

- Mỗi khung hình vẽ lại đúng một gương, luân phiên. Ở 60 FPS mỗi gương được 20 hình một giây.
- Gương vẽ xe rút gọn (`player_sedan_lod.glb`), cây lưới thưa, không có SSAO, SSIL, glow. Độ phân giải theo cỡ gương trên màn hình.
- Ảnh gương hiện trên đúng mặt kính của model, tách ra khi dựng. Hướng nhìn chỉnh riêng trong `mirrors.gd`, không theo vị trí đầu người lái.
- Ngồi trong xe thì tắt phần vỏ và bánh không thấy được từ ghế lái. Lưới gốc không bị cắt.
- Bỏ SSR ở mọi góc nhìn (nhựa khô không phản chiếu, còn cạnh nhỏ trong cabin bị rắc chấm sáng) và bỏ kiểu bóng mềm dần theo khoảng cách.
  Tổng cộng khoảng 1.3 ms GPU mỗi khung.

## 2026-12-24: Cách đo FPS

`scripts/benchmark.sh` cho mỗi khung hình đúng 1/60 giây trong game (`--fixed-fps 60`), nên lần nào cũng vẽ cùng một loạt khung hình; thời gian đo bằng
đồng hồ thật. Server không có màn hình nên hình đi qua Xvfb. Cảnh rỗng ở 1080p qua Xvfb đã mất 5-6.5 ms mỗi khung vì phải chép hình ra RAM, trong khi ở
320x180 chỉ 0.4 ms. Số FPS báo cáo là số thô, đã gồm khoản đó.

## 2026-12-24: Repo chuyển sang công khai

Chủ dự án yêu cầu mở public repo `MinhTuan2405/CarSML` để game tự cập nhật từ GitHub Release mà không cần token và không phải tạo repo thứ hai.
Hệ quả: code, ticket và mọi bản ZIP đều công khai. Vì vậy xe người chơi phải đổi dáng đầu và đuôi trước bản ZIP đầu tiên (V01-15), và không được
đưa token, mật khẩu hay dữ liệu riêng vào repo hoặc vào bản phát hành.

## 2026-12-24: Đổi dáng đầu và đuôi xe người chơi bằng cách dựng lại vỏ

Kéo đỉnh của lưới gốc thì sơn gợn, còn đổi sang xe khác thì mất cabin đang dùng. Nên `tools/restyle_sedan.py` bỏ hẳn phần vỏ có nét riêng của hãng
rồi dựng lại:

- Mỗi đầu xe trải phẳng thành mặt trụ (u, z). Một mặt cong mịn đi qua mép vỏ gốc và các chỗ vỏ gốc còn phẳng, nên chỗ nối liền cả vị trí lẫn pháp tuyến.
- Hình mới là các đường viền ghi bằng số trong file, muốn đổi dáng thì sửa số. Đầu xe: lưới tổ ong thấp và rộng, đèn mảnh với hai bóng tròn, hốc gió hai bên.
  Đuôi xe: dải đèn ngang suốt bề rộng, biển số chuyển từ cản lên nắp cốp, cản liền với tấm khuếch tán đen, không lộ ống xả. Mâm chín nan thẳng.
- Giữ nguyên tên node, gốc tọa độ và chiều dài 4,96 m. Script dừng nếu thiếu node, sai chiều dài hoặc còn tên hãng trong tên node, vật liệu.
- Tên file model là `player_sedan`, vì `sedan.glb` đã là xe giao thông. File nguồn tải về vẫn mang tên gốc `volvo.glb` để tra được với `CREDITS.md`.
