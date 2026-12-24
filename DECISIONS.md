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

## 2026-12-24: Bàn phím và hỗ trợ sang số

- Góc lái lớn nhất tính từ gia tốc ngang 6 m/s² ở tốc độ hiện tại, cộng 1.2 độ bù góc trượt của lốp. Độ nhạy chỉ đổi tốc độ quay vô lăng, không đổi
  góc lớn nhất, nên đặt mức nào giữ hết phím cũng không trượt.
- Hỗ trợ sang số bật sẵn, vì người chơi thử trên Windows nhấn W ở số P mà xe không đi. Nó chỉ bấm hộ: phanh và gạt số vẫn đi qua `set_input` và
  `request_gear`, luật khóa số của lõi giữ nguyên. Tự gạt số bằng tay thì hỗ trợ đứng ngoài cho tới khi nhả cả ga lẫn phanh.

## 2026-12-24: Một camera, hai góc

- Một `Camera3D` trượt giữa hai góc, đi vòng qua nóc xe. Đổi qua lại giữa hai camera thì luôn có một khung hình nhảy.
- Camera ngoài lùi ra từ điểm trên nóc xe, dò bằng một cây cột cao từ mặt đường tới camera. Hộ lan thấp hơn camera, nên chỉ dò quanh camera thì nó
  sẽ đứng bên kia hộ lan.
- `cast_motion` của Jolt trả 1.0 (đường trống) khi hình đã chạm vật ngay từ đầu. Phải hỏi thêm `intersect_shape`.

## 2026-12-24: Menu nằm trên cảnh chơi, cảnh chỉ tải một lần

`boot.gd` mở `ui/shell.gd`; vỏ này tải `main.tscn` và giữ suốt. Ở menu chính, cảnh bị dừng bằng `SceneTree.paused` và một máy ảnh riêng nhìn xe từ
ngoài, nên nền menu là cảnh 3D thật mà gần như không tốn CPU, bấm lái là vào ngay, và phím bấm trong menu không tới được xe. `main.gd` không phải
biết gì về menu. Test lái, chụp ảnh, đo FPS mở thẳng `main.tscn`, không qua menu và không đọc cài đặt của người chơi.

Giao diện thiết kế ở 1920x1080 rồi co theo cửa sổ (`canvas_items`, `expand`), cảnh 3D vẫn vẽ ở độ phân giải thật. Đặt bằng code trong `Settings`,
không đặt trong `project.godot`.

## 2026-12-24: Cài đặt lưu bằng JSON, mặc định toàn màn hình

- `user://settings.json` (Windows: `%APPDATA%/CarSML/`), có số phiên bản, ghi file tạm rồi đổi tên. Khóa nào sai thì riêng khóa đó về mặc định. Dùng JSON
  thay `ConfigFile` vì `ConfigFile` đọc được cả đối tượng Godot, tức là file cài đặt có thể chạy code.
- Mặc định toàn màn hình không viền: chủ dự án thử trên màn hình 1920x1080 và thanh taskbar che mất dòng dưới cùng của cửa sổ. Cửa sổ thì luôn nằm gọn
  trong vùng làm việc. F11, Alt+Enter để đổi.
- Mức Cao đúng bằng cấu hình trước khi có menu, nên số đo của `benchmark.sh` là của mức Cao. Các mức chỉ khác nhau ở bóng, MSAA, SSAO, SSIL, glow, tỉ lệ
  vẽ và tầm nhìn; tầm nhìn ngắn thì sương dày lên cho núi khỏi bị cắt ngang. FPS của mức Thấp và Vừa chưa đo.
- Giới hạn FPS mặc định theo tần số quét màn hình, để card không vẽ thừa cả khi vsync không có tác dụng.

## 2026-12-24: Tự cập nhật

**Quy ước bản phát hành (V01-12 làm theo):**

- Tag `vX.Y.Z`, trùng `version` trong `Cargo.toml` và `config/version`. Không đánh dấu draft hay prerelease thì người chơi mới thấy.
- File `CarSML-vX.Y.Z-win64.zip`, bên trong đúng một thư mục `CarSML/` có `CarSML.exe`, `CarSML.pck`, `carsml_godot.dll`, `data/`. Tên ở tầng ngoài cùng
  chỉ dùng chữ không dấu, số, dấu cách và `. _ -`. Chỉ nén kiểu deflate hoặc không nén. Không có liên kết (symlink).
- File `SHA256SUMS` theo định dạng của lệnh `sha256sum`, có dòng cho file ZIP.
- `scripts/test-update.sh` đóng gói đúng như vậy, có thể dùng làm mẫu.

**Cách làm:** hỏi `releases/latest` mà không chặn giao diện (hết giờ sau 6 giây, lỗi thì im lặng). Bấm Cập nhật thì tải ZIP vào `update-tmp/` cạnh exe, kiểm
SHA-256, kiểm mọi đường dẫn trong ZIP rồi mới giải nén. Game thoát, `apply.cmd` chờ game thoát hẳn, dời file cũ sang `update-tmp/old`, dời file mới vào,
mở lại game; bước nào lỗi thì trả lại bản cũ. Vì chỉ đổi tên trong cùng ổ đĩa nên bước thay rất nhanh và không thể hết chỗ giữa chừng.

- `apply.cmd` là một file cố định, không ghép chuỗi: chỉ dùng đường dẫn tương đối, tên file đọc từ `files.txt` đã lọc ký tự. Nhờ vậy chạy đúng trong
  thư mục có dấu, `&`, `%` hay ngoặc, và tên file lạ không thành lệnh được.
- Chờ game thoát bằng file `running.lock` mở độc quyền, không dò theo mã tiến trình: hệ điều hành tự nhả khi game tắt, kể cả tắt ngang.
- Mọi thứ ở tầng ngoài cùng của ZIP được thay nguyên cả mục, nên file người chơi tự sửa trong `data/` sẽ mất. File khác trong thư mục game và `user://`
  không bị đụng.
- Danh sách máy chủ được phép nằm trong code Rust, không nằm trong `data/update.json`. `http://127.0.0.1` chỉ mở bằng tham số `--update-test`.
- Không bật `use_threads` của `HTTPRequest`: 1 trong 8 lần thử, bấm Hủy lúc đang tải làm game treo; bỏ luồng thì 20 lần không treo. Chưa tìm ra chỗ kẹt
  trong Godot.

**Giới hạn thật:**

- Bản phát hành chưa ký số. `SHA256SUMS` nằm cùng chỗ với file ZIP nên chỉ chứng minh file tải về không hỏng, **không** chứng minh ai làm ra nó. Ai chiếm được
  tài khoản GitHub thì đưa được bản độc cho mọi người chơi. An toàn dựa vào HTTPS và vào tài khoản GitHub, nên tài khoản đó cần bật xác thực hai bước. Muốn
  chặt hơn thì ký file bằng khóa riêng và để khóa công khai trong game.
- Windows có thể hiện cảnh báo SmartScreen vì exe chưa ký.
- Game đặt trong thư mục không có quyền ghi (như `Program Files`) thì không tự cập nhật được, game báo và vẫn chạy.
- Mất điện đúng lúc đang đổi file thì có thể phải tải lại cả gói; bản cũ còn trong `update-tmp/old`.

## 2026-12-24: Đổi dáng đầu và đuôi xe người chơi bằng cách dựng lại vỏ

Kéo đỉnh của lưới gốc thì sơn gợn, còn đổi sang xe khác thì mất cabin đang dùng. Nên `tools/restyle_sedan.py` bỏ hẳn phần vỏ có nét riêng của hãng
rồi dựng lại:

- Mỗi đầu xe trải phẳng thành mặt trụ (u, z). Một mặt cong mịn đi qua mép vỏ gốc và các chỗ vỏ gốc còn phẳng, nên chỗ nối liền cả vị trí lẫn pháp tuyến.
- Hình mới là các đường viền ghi bằng số trong file, muốn đổi dáng thì sửa số. Đầu xe: lưới tổ ong thấp và rộng, đèn mảnh với hai bóng tròn, hốc gió hai bên.
  Đuôi xe: dải đèn ngang suốt bề rộng, biển số chuyển từ cản lên nắp cốp, cản liền với tấm khuếch tán đen, không lộ ống xả. Mâm chín nan thẳng.
- Giữ nguyên tên node, gốc tọa độ và chiều dài 4,96 m. Script dừng nếu thiếu node, sai chiều dài hoặc còn tên hãng trong tên node, vật liệu.
- Tên file model là `player_sedan`, vì `sedan.glb` đã là xe giao thông. File nguồn tải về vẫn mang tên gốc `volvo.glb` để tra được với `CREDITS.md`.
