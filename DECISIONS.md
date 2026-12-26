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

- Một `Camera3D` trượt giữa hai góc, đi vòng qua nóc xe. Đổi qua lại giữa hai camera thì luôn có một khung hình nhảy. (Từ V02-08: chuyển cảnh ngắn, xem mục "Camera sau xe".)
- Camera ngoài lùi ra từ điểm trên nóc xe, dò bằng một cây cột cao từ mặt đường tới camera. Hộ lan thấp hơn camera, nên chỉ dò quanh camera thì nó
  sẽ đứng bên kia hộ lan.
- `cast_motion` của Jolt trả 1.0 (đường trống) khi hình đã chạm vật ngay từ đầu. Phải hỏi thêm `intersect_shape`.

## 2026-12-24: Card rời trên laptop hai card (V01-16)

Laptop của chủ dự án (card tích hợp + RTX 3050 Laptop) báo RTX 0 % khi chơi. Đọc mã nguồn Godot tag `4.8-stable`, commit `6b1d9928d` (đúng bản đang
dùng), các file dưới đây tính từ gốc repo Godot:

- Không ghi driver trong `project.godot` thì Windows dùng **Vulkan** (`main/main.cpp:2390`). Chỉ project tạo mới từ 4.6 mới được ghi sẵn `d3d12`
  (`editor/editor_node.cpp:8559`); project này viết tay nên không có.
- Cả hai driver dùng chung một luật chọn card: chấm điểm theo loại, **card rời hơn card tích hợp** (`servers/rendering/rendering_device.cpp:103-119`,
  `8614-8627`). Luật đảo ngược khi người dùng đặt riêng game ở mức "Tiết kiệm điện" trong Windows (`platform/windows/os_windows.cpp:843`).
- Luật đó chỉ xét card có trong danh sách của driver và cho hiện hình lên cửa sổ. Danh sách của Vulkan do driver của từng hãng khai báo và có thể bị
  lớp phần mềm của hãng lọc bớt: Godot đã phải tắt lớp AMD Switchable Graphics vì lý do này (`platform/windows/rendering_context_driver_vulkan_windows.cpp:43-47`,
  GH-57708). Danh sách của Direct3D 12 lấy thẳng từ Windows, xếp từ mạnh tới yếu (`drivers/d3d12/rendering_context_driver_d3d12.cpp:358-374`), và mọi card
  đều hiện hình được (`:241-244`).
- `NvOptimusEnablement` (`os_windows.cpp:101-104`) là gợi ý cho driver NVIDIA, không phải lệnh chọn card cho Vulkan hay Direct3D 12.

**Kết luận.** Quạt và CPU chạy hết cỡ có nguyên nhân chắc chắn: `vsync_mode=0` và không giới hạn FPS. Còn việc RTX ở 0 % thì **mã nguồn không đủ để
khẳng định**, vì theo luật trên Godot phải tự chọn RTX nếu Vulkan thấy nó. Còn ba khả năng, theo thứ tự cần loại trừ:

1. Vulkan trên laptop không liệt kê RTX hoặc không cho nó hiện hình (driver NVIDIA thiếu, cũ, hay bị lớp phần mềm lọc).
2. Windows đang đặt `CarSML.exe` ở mức "Tiết kiệm điện".
3. Game vẫn chạy trên RTX mà Task Manager hiện sai chỗ: mặc định nó chỉ vẽ vài loại tải của mỗi card.

Dòng `Using Device #` trong log của bản xem trước, hoặc lớp F3 của bản mới, phân biệt được ngay. Cách xem ở STATUS.md.

**Cách sửa.** Giữ Vulkan làm mặc định vì hình ở đó đang đúng và Direct3D 12 chưa được thử lần nào với game này. Lúc mở game
(`game/system/gpu_switch.gd`):

- Đang ở card tích hợp mà Windows báo có card rời thì mở lại một lần bằng `--rendering-driver d3d12 --gpu-index <n>`. Số `n` lấy từ `CarSmlGpu` (Rust), hỏi
  Windows bằng đúng lời gọi và thứ tự mà driver D3D12 của Godot dùng. Luật chọn nằm ở `crates/core/src/gpu.rs`.
- Tiến trình cũ chỉ thoát khi tiến trình mới báo đã vẽ được trên card rời. Nó chết, treo quá 45 giây hay lên nhầm card thì tiến trình cũ chơi tiếp trên card
  tích hợp, báo bằng tiếng Việt, và không thử lại cho tới bản game sau. Lên được rồi mà chết trong 20 giây đầu, hai lần liền, thì cũng thôi.
- Tiến trình mới mang cờ `--relaunched=`, có cờ này là không mở lại nữa. Tắt hẳn bằng `--keep-gpu`, hoặc `GpuSwitch.set_enabled(false)` cho menu cài đặt.
- Người dùng đã tự đặt "Tiết kiệm điện" trong Windows thì không cãi, chỉ báo cách đổi. Đã tự ghi `--gpu-index` hay `--rendering-driver` cũng vậy.
- Không dựa vào "có bộ nhớ riêng" như Godot để nhận card rời: card tích hợp nào cũng có một ít. Lấy mốc 1 GB và loại tên dạng "AMD Radeon ... Graphics".

Đánh đổi: máy rơi vào trường hợp 1 phải mở game hai lần mỗi khi vào, thêm khoảng một lần khởi động. Nếu log của laptop xác nhận trường hợp 1 và Direct3D 12 vẽ
đúng, thì đổi hẳn `driver.windows` sang `d3d12` là gọn hơn.

## 2026-12-24: Vsync và giới hạn FPS mặc định

Vsync bật, và `game/system/frame_limit.gd` giới hạn theo tần số màn hình để vẫn không vẽ thừa khi driver ép tắt vsync. Mất focus còn 20 FPS, thu nhỏ
còn 10 (thấp hơn 8 thì vật lý bị chậm vì mỗi khung chỉ được 8 nhịp). Chỉ file này gán `Engine.max_fps`; menu, cài đặt và phần tải bản mới
gọi `FrameLimit.ask()`, và `scripts/test.sh` báo lỗi nếu có nơi khác gán. Lúc đang tải bản mới thì không giảm khi mất focus. Các chế độ thử trong
`boot.gd` tự tắt vsync và không giới hạn, nên benchmark vẫn đo hết sức card.

## 2026-12-24: `--safe-mode`

Driver phải chọn trước khi Godot khởi động nên cờ này tự mở lại game bằng OpenGL, cửa sổ 1280x720, mức thấp nhất. Máy hỏng tới mức chưa đọc được cờ
đã chết thì chạy `CarSML-an-toan.bat` cạnh exe, nó truyền sẵn các tham số đó. Vulkan và Direct3D 12 cùng hỏng thì Godot tự lùi về OpenGL; nếu OpenGL cũng
hỏng, hộp báo lỗi của Godot là tiếng Anh và chỉ đổi được khi tự build engine.

Trong chế độ này mức đồ họa, toàn màn hình và vsync bị khóa: cài đặt đã lưu, F11 và menu không đổi được, vì đổi lại là có thể hỏng hình lần nữa. File cài đặt
của người chơi giữ nguyên cho lần mở bình thường. Riêng nút Khôi phục mặc định vẫn ghi xuống file, để người bị một cài đặt làm hỏng game tự gỡ được.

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
- File `CarSML-vX.Y.Z-win64.zip`, bên trong đúng một thư mục `CarSML/` có `CarSML.exe`, `CarSML.pck`, `carsml_godot.dll`, `data/`, và `CarSML-an-toan.bat` do
  `build-windows.sh` tạo. Tên ở tầng ngoài cùng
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
- Mép mới giáp nắp ca-pô lấy đúng tọa độ mép cản gốc. Góc trên cản sau gốc có một bậc từng nằm khuất dưới đèn cũ, nên được vuốt xuống tối đa 1 cm.
- Giữ nguyên tên node, gốc tọa độ và chiều dài 4,96 m. Script dừng nếu thiếu node, sai chiều dài hoặc còn tên hãng trong tên node, vật liệu.
- Tên file model là `player_sedan`, vì `sedan.glb` đã là xe giao thông. File nguồn tải về vẫn mang tên gốc `volvo.glb` để tra được với `CREDITS.md`.

## 2026-12-24: Đóng gói (V01-12)

- `scripts/package.sh` chỉ chép những file kể tên vào ZIP, nên file thừa trong `build/windows/` không lọt ra bản công khai.
- `build/windows.stamp` giữ dấu vân tay mã nguồn, dữ liệu và model của bản đã xuất; lệch thì đóng gói sẽ build lại. Bản xuất thiếu model không có dấu.
- Danh sách model bắt buộc lấy từ đường dẫn `res://models/` trong script và tên xe giao thông trong `data/roads/`, không liệt kê tay.
- Xe giao thông thiếu model thì game vẽ hộp mà không cảnh báo, nên `test-package.sh` tìm tên từng model trong `CarSML.pck`.
- Giấy phép: `scripts/package/licenses.py` sinh `LICENSES-THIRD-PARTY.txt`. Crate lấy từ `cargo tree` cho Windows (bỏ dev, build, proc-macro), văn bản lấy
  từ mã nguồn trong `CARGO_HOME`, thiếu là dừng. Riêng gdext không kèm file giấy phép nên dùng bản MPL-2.0 lưu trong `scripts/package/licenses/`. Ở đó còn
  `LICENSE.txt`, `COPYRIGHT.txt` của Godot 4.8-stable và giấy phép MinGW-w64 runtime của image build. Đổi bản Godot hay image thì chép lại các file này.
- Phông: dòng bản quyền đọc từ bảng `name` của `game/tex/font.ttf`, kèm nguyên văn `OFL-1.1.txt` (bản đi theo toolchain Rust). Đổi hay thêm phông thì
  `licenses.py` dừng cho tới khi được cập nhật.

## 2026-12-24: Giảm thời gian CPU mỗi khung hình (V01-04 vòng 2)

Bật tắt từng phần ngay trong một tiến trình, bỏ khâu đưa hình lên màn hình và thu nhỏ hình để GPU không che mất CPU, thì thấy script chỉ mất dưới 1 ms;
tốn nhất là vẽ lại bảng đồng hồ (1.6 ms CPU, 2.4 ms thời gian thật) và cây ở xa (1.8 ms).

- Bảng đồng hồ chỉ vẽ lại tối đa 30 lần mỗi giây khi kim nhích ít. Chữ đổi, hoặc kim lệch quá 3° so với hình đang hiện, thì vẽ ngay; thứ mới cần hiện tức thì
  (đèn báo) thì gọi `request_redraw()`. Hết ga rồi phanh gấp: kim vòng tua nhảy nhiều nhất 8.3° giữa hai lần vẽ, bằng đúng khi vẽ mọi khung hình; nếu chỉ
  giới hạn 30 lần mà không có luật 3° thì là 14.9°. `reading()` vẫn cập nhật mọi khung hình.
- Cây mức xa chỉ còn một vật liệu: thân lấy màu từ đỉnh, đọc ô trắng thêm vào ảnh lá. Cây cách đường trên 90 m gộp theo khu 400 m, tầm nhìn nới 100 m để không
  cây nào biến mất sớm hơn trước. Mỗi khung thêm khoảng 9 % tam giác, đổi lấy ít lệnh vẽ hơn.
- Cột đèn và hai cần là một lưới; mặt đường, vạch, hộ lan chia đoạn 400 m thay vì 200 m.
- GPS vẽ đường một lần cho cả tuyến rồi xoay và dời, không vẽ lại từng điểm năm lần mỗi giây.
- `benchmark.gd` in thêm thời gian từng phần (`cpu_parts_ms_average_median`, xem `dev/frame_parts.gd`). "cpu luồng chính" gồm cả lúc driver chờ GPU và chép hình
  qua Xvfb, nên không phải thời gian CPU thuần của game.
- Các việc trên giảm CPU (quạt, máy có CPU yếu) nhưng không làm `benchmark.sh` nhanh lên: trên server mỗi khung bị chặn bởi GPU cộng khâu chép hình qua Xvfb.
  Muốn FPS ở đó tăng thì phải giảm việc của GPU; đắt nhất là nội thất xe (gần 2 triệu tam giác), SSAO với SSIL, và cảnh ven đường, mỗi thứ 1-1.5 ms.
- `benchmark.sh --small-window` vẽ cảnh ở 1080p rồi thu vào cửa sổ 320x180, gần như bỏ khâu chép hình. (Từ V02-09 mốc của V01-04 tính bằng số này.) Không dùng `force_draw(false)` để bỏ khâu
  đó: đã thử, có khung hình gương không được vẽ mà số vẫn đẹp. Benchmark giờ báo lỗi nếu có gương không được vẽ.

## 2026-12-24: Thân xe 6 bậc tự do tựa trên bốn hệ treo (V02-01)

Thay mục "Mức chi tiết của vật lý xe v0.1".

- Thân xe là một vật rắn (quaternion, ba mô-men quán tính). Mỗi bánh có lò xo, giảm chấn nén và hồi, thanh cân bằng, cao su chặn hai đầu. Bánh không có
  khối lượng riêng theo phương đứng: nó luôn bám mặt đường trong hành trình, nên không mô phỏng được bánh tự rung (khoảng 11 Hz ở xe thật).
- Lực lốp đặt đúng chỗ lốp chạm đường, vuông góc và song song với mặt đường ở đó. Chuyển tải, chúi, nghiêng, dốc tự sinh ra từ đó, không còn công thức
  chuyển tải riêng. Phần chuyển tải đi qua cần treo (tâm lắc, `anti_pitch`) cộng thẳng vào tải bánh.
- `World::ground` trả độ cao, pháp tuyến và độ bám, hỏi một lần mỗi nhịp cho mỗi bánh; trong nhịp coi mặt đường dưới bánh là phẳng. Gờ cao thì bánh lăn lên
  dần chứ không nhảy.
- Xe đứng yên: ma sát nghỉ giữ phần trượt, thân xe vẫn nhún tới khi lò xo tắt rồi dừng hẳn, nên không rung và không bò.
- Đụng vật đứng: xung lực đặt ngang tầm trọng tâm và chỉ đẩy ngang. Hộp va chạm cứng không bẹp như đầu xe thật, đặt lực đúng điểm chạm thì xe lộn vòng.
- Điểm chạm "mặt đường" sâu quá 10 cm bị bỏ: Godot báo cả mặt trên của khối hộ lan, đẩy theo nó thì xe bắn lên trời (test đâm hộ lan bắt được).

**Giữ 8 bước con (480 Hz).** Chạy cùng bộ test với số bước khác nhau:

| Bước con | 0-100 km/h | Phanh 100-0 | Lún khi rơi 0,5 m | Test hỏng |
|---|---|---|---|---|
| 1 | 6,92 s | 35,69 m | 141 mm | có |
| 2 | 7,08 s | 37,19 m | 141 mm | có |
| 4 | 7,18 s | 38,05 m | 143 mm | có |
| 8 | 7,23 s | 38,58 m | 143 mm | không |
| 16 | 7,25 s | 38,80 m | 142 mm | không |
| 32 | 7,27 s | 38,96 m | 142 mm | không |

8 bước lệch 1 % so với 32 bước. Treo không cần nhanh vậy; ABS và lốp mới cần.

## 2026-12-24: Thông số treo và tốc độ tối đa (V02-01)

Không tìm số lò xo, giảm chấn của xe tham chiếu nên mọi số trong `[suspension]` là `[ước]`, chọn theo đặc tính chung của sedan êm: tần số nhún khoảng
1,25 Hz trước và 1,4 Hz sau, giảm chấn khoảng 0,23 khi nén và 0,45 khi hồi, nghiêng khoảng 4 độ mỗi g, chúi khoảng 1,8 độ khi phanh 1 g.

Tốc độ tối đa từ 267 xuống 237 km/h (hãng ghi 230) bằng thông số, không chặn cứng: hệ số cản 0,29 (đầu trên của khoảng 0,26-0,29 hãng ghi), diện tích cản
2,30 m², cản lăn tăng theo bình phương tốc độ, hiệu suất truyền động 0,90, mô-men giảm nhanh hơn sau 5500 vòng/phút. Cái giá là 0-100 km/h từ 7,00 lên
7,23 s, xa số 6,8 s của hãng hơn.

Độ bám đường ướt trong test là 0,7 lần đường khô: mức thường gặp của nhựa ướt, chưa có trượt nước.

## 2026-12-24: Đường truyền độ bám mặt đường (V02-01)

Cả tuyến: khóa `"grip"` trong `data/roads/*.json`, không ghi là 1 (nhựa khô). `player_car.gd` đọc rồi gọi `CarSim.set_road_grip`. Từng chỗ: `set_meta("grip", ...)`
trên thân va chạm của mặt đường, nhân với độ bám cả tuyến. Chưa tuyến nào dùng.

## 2026-12-24: Bản số sàn lấy tỉ số truyền của xe cùng hãng (V02-02)

Xe tham chiếu máy xăng T5 đời 2018 không bán bản số sàn. `sedan_d_mt.toml` lấy hộp 6 cấp M66H và truyền lực cuối 4,267 của S60 T4 2016 (cùng hãng, máy xăng
2.0 tăng áp, cầu trước), ghi `[hãng]`:
[thông số S60 2016](https://www.volvoclub.org.uk/press/volvo2016/168622_Volvo_S60_model_year_2016_Technical_specifications.pdf). Không lấy hộp M66F của
[S90 máy dầu](https://www.volvoclub.org.uk/pdf/s90/206053_Volvo_S90_Model_Year_2018_Technical_Specifications.pdf) vì tỉ số đó hợp với máy dầu vòng tua thấp.
Côn (mô-men, điểm bám), vòng tua chết máy, ngưỡng tự sang số là `[ước]`. Hai file xe chỉ được khác nhau ở `[transmission]`; test lõi so từng mục.

## 2026-12-24: Côn, chết máy và an toàn hộp số (V02-02)

- Côn là ma sát khô làm mượt: mô-men tối đa tỉ lệ bình phương độ bám, giải ẩn chung với bánh và máy như biến mô, nên không rung ở 480 Hz.
- Máy chết khi đang nổ mà quay dưới 450 vòng/phút, hoặc hết xăng. Máy tắt vẫn hãm bằng ma sát khô; xe lăn kéo máy quay trên 700 vòng/phút thì máy nổ lại.
- Nút khởi động như xe bấm nút: đạp côn (tự động: đạp phanh ở P, N) thì đề, không đạp thì chỉ bật điện. Đang chạy thì không tắt máy được.
- Về số thấp làm máy quá vòng tua: hộp tự động và côn tự động từ chối; tự đạp côn thì vẫn vào được như xe thật, vòng tua vọt, bánh trước trượt, có câu nhắc.
  Không mô phỏng hỏng máy.
- Số sàn không có P. Đặt xe xuống thì phanh đỗ điện tử kéo sẵn, nhả khi đạp phanh hoặc vào số.
- Trong `get_state`, `selector` của số sàn là R, N hoặc D (số tiến bất kỳ), số cụ thể ở `gear`, để phần cũ chỉ cần biết tiến hay lùi vẫn chạy.
- Lõi mặc định máy nổ sẵn; game thì theo cài đặt "Tự nổ máy".

## 2026-12-24: Phím côn và các hỗ trợ (V02-02)

- Phím: côn Ctrl (Shift thì Windows bật Sticky Keys khi bấm nhiều lần), E lên số, Q xuống số, X nổ máy.
- Phím chỉ có nhấn và nhả, nên chân côn do `manual_feet.gd` làm: giữ ga mà nhả phím thì côn dừng ở điểm bám tới khi xe bắt kịp máy; không ga mà nhả phím
  thì chân bật khỏi côn và máy chết. Tay cầm, vô lăng sau này gọi thẳng `CarSim.set_clutch`.
- Mặc định vẫn là số tự động, nhấn W là đi. Kiểu lái "Người mới" bật mọi hỗ trợ trừ tự sang số, vì chọn số sàn là muốn tự sang số; "Thực tế" tắt hết, kể cả
  tự vào D, R và máy nổ sẵn.
- Giữ phanh ngang dốc tối đa 3 giây, thôi giữ khi máy kéo đủ. Quá giờ thì xe trôi, như xe thật.
- Đổi hộp số lúc đang lái thì xe đứng lại tại chỗ, đầy bình: hai bản là hai file thông số, không có cách đổi khi đang chạy.
- Màn hình Cài đặt chia hai cột vì thêm năm hàng thì một cột cao quá màn hình.

## 2026-12-24: Đèn, xi nhan, gạt mưa (V02-03)

- Luật nằm ở `crates/core/src/lights.rs`: nhịp nháy, tự trả xi nhan theo góc vô lăng, gạt mưa. Godot chỉ hiện trạng thái, nên đèn ngoài, đèn báo và tiếng
  tích tắc luôn cùng nhịp. Tiếng phát theo bộ đếm `clicks`, `strokes` của lõi.
- Vật liệu đèn nhận ra bằng tên `Lamp_*` do `tools/restyle_sedan.py` đặt. Chỉ đèn cốt và pha đổ bóng. Vệt sáng là ảnh chiếu sinh bằng code, đèn cốt có đường cắt.
- Hành trình cần gạt tính sẵn trong `tools/prep_player_sedan.py` để lưỡi bám kính cong (lệch nhiều nhất 7 mm), lưu thành hoạt cảnh trong model.
- Trời tối (`--night`, `set_night`) chỉ để thử đèn, không có trong menu; ban đêm thật để phiên bản sau.

## 2026-12-24: Ghế và gương (V02-04)

- Mắt mặc định hạ từ 1,14 m xuống 1,095 m. Vành vô lăng nằm gần mắt hơn bảng đồng hồ, nên hạ mắt thì vành che ít đi; nâng mắt như ghi chú cũ thì che nhiều hơn.
- Giới hạn là khoảng trống đo trên model quanh mắt: cách trần, kính, tựa đầu ít nhất 6 cm. Chỉnh ghế tới đó thì thanh trượt dừng, không cộng dồn ngầm.
- Gương chỉnh theo góc mặt kính, hướng nhìn quay gấp đôi như phản xạ thật. Góc mở giữ nguyên nên điểm mù vẫn còn.
- Lưu ở `user://seat.json`, khóa theo tên file xe, tách khỏi `settings.json` để mỗi xe có bộ riêng. Ghi khi đóng màn hình.

## 2026-12-24: Dọn thư mục build (V02-10)

- Nhánh "đã gộp và có commit riêng" là đầu nhánh đã nằm trong `main` nhưng ngoài chuỗi first-parent của `main`. Chỉ so với đầu `main` thì worktree tạo trước lần
  gộp gần nhất, chưa commit gì, sẽ bị coi là đã gộp. Đổi lại, nhánh gộp kiểu fast-forward cũng bị bỏ qua: repo này gộp bằng merge commit.
- Chỉ xóa sáu đường dẫn dựng lại được. Đường dẫn là symlink hoặc có file trong git thì giữ.
- Với `--main`, chính script và các tiến trình cha của nó không tính là đang dùng checkout chính, vì lệnh thường được gõ ngay tại đó.
- Tiến trình chỉ được nhận ra qua thư mục làm việc: tiến trình đứng nơi khác mà ghi vào worktree thì không thấy, khi đó dùng `--keep`.

## 2026-12-24: Chỉnh số đo xe về gần số hãng (V02-06)

Thay phần nói về mô-men sau 5500 vòng/phút và "không chặn cứng" trong mục "Thông số treo và tốc độ tối đa". Từng thay đổi, đo riêng trên xe trước V02-06:

| Thay đổi | 0-100 km/h | Phanh 100-0 | Bò ở R | Tốc độ tối đa |
|---|---|---|---|---|
| Trước V02-06 | 7,23 s | 38,58 m | 8,34 km/h | 236,6 km/h |
| Bám dọc 1,09 lên 1,17 | 7,08 s | 36,49 m | 8,34 | 236,6 |
| Mô-men ở 6000 vòng/phút 265 lên 294 N·m | 7,17 s | 38,55 m | 8,34 | 241,8 |
| Không tải khi gài số 850 xuống 780 vòng/phút | 7,23 s | 38,55 m | 7,60 | 236,6 |
| Cả ba, và giới hạn 230 km/h | 7,02 s | 36,47 m | 7,60 | 228,9 |

- **Bám dọc và bám ngang là hai số** (`tire.grip`, `tire.lateral_grip`), giới hạn lực gộp là elip. Trước đó dùng chung 1,09, vừa cho cua, nên phanh và kéo
  thiếu bám. ABS đã giữ bánh ở khoảng 98-99 % đỉnh nên không có gì để sửa ở đó. 1,17 là số của một lốp du lịch 205/60R15 trong
  [file Magic Formula 5.2](https://eng-tips.com/threads/pacejka-coefficents-for-lateral-dynamics.348016) (dọc 1,1703, ngang 1,0283); không phải lốp của xe
  tham chiếu nên vẫn ghi `[ước]`. Bám ngang giữ 1,09 để cua không đổi.
- **Mô-men 294 N·m ở 6000 vòng/phút** đọc trên đồ thị trong bảng thông số của hãng. Số cũ 265 là ước lượng, hạ thấp để kéo tốc độ tối đa xuống.
- **Không tải thấp hơn khi gài R, D** (`idle_rpm_in_gear`): EPA đo hộp UB80E, có tỉ số truyền gần như trùng hộp của xe này, 601 vòng/phút ở D so với 654 ở N
  ([SAE 2020-01-1286](https://www.epa.gov/sites/default/files/2020-05/documents/sae-2020-01-1286-benchmark-2018-toyota-camry-ub80e-eight-speed-auto-trans.pdf),
  bảng 5). Lấy cùng tỉ lệ 0,92. Ở P, N vẫn 850.
- **Giữ hiệu suất truyền lực 0,90.** Hình 9 của tài liệu EPA cho khoảng 0,88-0,91 ở số 1 tới số 3, là các số dùng khi chạy 0-100.
- **Tốc độ tối đa do điện tử giới hạn** (`engine.speed_limit_kmh`): ga giảm dần trong 1 m/s quanh 230 km/h, không phanh. Bảng của hãng không ghi điều này; đó
  là suy luận: cùng thân xe, bản D4 140 kW cũng đạt 230 và D5 173 kW đạt 240, nên bản 187 kW dừng ở 230 không phải vì cản gió. Muốn bỏ thì đặt số thật lớn.
- Phanh vẫn dài hơn số hãng 1,5 m, trong khi riêng lúc phanh chưa ăn hết đã mất khoảng 2 m (`BRAKE_LAG` 0,08 s). Không hạ độ trễ hay nâng độ bám thêm để khớp hẳn.
- **Côn giải ẩn bằng độ dốc cát tuyến** (mô-men chia độ trượt, như lốp) thay cho tiếp tuyến. Lỗi có từ V02-02: côn trượt hẳn thì tiếp tuyến bằng 0, mô-men đảo
  chiều mỗi bước con, nên sau khi chết máy bánh trước có thể quay ngược còn xe trôi thêm vài giây (10 trong 236 cách nhả côn). Độ bám dọc mới làm test
  `manual_keys` rơi đúng vào lỗi này.

## 2026-12-24: Tay cầm (V02-05)

- Một bộ lái cho cả hai thiết bị: `keyboard.gd` hỏi thêm `input/gamepad.gd`, nên hỗ trợ sang số, câu nhắc, số sàn dùng chung. Không có "chế độ tay cầm": ga, phanh
  lấy cái lớn hơn, lái theo cần khi cần ra khỏi vùng chết. Đang lái bằng cần mà nhấn một phím thì xe không mất lái.
- Cần và cò đi thẳng vào `set_input`. Cần nhân với giới hạn lái theo tốc độ như phím; lõi vẫn giới hạn tốc độ quay vô lăng. Nút gán cho ga, lái thì làm mượt như phím.
- Nút mặc định: RT ga, LT phanh, cần trái lái, A phanh tay, B và X lên xuống số, LB côn, RB nổ máy, Y camera, D-pad trái phải xi nhan, D-pad lên đèn, View và D-pad
  xuống gạt cần số (để tắt hỗ trợ vẫn rời P được), nhấn cần trái còi, cần phải nhìn quanh, nhấn cần phải nhìn sau, Start tạm dừng.
- Côn là nút: `manual_feet.gd` nhả côn thay người chơi, như phím Ctrl.
- Rung: lõi không báo va chạm ra ngoài, nên nhận ra bằng vận tốc đổi quá 25 m/s² và bằng khoảng cách góc xe tới mặt hộ lan. Ngưỡng là số ước.
- Rút tay cầm đang dùng thì buông hết và tạm dừng kèm lý do. Nút giữ từ trong menu bị bỏ qua tới khi nhả, để A ở "Tiếp tục" không kéo phanh tay.

## 2026-12-24: Gán lại phím (V02-05)

- Mọi hành động chung một ngữ cảnh vì đều dùng được khi đang lái; phím của menu (`ui_*`) là ngữ cảnh khác nên không tính là trùng.
- Mỗi hành động một ô bàn phím: đổi phím chính, giữ phím phụ. Trùng thì hỏi, đồng ý thì hành động kia nhận phím cũ, nên đổi chỗ không làm việc nào mất phím nếu
  bên lấy đã có phím.
- Khóa Esc, Start (tạm dừng) và F11, để luôn mở được menu.
- `user://controls.json` chỉ ghi hành động khác mặc định, nên bản sau đổi mặc định thì người chưa đổi vẫn nhận. Đọc xong mà hai hành động chung phím thì cái đã đổi về mặc
  định. `--reset-settings` xóa cả phím đã gán; nút "Khôi phục mặc định" trong Cài đặt thì không, màn hình Điều khiển có nút riêng.

## 2026-12-24: Tiếng và chuyển động của hộp số (V02-07)

- **Lõi chỉ thêm bộ đếm `grinds`.** Vào số và chết máy đọc được từ `gear`, `selector`, `engine`, nhưng rít số thì không: bàn phím xin lại số ở mọi khung hình
  trong 0,35 giây nên `refusal` lặp lại. Các lần nghiến cách nhau dưới 0,2 giây tính là một lần gạt. Bộ đếm không tham gia chuyển động.
- **Khi nào rít**: chưa cắt côn mà máy hoặc xe đang quay; vào số ngược chiều đang chạy; hoặc vào được nhưng trục phải quay quá 1,05 lần vòng tối đa (số 1 ở
  100 km/h). Máy tắt và xe đứng yên thì im. Côn tự động thì im, vì hỗ trợ chặn cần từ trước. Vào được số thì tiếng rít tắt ngay.
- Số tự động chỉ kêu khi cần số đổi ô. Hộp số tự lên xuống số ở D thì cần đứng yên nên không kêu.
- Tiếng đề chỉ phát khi lõi đang đề. Trước đó vào cảnh với máy nổ sẵn cũng nghe tiếng đề.
- **Dựng cần số mới** (`tools/shifter_sedan.py`): model gốc chỉ có núm điện tử cao 4,5 cm, không có rãnh. Dùng bệ hở có rãnh và chữ thay cho bọc da, để nhìn là
  biết đang ở số nào và cần nghiêng không làm rách bọc. Mỗi hộp số một bộ, game hiện bộ đang dùng. Bản rút gọn cho gương và bóng không có cần số.
- R của số sàn nằm ngoài cùng bên trái, phía trước, cạnh số 1. M của số tự động nằm lệch về phía người lái, ngang D.
- **Test đề-pa dùng thêm dốc 10 % dựng trong test**: tuyến mẫu dốc nhất 1,36 %, dưới ngưỡng 2 % để hỗ trợ ngang dốc làm việc, và cản lăn giữ gần hết xe.

## 2026-12-24: Camera sau xe (V02-08)

- **Đổi góc là chuyển cảnh ngắn**: tối dần 0,12 s, camera đổi chỗ ở khung hình tối hẳn, sáng lại 0,2 s. Mắt tài xế nằm trong thân xe kín nên mọi đường trượt liền đều phải
  cắt qua nóc, kính hay cửa; đi vòng chỉ đổi chỗ cắt. Bấm lại khi chưa tối hẳn thì ở nguyên góc cũ. Dòng phím và tốc độ vẫn sáng trong lúc đó.
- **Vật chắn camera nằm ở lớp va chạm 2** (`Layers.CAMERA_ONLY`). `CarSim` và xe giao thông chỉ hỏi lớp 1 nên vật lý xe không đổi. Hình sinh ngay trong hàm vẽ cột, biển,
  giá, cây của `roadside.gd`, từ cùng vị trí và kích thước. Tất cả là hình trong một `StaticBody3D`, không thêm node hay lệnh vẽ, không đụng việc gộp lưới.
- Cột mảnh nên cách dò cũ (chỗ đang đứng, giữa đường và đích) lọt mất. Khi xoay thì dò cả cung, mỗi 0,25 rad; khi nhìn ngang lúc đang chạy thì dò trước quãng đường của
  0,6 giây tới, chỉ với lớp 2. Không dò trước hộ lan kiểu này, vì lao chéo về phía hộ lan thì camera sẽ co sát vào xe quá sớm.
- Trên tuyến mẫu, hộ lan và dải phân cách luôn chặn camera trước khi nó tới cột. Test `chase_blocks` vì vậy bỏ hộ lan đi. Phần này có ích khi có đường không hộ lan.
- **Tốc độ và số lấy từ `dashboard.reading()`**, không tính lại từ `state`, nên góc màn hình và bảng đồng hồ không bao giờ hiện khác nhau.

## 2026-12-24: Mạng đường sinh từ dữ liệu (V03-02)

- **Hình học sinh trong lõi Rust** (`crates/core/src/road/mesh.rs`), Godot chỉ gắn vật liệu. Lưới vẽ, lưới va chạm, đồ thị làn và chỗ đặt vạch lấy từ cùng một mặt cắt
  nên không lệch nhau được, và test không cần Godot: `tests/road_mesh.rs` rải điểm khắp mạng, mỗi điểm phải có đúng một mặt đường ở đúng độ cao.
- **Một định dạng, không giữ bộ đọc cũ.** `cao_toc_mau.json` đổi sang định dạng mới bằng khóa `alignment`, lệch tim đường cũ dưới 2 mm (so với 801 điểm ghi lại từ bản cũ).
  Số lệnh vẽ và số tam giác ở năm góc chụp bằng đúng bản cũ.
- Đoạn mới dùng `points` (đỉnh và bán kính): dời một nút thì đường tự đi theo. `alignment` không làm được điều đó, chỉ giữ cho tuyến đã có.
- **Nút giao phẳng**, bằng cao độ của nút, tới 3 m sau mép. Đa giác nút dùng chung đỉnh với hàng cuối của từng nhánh nên không có khe.
- **Chỗ nhập, tách**: mặt đường chính nới ra tới mép ngoài của đường dẫn, từ mũi tách tới nút. Đường dẫn bắt đầu bằng một hàng đỉnh chéo nằm đúng trên mặt cắt của đường
  chính. Hai mặt đường chồng lên nhau rồi nâng nhẹ một mặt thì đơn giản hơn nhưng có gờ và nháy hình.
- Vân nhựa tính theo tọa độ thế giới thay vì dọc đường, nên liền qua mọi mối nối. Trên đường cong vân không xoay theo đường; nhựa hạt mịn nên không nhận ra.
- Va chạm giữ cách của v0.1: hai lớp cùng độ cao, lệch nửa nhịp, để tia dò của bánh không lọt khe. Mỗi mối nối và mỗi nút có thêm mảnh chờm qua.
- **Tuyến đi nhìn như một con đường (s, x)** nên GPS, giao thông, tài xế máy và cảnh hai bên dùng lại được. Đường gốc của tuyến dịch êm trong 120 m sau chỗ nhập, vì tim đường
  dẫn không trùng tim cao tốc. Mặt cắt đổi theo `s` thì hỏi `path.lane_x(s, làn)`, `edge_at(s, bên)`; các biến cũ (`path.rail`...) đúng cho tuyến có mặt cắt không đổi,
  còn trên mạng thì `path.follow` cập nhật chúng theo chỗ xe đang ở.
- Dữ liệu sai thì không dựng gì cả và liệt kê hết lỗi một lần. Khóa lạ cũng là lỗi, để gõ sai tên khóa thì biết.
- **Ngưỡng kiểm (bán kính, độ dốc, tĩnh không) và kích thước vạch là số ước**, chọn để bắt lỗi nhập liệu, chưa đối chiếu quy chuẩn. V05-01 đối chiếu biển và vạch.
- Chưa có vòng xuyến: phần này chỉ làm nếu kịp.

## 2026-12-24: Mốc 60 FPS của V01-04 đo bằng `--small-window` (V02-09)

Điều phối viên quyết định: mốc tính bằng `scripts/benchmark.sh 3 --small-window`. Cảnh vẫn vẽ đủ 1920x1080 rồi thu vào cửa sổ nhỏ, bỏ khâu chép hình của Xvfb, thứ chỉ
có trên server không màn hình. Số đo ngày 2026-12-24 trên main 5e32f2f, RTX 3060, tải server lên tới 55:

| Cách đo | Trung bình ba lần | 1 % thấp |
|---|---|---|
| `--small-window` (tính mốc) | 83,6 / 78,7 / 88,5 | 35,5 / 44,3 / 70,7 |
| Cửa sổ Xvfb 1080p, cùng lúc | 53,5 / 32,8 / 31,9 | không ghi lại |

Đây là số trên server; laptop RTX 3050 chưa đo. Báo số FPS ở đâu cũng phải kèm cách đo, và `scripts/package.sh` từ chối phần FPS không có dòng "Cách đo:".

## 2026-12-24: Dọn cảnh báo và test chập chờn (V02-09)

- **Sập signal 11 là lỗi tranh chấp trong bộ trộn âm thanh của Godot 4.8.** Luồng trộn chép bảng âm lượng theo bus của từng tiếng mà không giữ chỗ; luồng chính thay bảng
  rồi xóa bảng cũ sau hai khung hình. Dưới `--fixed-fps` headless hai khung hình chưa tới 1 ms, nên luồng trộn bị ngắt đúng lúc là đọc vùng nhớ đã xóa. Dòng
  `propagate_notification` lên `/root` chỉ là hệ quả: trình bắt sập của Godot tự gửi thông báo "đang sập" từ luồng bị sập. Dựng lại được mọi lần bằng cách giữ riêng
  luồng trộn 25 ms ở chỗ đó. Autoload `system/mixer_guard.gd` lấy rồi trả khóa bộ trộn mỗi khung hình, nên không bảng nào bị xóa khi lượt trộn còn dở. Game thật
  cũng dính về lý thuyết (FPS cao, máy nghẽn), nên bộ gác chạy cả ngoài test.
- **Rò tài nguyên lúc thoát là các tiếng đang phát**: Godot dừng tiếng khi node bị xóa, nhưng luồng trộn cần thêm vài lượt mới trả. Cùng autoload đó chờ ở
  `NOTIFICATION_PREDELETE`; nó đứng đầu danh sách autoload nên bị xóa sau cùng. Một chỗ này dùng cho mọi đường thoát, thay cho việc chờ ở từng bài test. Camera rò ở chế độ
  chụp là `Camera3D` tạo sẵn mà không gắn vào cây.
- **Jolt "maximum number of jobs"**: xe giao thông là `AnimatableBody3D`, tức thân kinematic luôn thức, nên mỗi nhịp Jolt chia việc cho mọi luồng dù không có gì để giải. Máy
  bận thì việc cũ chưa kịp thu hồi đã tới nhịp sau và đầy 2048 chỗ. Đổi sang `StaticBody3D`: lõi chỉ dò hình dạng, không đọc vận tốc của vật. Số lần đánh thức luồng phụ trong
  bài `route` từ 1.736.074 còn 192. Sau này có `RigidBody3D` cần bị xe giao thông đẩy thì phải xem lại.
- **Thu âm khóa theo số mẫu** (`audio/mix_recorder.gd`): cảnh thu giữ khóa bộ trộn, chỉ thả cho trộn từng khối khi mô phỏng đã đi tới đó. Trước đây hai bên cùng chạy theo
  đồng hồ thật nên máy bận là lệch. Movie Maker của Godot (`--write-movie`) không chạy được headless. Hai lần thu giờ giống nhau từng byte. Bản thu lưu 32 bit, nhưng đo ở
  16 bit như trước, vì 32 bit còn giữ cả vòng lặp đang phát ở mức câm -80 dB.
- **Danh sách ảnh nằm trong script chụp**, không lấy từ game: game hỏng từ đầu thì không tự khai được là thiếu gì. Ảnh lạ cũng là lỗi, để danh sách không cũ đi.
- **Log của `build-all.sh` không được có ERROR, WARNING ngoài danh sách `expected_warnings`** trong `scripts/lib.sh`. Dòng do ca âm gây ra vẫn in, có `[MONG ĐỢI]` ở đầu.
- Lớp F3 dời sang phải cột nút khi menu chính đang mở; lúc lái giữ chỗ cũ.

## 2026-12-24: Bản phát hành không mang đường dẫn máy dựng (V02-09b)

- `carsml_godot.dll` của gói 0.2.0 đầu tiên chứa 136 chuỗi `/home/<tên tài khoản>`: rustc ghi đường dẫn file nguồn vào thông báo panic. `scripts/lib.sh` đặt
  `--remap-path-prefix` cho bản `.so` (DLL: xem gạch đầu dòng dưới): repo thành `/carsml`, `CARGO_HOME` thành `/cargo`, `RUSTUP_HOME` thành `/rustup`, phần còn lại
  của home thành `/home/build`. Thông báo panic vẫn còn đủ tên file và dòng. Không dùng `.cargo/config.toml` vì nó không nhận biến môi trường. Gõ `cargo` tay thì không
  có cờ này, nên cargo dựng lại khi đổi qua lại với script.
- `scripts/test-package.sh` quét mọi file trong gói, chỉ tìm dữ liệu của máy đang dựng (HOME, CARGO_HOME, RUSTUP_HOME, gốc repo, tên tài khoản), lấy lúc chạy.
  `/home/runner` trong `CarSML.exe` là của máy dựng export template Godot, không tính. Phần nén bên trong PCK không quét được theo cách này.
- DLL vẫn còn 20 chuỗi `_head__home_<tài khoản>_...`: tên ký hiệu của thư viện import (raw-dylib) đặt theo đường dẫn file tạm trong thư mục target, dấu `/` đã
  thành `_`, nên remap không đổi được. `build-windows.sh` nay gắn repo, target, `CARGO_HOME`, `RUSTUP_HOME` vào `/carsml`, `/carsml-target`, `/cargo`, `/rustup` trong
  container, nên trong đó không có đường dẫn riêng nào để ghi và không cần remap. Không chọn gỡ bảng ký hiệu (strip): mất tên hàm trong backtrace, mà đường dẫn vẫn
  đi vào bản dựng. `test-package.sh` tìm tên tài khoản ở mọi dạng, không phân biệt hoa thường, và các đường dẫn ở cả dạng đổi thành `_`.

## 2026-12-24: Bộ dựng phố Việt Nam (V03-01)

- **Mọi nhà, cột, cây, xe máy sinh bằng mã từ tham số và seed**, không dùng model tải về: không có bộ nhà ống Việt Nam nào vừa đủ biến thể vừa rõ giấy phép, và tuyến 5-8 km
  cần nhiều nhà khác nhau hơn số model có thể chứa trong gói.
- **Một vật liệu, một `Texture2DArray` 16 lớp cho mọi thứ đục.** Mỗi khối phố dài 27 m gộp thành một lưới `base`, một lưới `detail` ẩn sau 75 m, một lưới biển hiệu, một lưới lá.
  Màu, loại bề mặt, độ bóng nằm trong đỉnh. Nhờ vậy cả ngã tư khoảng 600 lệnh vẽ tính cả bóng đổ và gương. Ai thêm vật liệu riêng cho từng nhà thì test `town` báo FAIL.
- **LOD cộng thêm, không thay lưới**: khối xa chỉ mất phần chi tiết nên không thấy nhà đổi hình. Cây, xe máy là `MultiMesh` có bản gần và bản xa.
- **Dây điện nở ra cho đủ một điểm ảnh trong shader**, vì dây 1 cm ở xa mảnh hơn điểm ảnh và đứt nét. Phản chiếu của dây và lá để gần 0: nhìn sượt thì chúng trắng xóa.
- **Nhà chọn kiểu ngay khi gọi `create`**, lưới tính sau và chạy được ở luồng phụ. `seen` dùng chung giữa các dãy nên thứ tự gọi phải cố định thì kết quả mới lặp lại được.
- **Bó vỉa cao 15 cm có mặt vát 10 cm trong hình va chạm**, để bánh xe leo được khi chạy chậm. Nhà là hộp va chạm; cây, cột là trụ; hàng xe máy là một hộp.
- **Không khí trong phố chỉnh từ ngoài** (`atmosphere.gd` ghi vào `Environment` đang chạy, có mức 0-1) để cao tốc giữ nguyên và V03-03 chuyển dần khi vào phố.
- Test headless không đếm được lệnh vẽ, nên chặn số mặt lưới của cảnh (ngưỡng 900, hiện khoảng 700); số lệnh vẽ thật do `tools/shoot.sh town` và `scripts/benchmark.sh ... --town` in.

## 2026-12-24: Lưu chuyến đi (V03-07)

- **Lưu ở `user://saves/`, tức `%APPDATA%\CarSML\saves`**, không phải `%LOCALAPPDATA%` như đặc tả ghi. Godot đặt `user://` ở `%APPDATA%` và cài đặt, phím, tư thế ghế
  đã nằm đó; tách riêng file lưu sang chỗ khác thì người chơi phải tìm ở hai nơi. Không lưu trong thư mục game: bản cập nhật thay file ở đó, và thư mục có thể không cho ghi.
  Trình cập nhật chỉ đụng thư mục cài: có test đọc `apply.cmd`, và `scripts/test-update.sh` đặt sẵn một file lưu rồi so từng byte sau khi cập nhật.
- **Lưu toàn bộ trạng thái mô phỏng**, không chỉ vị trí và tốc độ: chạy tiếp từ file trùng từng bit với xe không dừng, nên so được bằng test. Vị trí là tọa độ thế giới kèm
  tên file tuyến và tên tuyến, không dựa vào lý trình, để mạng đường mới không làm hỏng ý nghĩa của nó.
- **JSON có version và checksum.** Ghi vào `trip.tmp`, đẩy xuống đĩa, đổi `trip.json` cũ thành `trip.backup.json`, rồi đổi tên file mới. File hỏng, file của bản game mới hơn,
  tuyến hay xe không còn thì đổi tên thành `trip.broken-N.json`, không xóa.
- **Tự lưu ghi ở luồng khác.** Luồng chính chỉ chụp trạng thái và viết JSON, đo được khoảng 0,3 ms một lần (bản dev, Linux). Lúc rời game thì ghi ngay tại chỗ, xong mới thoát.
- **Xe đang chạy lúc lưu thì mở lại ở menu tạm dừng**, giữ nguyên tốc độ. Xe đang đứng thì vào lái luôn.
- **Chuyến chưa đi quá 5 m thì không lưu**, để mở game rồi thoát ngay không sinh ra chuyến dở. Về điểm đầu giữa đường là bỏ chuyến cũ.
- **Hộp số của chuyến thắng cài đặt**: tiếp tục chuyến số sàn thì cài đặt đổi theo. Các hỗ trợ lái thì theo cài đặt hiện tại.
- **Xe giao thông không lưu**, xếp lại quanh người chơi. Xe đi sau vào ở tốc độ đã nhường, vì người chơi có thể đang đứng giữa đường.

## 2026-12-24: GPS và chọn tuyến (V03-05)

- **Đích cố định, đường thì đổi.** Đi sai thì tìm đường từ đoạn và chiều đang chạy tới đích của tuyến trong file. Chỉ đi theo liên kết làn nên không có lệnh quay đầu giữa
  đường, ngược chiều hay lùi. Đã qua chỗ được đổi làn trước vạch dừng thì ưu tiên hướng đi được từ làn đang đứng.
- **Lệch là đi quá 12 m trên đường khác**, để chệch làn ở mũi tách hay góc nút không bị tính. Ra lề hay bãi đỗ cách tuyến dưới 30 m thì vẫn là đang theo tuyến.
- **Tìm đường ở luồng phụ.** Đo trong game (bản dev, đường 2,2 tới 3 km): 2,2 tới 2,9 ms, gần hết là dựng bảng theo từng mét, nên vượt mốc 2 ms; luồng chính bận khoảng
  0,3 ms để đổi đường. Câu "Đang tìm đường lại" giữ 1,5 giây cho kịp đọc.
- **Đường mới là một `RoadPath` khác trên cùng mạng**, cảnh và giao thông giữ tuyến trong file: không phải dựng lại cảnh giữa lúc lái. Đổi lại, đoạn ngoài tuyến không có cây, cọc
  và xe giao thông.
- **Không còn đường đúng luật thì nói thẳng** "Không có đường hợp lệ từ đây" và thử lại 2 giây một lần. Xe lạc tới đầu cụt của mạng thì được đưa về điểm đầu, vì qua đó là hết mặt đường.
- **File lưu thêm `segments`**, các đoạn đang đi khi khác tuyến trong file; không bắt buộc nên không tăng version. Lúc lạc đường thì không lưu lý trình, mở lại dò theo vị trí.
- **Mở game là mở đúng mạng của chuyến đang lưu**: `trips.peek()` đọc file lưu trước khi dựng cảnh, không so với cảnh, chỉ đòi file đường và tuyến còn đó.
- **GPS không hiện giới hạn tốc độ** vì số trong dữ liệu chưa đối chiếu. Thời gian còn lại có dùng các số đó, nên màn hình chọn tuyến ghi là ước tính.
- **Mục của §12 chưa có dữ liệu thật thì không có nút**: phí đường bộ, trạm dừng, thời tiết, khung giờ, tránh thu phí.
- Tay cầm hết nút trống, nên chỉ "Xem cả tuyến" có gán sẵn (cần phải xuống); bốn phím GPS còn lại gán được trong màn hình Điều khiển.

## 2026-12-24: Chuyến đi và giao thông trên mạng đường (V03-02)

- **File lưu ghi thêm mã tuyến và lý trình.** Vị trí xe vẫn là tọa độ thế giới. Lý trình chỉ để biết đang ở lượt nào khi tuyến qua một nút giao nhiều lần; nó không khớp chỗ xe
  đứng quá 5 m (dữ liệu đường đã đổi) thì bỏ qua và dò theo vị trí. Hai mục này không bắt buộc nên không tăng version của định dạng.
- Xe giao thông ngược chiều không có làn trên đường một chiều thì nhảy tới chỗ kế tiếp có làn và còn trống. Tuyến có mặt cắt không đổi như cao tốc mẫu không đi qua nhánh này.

## 2026-12-24: Biển báo và đèn tín hiệu (V03-04)

- **Căn cứ là QCVN 41:2024/BGTVT** (Thông tư 51/2024/TT-BGTVT), đọc bản đăng Công báo ngày 2026-12-24. 43 mã, 24 mã đối chiếu đủ. Hình trong bản Công báo là ảnh xám, nên
  màu suy từ mô tả bằng chữ và độ xám; mã nào còn điều chưa đọc được trong nguồn thì `validation_status` là `chua_doi_chieu` và `unverified` kể rõ điều gì. Lõi từ chối thư viện ghi
  đã đối chiếu mà `unverified` còn mục. Dự án chưa nhờ người có chuyên môn xem lại.
- **Hình biển vẽ bằng mã** (`tools/signs/draw_atlas.py`) theo lưới z của phụ lục M, không tải hình nào. Biển có chữ không vẽ sẵn: chữ lấy từ dữ liệu đường và xếp lúc dựng cảnh
  từ ô chữ trong cùng tấm ảnh. Mọi biển, cột chung một ảnh, một vật liệu, mỗi chỗ một lệnh vẽ.
- **Đèn là hàm của thời gian.** Lõi chỉ nhận số giây; chuyến lưu thêm `signal_seconds` (không bắt buộc, không tăng version). Hai làn cắt nhau cùng xanh là lỗi dữ liệu, tính từ
  hình học của liên kết làn. Rẽ trái chung pha với xe đối diện được miễn vì đó là tình huống nhường đường bình thường.
- **Biển P.127 tự sinh cho cả hai chiều ở mỗi lần đổi giới hạn**, để người làm đường không quên. Khai biển riêng trong vòng 20 m thì thôi tự sinh.
- **Phản quang ban đêm có hai phần**: ánh sáng rọi thẳng (đèn pha) tính trong `light()`; đèn cốt cắt dưới tầm biển nên phần tán xạ do shader tự cộng, chỉ khi trời tối và đèn bật.
  Độ sáng là số chỉnh bằng mắt [ước]. Ban ngày phần này bằng 0.
- **Biển chỉ hướng I.414 trong phố thử dùng cỡ `duong_doi`**, lớn hơn cỡ đô thị: ở 1080p, chữ của cỡ đô thị cách 30 m chỉ cao khoảng 3 điểm màn hình.
- **Biển cũ của cao tốc mẫu giữ nguyên** trong `roadside.gd`: chuyển sang thư viện thì đổi hình đoạn mẫu đã duyệt mà chưa ai cần.
- Test nhìn thấy biển: năm điểm trên tấm biển, thấy ba là thấy; xét 60 m tới 12 m trước biển, lúc biển nằm trong 20 độ quanh hướng xe chạy; khuất quá một phần tư quãng là lỗi.
  Các ngưỡng này là số ước. Bản headless của Godot trả vị trí rỗng cho `MultiMesh`, nên test tự ghi lại từng cây.

## 2026-12-24: Tuyến Hà Nội - Hải Phòng, chặng 1 (V03-03)

- **Hình học tự dựng theo đặc trưng của hành lang**, không chép đường có thật: `data_source` và `validation_status` trong file ghi rõ. Biển chỉ dùng "Hà Nội", "Hải Phòng";
  tên phố là tên đặt ra.
- **Cảnh hai bên sinh từ khóa `zone` của từng đoạn**, không đặt tay trong code. Đoạn phố dùng `TownStrip`, ngoại thành do `suburb.gd` rải, còn lại là `roadside.gd` như cũ.
  Lưới sinh ở nhiều luồng: 2,0 giây cho phố và ngoại thành, cả cảnh 3,8 giây ở bản headless chạy một mình (tải máy 9); có GPU khoảng 4,7 giây khi tải máy 44.
- **Bó vỉa trong phố do cảnh dựng** (`border: town`), lõi chỉ chừa chỗ, để góc phố bo tròn liền với vỉa hè. Đoạn có bãi đỗ thì lõi dựng, vì phải hạ bó vỉa ở cổng.
- **Phố ngang tắt ở 300 m, phố trên tuyến ở 650 m** (`visibility_range`): phố ngang khuất sau dãy nhà nên không mất gì, mà bớt lệnh vẽ. Cây và cột tránh các chỗ dữ liệu đã
  dành cho đèn, biển (`keep_clear`) và đường nhìn tới biển (`signs.keep_clear`). Cột điện gần nút phải đứng xa nút hơn cột đèn nhắc lại, không thì che đúng đèn đỏ.
- **Bóng cây trong gương và bóng cây xa hơn 42 m vẽ từ khối đặc**, không từ lá đục lỗ: mỗi gương từ khoảng 2,0 xuống 1,1 ms, phố từ 68,5 lên 78,7 FPS (một lần đo trước, một lần sau).
  Cây gần của camera chính vẫn đổ bóng từng đốm nắng như cũ.
- **Biển tốc độ đặt cách đầu đoạn ít nhất 50 m**, biển trên đường dẫn đặt ở đoạn thẳng: gần nút hay trong khúc cong thì người lái không kịp thấy. Biển thiếu mã thì để chỗ trống,
  không thêm mã chưa đối chiếu. Tuyến dùng `CT.00` để không ai tưởng là số hiệu thật.
- **Tuyến mặc định là hằng `ROAD` trong `main.gd`**, mở qua `open_route` của V03-05; chuyến cũ ở cao tốc mẫu vẫn tiếp tục được. Các test cũ được ghim vào `cao_toc_mau` để số đo so được với trước.
- **Xe giao thông chạy trên tuyến riêng** (`traffic_route`), dọc cả cao tốc, nên không lạc vào phố khi phố chưa có giao thông (v0.4).
- **Phố Bờ Đê nối hai phố ngang phía nam đại lộ**, để rẽ nhầm ở ngã tư thứ hai thì GPS còn đường đưa về tuyến. Các phố ngang khác là phố cụt: rẽ vào thì GPS báo không có
  đường, đi hết phố thì xe được đưa về điểm đầu.
- **Cảnh và xe giao thông theo vị trí trên tuyến trong file** (`_scene_place` ở `main.gd`), không theo đường GPS tính lại, vì chúng chỉ dựng một lần theo tuyến đó.
- **`internal`** đánh dấu tuyến chỉ dành cho xe giao thông, để màn hình chọn tuyến không hiện nó.

## 2026-12-24: Tải cảnh theo đoạn và mức đồ họa (V03-06)

- **Kế hoạch giữ suốt, còn lưới thì dựng khi cần.** Mỗi phần cảnh lập kế hoạch tất định một lần (nhà nào, cột nào, biển nào, mỗi thứ một seed riêng) rồi khai từng `Piece` với
  `world/stream.gd`. Gỡ rồi dựng lại một đoạn vì thế ra đúng như cũ, và đèn tín hiệu đúng pha vì pha là hàm của thời gian.
- **Lưới tính ở luồng phụ, luồng chính chỉ gắn node**, mỗi khung hình dừng khi hết 1,2 ms; một bước lỡ dài hơn thì vượt, nên bước nặng được chia nhỏ. Luồng phụ không được đọc
  lại dữ liệu từ card (`surface_get_arrays`, `append_from`) hay gọi `load`: luồng chính đang đợi nó thì hai bên khóa nhau.
- **Mặt đường có va chạm tách khỏi lưới vẽ**, chia theo ô 120 m, được ưu tiên tuyệt đối và nhìn trước theo tốc độ, theo tuyến GPS và mọi hướng ở nút giao. Vẫn không kịp thì
  dựng ngay tại chỗ, chấp nhận khựng còn hơn rơi; `stream.late` đếm số lần đó và test đòi bằng 0.
- **Hộ lan va chạm là một lưới liền trượt theo xe**, không chia ô: chia ô thì xe cà qua mép ô bị vấp.
- **Biển, đèn, vạch không nằm trong mức đồ họa** (`Lod.FIXED`): mức nào cũng thấy từ xa như nhau. `detail`, `far`, `plants` chỉ đổi chi tiết nhỏ, tầm vẽ và mật độ cây.
- **Đổi mức LOD bằng ngưỡng có trễ, không mờ dần**: mờ dần phải vẽ cả hai bản và đưa vật vào luồng trong suốt, tốn đúng chỗ phố đang đắt nhất.
- **Không đọc sẵn model bằng nhiều luồng lúc dựng cảnh.** Đã thử: nhanh hơn 0,6 tới 1,1 giây nhưng Godot giữ thêm 500 tới 700 MB RAM tới lúc thoát. Trong game thì menu đã đọc
  model từ trước rồi, nên người chơi không gặp phần chờ đó.
- **Điểm chạm lật chiều của Jolt bị bỏ** ở `car_sim.rs`: khi thân xe lún vào tường mỏng, Jolt có lúc trả hướng thoát ngược về phía tâm xe và đẩy xe xuyên qua. Lỗi có từ trước.
- **Mạng thử ẩn bằng danh sách tên trong `route_menu.gd`**, không thêm khóa vào định dạng file đường. Chuyến đã lưu ở mạng đó vẫn tiếp tục được.

## 2026-12-25: Người đi bộ và xe máy có người lái (V04-03a)

- **Người dựng từ MakeHuman bằng MPFB trong Blender**, chạy không cần cửa sổ, hồ sơ Blender để riêng. Chỉ nhận món CC0; món mà bảng kê ghi CC0 nhưng trong file ghi giấy phép khác
  (một kiểu tóc búi ghi AGPL3) thì script từ chối.
- **Chuyển động viết bằng mã, không dùng bản thu**: bàn chân trụ được đặt đi lùi đúng bằng tốc độ ghi trong bảng nên không trượt, và không phải xét giấy phép kho chuyển động nào.
- **Xe máy vẽ bằng mã.** Hai mẫu có trong kho tải về thì một giống xe của hãng thật và dán tem, một không phải xe máy.
- **Lái xe là một clip theo góc lái, không theo thời gian**, để tay luôn nằm đúng tay cầm mà cảnh chơi không phải tính khớp tay.
- **Màu áo, màu sơn là vật liệu riêng** nhân `albedo_color`: tốn thêm một lệnh vẽ mỗi người, đổi lại không phải nhân bản ảnh hay lưới.

## 2026-12-25: Ô tô, xe tải, xe buýt tự chạy (V04-01)

- **Lõi quyết định mọi chuyển động, cảnh chỉ vẽ.** `crates/core/src/traffic` chạy nhịp cố định 20 lần một giây, tất định theo seed, nên 30 phút giao thông thử được trong vài
  giây không cần Godot. Cảnh vẽ xe ở giữa hai nhịp, chậm hơn lõi nhiều nhất 0,05 giây.
- **Xe chạy trên đường dựng sẵn của làn và của chỗ rẽ**, không có vật lý bánh xe. Người chơi là vật cản đang chạy đối với chúng; ngược lại xe do máy lái là vật cản tĩnh đối với
  `CarSim`, nên vật lý xe người chơi không đổi. Bị chạm thì xe do máy lái dừng một lúc rồi đi tiếp.
- **Giữ khoảng cách theo mô hình IDM**, thêm phần phanh theo xe trước đang phanh, để tới cuối hàng chờ không phải đạp gấp.
- **Vào nút phải xin chỗ.** Xe chỉ vào khi các đường cắt nhau còn trống và có chỗ đứng ở đầu ra, nên nút không bị khóa cứng. Đường ưu tiên khai ở `priority` của nút.
- **Xe chỉ xuất hiện và rời mạng ở đầu cụt**, không biến mất ở chỗ hết làn như trước. Số xe giữ trên mạng ghi ở `traffic.cars` của file đường (tuyến đang chơi: 90), lượng xe mỗi
  đầu ở `flow`. Số 90 là ước lượng cho vừa mắt; mật độ theo giờ là việc của V04-04.
- **Mở lại chuyến đã lưu thì rải xe mới quanh người chơi**, không lưu từng xe. Xe phản ứng theo người chơi nên không chạy lại được từ seed, còn lưu 90 xe làm file lớn gấp nhiều
  lần mà người chơi khó nhận ra khác biệt. Định dạng file lưu vì thế không đổi. Đồng hồ đèn được đặt trước rồi mới rải xe, để xe ở nút khớp với đèn.
- **Bánh xe quay bằng cách cắt lưới lúc mở cảnh.** Model là một khối liền; tam giác nằm trọn trong hình trụ của lốp được tách ra, khoảng 12 ms mỗi loại. Ở xa hơn 45 m thì dùng lại
  model gốc, có sẵn các mức lưới thưa.
- **Thân va chạm chỉ bật trong 150 m quanh người chơi**, và được tạo sẵn đủ số lúc mở cảnh, vì camera chỉ hỏi danh sách xe một lần.
- **Bài lái hết tuyến cũ (`hnhp_drive`) chạy trên đường trống** (`traffic.amount = 0`) để số đo mặt đường không lẫn với việc nhường xe; `hnhp_traffic` là bài lái giữa dòng xe.
- **Lõi không biết cột và cây trong cảnh**, nên bài `hnhp_scene` (trước V04-08 là `hnhp_posts`) dò thay: nó hỏi lõi đường thân xe qua mọi chỗ rẽ (`turns`). Đặt vật mới sát đường mà bài này FAIL thì dời vật hoặc nới góc
  cua, không cho xe né. Góc `nga_ba_cuoi` vì thế nới từ 9 lên 14 m: xe buýt từ lối ra cao tốc rẽ trái từng thò đầu qua bó vỉa, xuyên thùng rác.
- **Xe dài tính cả phần đầu văng ra ngoài ở khúc cong** khi xét xe đang sang làn dở bên cạnh (`swing` trong `sim.rs`); trước đó xe buýt quệt xe đứng chéo, 2 trong 300 lượt 30 phút ở `thu_nut_giao`. Phép thử lách qua xe trước khi sang làn (`passes`)
  cũng đi theo đường cong thật, không duỗi thẳng làn.
- **Trên một làn, xe đi trước luôn có quyền vào nút sớm hơn xe đi sau** (`keep_grants_in_line`): xe trước mất quyền thì xe sau trả lại. Trước đó thứ tự có thể đảo và ba hướng chờ
  nhau mãi, 1 trong 1350 lượt 30 phút.
- **`scripts/test.sh` chạy nhiều nhất 24 bài Godot cùng lúc** (`TESTS_AT_ONCE`). Hơn 50 bài một lúc lên tới 35 GB, máy dùng chung hết RAM và nhân giết ngẫu nhiên một tiến trình.

## 2026-12-25: Cột, cây va chạm được; chữ và ba biển còn thiếu (V04-07)

- **Cột và thân cây nằm ở cả hai lớp va chạm** (`SOLID | CAMERA_ONLY`): xe va vào, còn camera sau xe vẫn dò trước vật mảnh như cũ. Mặt biển và xà ngang trên cao tách sang một thân
  chỉ camera chạm (`Solids.HIGH`, `Solids.roadside`), nên mỗi đoạn cảnh nhiều nhất hai thân, không thêm lưới hay lệnh vẽ.
- **Test đâm cột lấy cột từ chính cảnh**, tự tìm một cột có đường chạy tới trống, và bỏ hộ lan: trong game nhiều cột đứng sau hộ lan nên xe không tới được.
- **Ô chữ của tấm ảnh biển cao thêm** (`LINE` 1,95 lên 2,1) thay vì hạ chữ xuống: chân chữ và bề rộng không đổi nên biển cũ không xê dịch.
- **Nhập làn dùng IE.467b** ở 400 m trước chỗ nhập. **Báo trước lối ra dùng IE.464a** trên giá long môn, tâm biển ở giữa làn ngoài cùng: IE.454 chỉ dành cho số km chẵn (Điều 47.5) nên không
  dùng được ở 240 m. **Bãi đỗ dùng I.408 kèm S.502** vì biển đứng trước cổng bãi 60 m.
- IE.464a trong quy chuẩn có ô số hiệu đường; đường ra trong game không có số hiệu nên bỏ ô đó và ghi vào `unverified`, không đặt số giả.

## 2026-12-25: Đèn của xe giao thông (V04-06)

- **Luật đèn nằm ở cầu nối** (`crates/godot/src/traffic_lamps.rs`), có test bằng số. Phanh khi chậm lại quá 0,8 m/s², nhả khi dưới 0,3 và giữ thêm 0,6 giây; đứng yên thì vẫn sáng. Trễ 0,4 giây
  để lại 16 trong 757 lần đổi trạng thái ngắn dưới 0,25 giây, trễ 0,6 còn 7 trong 725. Nhịp xi nhan chạy bằng chính `CarLights` của xe người chơi.
- **Kính đèn tách theo ô màu của tấm ảnh đèn**: cả bảy model có sẵn mặt kính riêng, và không tam giác nào vắt qua hai ô màu, nên `tools/prep_traffic.py` chia được trọn vẹn thành `Lamp_*`, không
  cần tấm phát sáng thay thế. Kính đỏ phía sau vừa là đèn hậu vừa là đèn phanh (`Lamp_Tail`, hai mức sáng).
- **Lúc mở game các mặt `Lamp_*` được gộp lại thành một lưới**, mã đèn ghi ở UV2: để riêng từng vật liệu thì mỗi xe thêm 5 đến 8 lệnh vẽ. Đèn nào sáng là `instance uniform`, cả dòng xe dùng chung vật liệu.
- **Quầng sáng là bốn ô vuông trong một lưới**, chỉ vẽ ban đêm, không nhỏ hơn 1,1 % khoảng cách để đèn xe ở xa vẫn là một điểm sáng. Gương không có hiệu ứng glow nên quầng này cũng là thứ làm đèn xe sau nổi lên trong gương.
- **Nhiều nhất bốn xe gần nhất trong 90 m có nguồn sáng thật**, một nguồn mỗi xe, không bóng đổ, sáng dần và tắt dần trong 0,4 giây khi đổi xe. Từ 1 lên 4 nguồn GPU thêm 0,2 ms,
  lên 8 không thấy thêm (có thể vì ít khi đủ tám xe trong tầm); giữ 4 vì xe thứ năm trở đi đã xa, vệt sáng khó thấy.
- Đèn phanh và xi nhan phát sáng ở mức 4,5 và 5, thấp hơn xe người chơi (9 tới 14): cao hơn thì AgX làm màu đỏ, vàng bạc thành trắng.

## 2026-12-25: Xe máy (V04-02)

- **Xe máy không có làn riêng, chỉ có vị trí ngang là một số mét liên tục** (`Ride::x`, `crates/core/src/traffic/bike.rs`). Muốn dời sang bên thì giữ chỗ trước cả dải ngang sẽ quét qua, và chỉ giữ
  khi không ai ở ngang trong dải đó, xe phía sau còn phanh êm kịp. Mọi xe khác thấy dải ấy ngay, nên không cần luật riêng cho từng cặp ô tô, xe máy. Người đi bộ (V04-03) cũng đưa vào bằng `Slot`.
- **Đi cạnh nhau hay không là tính từ bề rộng thật cộng khe hở** (0,25 m với ô tô, 0,3 m với xe máy khác `[ước]`), không có cờ "làn này rộng". Test dùng chính tuyến đang chơi với làn sửa còn 2,9 m làm ca ngược.
- **Đi sau ô tô đang chậm lại thì xe máy lệch sẵn sang khe bên cạnh.** Trước đó xe tới cùng lúc với ô tô đang phanh thì dừng ngay sau đuôi, tới lúc muốn lách thì không còn đủ đường.
- **Làn ngoài sắp hết thì xe máy vẫn đi làn ngoài** rồi theo mép đường mà nhập vào; tính như ô tô (phải đổi làn) thì trên đại lộ chỉ 65% xe máy đi thẳng ở làn ngoài, nay 85%.
- **Ô tô xi nhan rẽ phải thì xe máy còn ở hẳn sau đuôi nó và phanh êm kịp phải ở lại phía sau**; xe máy đã ở ngang hoặc không kịp phanh thì ô tô nhường. Cả hai bên hỏi cùng một hàm (`held_off`) nên không
  bao giờ cùng chờ nhau.
- **Hai loại mép đường**: mép mềm là phần xe máy tự chọn đi (trong nút thì ở lại làn mình), mép cứng là bó vỉa. Chỉ mép cứng mới bắt xe đứng lại; dùng chung một mép thì hai xe cạnh nhau trong nút chờ nhau mãi.
  Cách bó vỉa ít nhất 0,15 m, cách hộ lan 0,35 m.
- **Gỡ kẹt bằng đổi lượt**: xe máy vượt lên trước mặt xe được cấp quyền vào nút sớm hơn, rồi dừng nhường xe hướng khác có lượt ở giữa, là ba bên chờ vòng tròn. Khi tất cả đã đứng yên thì xe đầu hàng và xe
  kẹt sau nó (qua bao nhiêu xe cũng được) đổi lượt cho nhau, miễn là không ai đang đứng trên đường nó sẽ quét.
- **Ô tô chờ quá 8 giây thì được đi trước xe máy cùng làn, trừ khi nó đang đứng sau một xe cũng đang đứng.** Bản đầu trừ cả khi xe trước đang chạy đi: ô tô vừa được quyền là nối theo xe ấy nên mất
  quyền ngay, nhịp sau lại được. Hai xe đầu làn đổi vai mỗi nhịp, luật giữ chỗ cho người chờ lâu cũng đổi hướng theo, dòng ngược chiều lọt qua mãi và cả làn đứng hơn 60 giây.
- **Ô tô bật xi nhan 3,0 giây rồi mới sang làn, xe máy 1,5 giây** `[ước]`. Xe máy dời ngang chậm, từ sát lề còn hơn hai giây nữa bánh mới tới vạch. Lõi chưa có kiểu tránh gấp nào sang làn sớm hơn mức này
  nên chưa có sự kiện cho việc đó; V04-05 thêm tình huống gấp thì phải kèm sự kiện.
- **Điểm mù chỉ được ghi lại** (`Event::BlindSpot`, tín hiệu `blind_spot` của `traffic.gd`), chưa ai dùng: cho V04-05 và v0.5.
- **Va chạm với người chơi xét cả chỗ của xe ở nhịp trước**, vì cảnh vẽ (và thân va chạm) còn đang ở đó: xe máy đi 0,5 m mỗi nhịp mà chỉ dài 1,9 m nên húc trúng đuôi nó từng không được báo.
- **Hình có hai bản**. Bản xa nướng xe, người và đèn thành **một mặt lưới, một vật liệu** (`bike_far.gdshader`), màu sơn, màu áo, đèn sáng là tham số riêng từng xe: bản đầu để mỗi phần một mặt lưới và đèn riêng
  thì phố mất hơn 20 FPS. Bản này đứng yên, dùng chung cho cả đàn. Gương chiếu hậu của nó dựng lại lúc nướng
  (bản rút gọn của model chỉ có hai hộp đen không cần, nhìn trong gương của người chơi như ô che trước ngực), đèn trước có tim sáng, choá, viền. Nó cũng là vật đổ bóng và là hình trong gương; bản gần (dưới 25 m) có xương, bánh quay, ghi đông lái, mượn từ một
  kho chung và mỗi khung hình ráp thêm nhiều nhất một. Kiểu xe, người, màu áo lấy từ seed của chuyến và số của xe.
- **Đèn trước xe máy luôn bật, cả ban ngày**; đèn của bản gần và quầng sáng dùng lại `car_lamps.gd`.
- **`traffic.gd` giữ sẵn hình và hình va chạm của từng xe trong thân xe (`Shell`)** thay vì hỏi cây node ở mỗi khung hình: phần đặt 220 xe giảm từ 0,8 xuống khoảng 0,3 ms.

## 2026-12-25: Bộ test gọn, bám yêu cầu (V04-08)

- **"Kẹt vĩnh viễn" là một xe không dời khỏi chỗ quá nửa mét suốt 240 giây, vì bất kỳ lý do gì**, hoặc một hướng rẽ có xe chờ mà cả lượt 30 phút không xe nào qua được. 240 giây là hơn ba chu kỳ của nút có
  đèn dài nhất (khoảng 74 giây, có test giữ), nên chờ đèn, chờ lượt, lỡ một hai lượt chưa phải kẹt. Đã cân nhắc thêm điều kiện "và không xe nào qua nút trong khoảng đó" rồi bỏ: một làn đứng mãi trong khi các
  hướng khác vẫn đi (lỗi seed 9113) sẽ lọt. Xe đứng quá 60 giây (`Event::Stuck` của lõi) trước đây làm hỏng test; nay chỉ in "đáng xem", vì không ticket nào đòi mức đó.
- **Bài bắt buộc chạy ở mật độ game dùng**, đọc từ `traffic` của file mạng đường, nên đổi mật độ thì bài đổi theo. Thêm đúng một mức đông hơn (130 ô tô, 210 xe máy, 15 phút), vì các ca chờ vòng tròn của V04-01 và
  V04-02 chỉ hiện khi hàng chờ dài. Mật độ khác và nhiều seed nằm ở tầng sâu, bảng `DEEP`; V04-04 khai mức mật độ thành dữ liệu thì thêm vào đó.
- **Ba tầng**: `test.sh --quick`, `test.sh` (và `build-all.sh`), `test-deep.sh`. Mô phỏng dài nhận ra bằng tên `long::`, nên thêm bài dài không phải sửa script.
- **Một bảng cho mọi bài Godot** (`scripts/tests/godot.txt`) thay cho hai danh sách viết hai lần trong `test.sh`. `run.py` xếp bài nặng chạy trước, nhiều nhất 24 bài và 22 GB RAM cùng lúc, bài hết hạn thì dừng cả nhóm
  tiến trình. Log chỉ in của bài hỏng.
- **So thời gian bằng giây CPU, không bằng giây đồng hồ**: máy dùng chung nên cùng một bài có thể lâu gấp đôi. Vượt ngân sách thì chỉ cảnh báo: CPU của cùng một bài vẫn chênh gần hai lần giữa máy rảnh và máy bận (`hnhp_traffic`: 88 tới 165 giây)
  (hai luồng chung một nhân), nên FAIL theo số này sẽ làm test chập chờn. Đề xuất: khi nào ba lần `build-all.sh` liền nhau cùng cảnh báo một bài thì mở ticket cho bài đó, chưa cho FAIL.
- **Gộp bài khi chúng cần cùng một cảnh**, vì dựng cảnh tuyến đang chơi tốn khoảng 10 giây CPU, dựng hết mạng khoảng 45. Không gộp `hnhp_drive` với `hnhp_traffic`: một bài đo mặt đường khi đường trống, bài kia
  nhường xe nên chạy khác hẳn.
- **Không đổi mức tối ưu của lõi trong bản dev**: `opt-level` 3 chỉ bớt khoảng 14% CPU của bài giao thông, trong khi mỗi lần sửa lõi phải dịch lâu hơn.
- **`docs/tests.md` là bảng kiểm kê sống**: `test.sh` so nó với danh sách bài có thật, lệch thì FAIL. Thời gian trong bảng là số lúc làm ticket, không cập nhật từng lần.

## 2026-12-25: Hai lỗi hiếm của nút giao ở mật độ cao (V04-09)

- **Xe đã qua vạch vẫn trả lại quyền được**, khi nó đứng yên 3 giây `[ước]`, còn trên làn vào, chưa nằm trên phần đường của hướng nào khác, và thứ giữ nó lại là một xe chưa có quyền hoặc chỗ hẹp phải nép vào.
  Trước đó qua vạch là giữ quyền mãi: mọi hướng chờ nó, còn thứ nó chờ lại chờ các hướng ấy. Đã cân nhắc mở rộng luật đổi lượt (`untangle`) rồi bỏ: ở seed 20016 xe chắn chưa có quyền nên không có lượt để đổi.
- **Bảng "hai đường rẽ chạm nhau ở đâu" tính xe máy nằm trong dải làn của nó.** Xe máy có thể còn kẹt ngoài dải ấy trong nút (chưa nép vào được vì bên cạnh có xe). Khi đó chỗ phải dừng tính lại từ chỗ hai thân xe đang đứng
  thật (`first_touch`). Không nới dải trong bảng: nới thì mọi xe phải dừng xa hơn ở mọi lượt, trong khi ca này hiếm.
- **Mỗi chỗ chiếm (`Slot`) mang thêm phần mũi xe sắp văng ra trong 3 giây tới `[ước]`** (`soon`). Lỗi thứ ba, có từ trước, dải seed 30000 mới tìm ra (`thu_nut_giao 80 120 30000`): xe buýt và xe máy đi ngang hàng, tới khúc cong
  thì mũi xe buýt quét vào chỗ xe máy mà cả hai chỉ thấy khi đã chạm. Nay hai xe tách nhau dần từ trước khúc cong, bằng phanh nhẹ.

## 2026-12-25: Mật độ giao thông và ba vùng cập nhật (V04-04)

- **Mức mật độ là số xe trên mỗi km làn của từng loại đường và khu** (`data/traffic/density.toml`), không phải tổng số xe: tuyến dài thêm thì xe tự nhiều thêm, phố vẫn đông
  hơn cao tốc. File mạng đường chỉ còn `"traffic": {"density": true}`. Lõi giữ số xe của từng khu, thiếu ở đâu thì thêm ở đó.
- **Thấy hay không thấy tính ở lõi, bằng hình học đơn giản và luôn nghiêng về phía thấy** (`sight.rs`): ngoài tầm vẽ của mức đồ họa, hoặc bốn góc nóc xe đều bị dãy nhà phố che khỏi mọi
  chỗ mắt người chơi có thể tới trong bốn giây. Không xét hướng nhìn, vì gương, nhìn quanh và camera sau xe đổi hướng lúc nào cũng được. Dãy nhà suy ra từ `border: town` của mạng đường
  chứ không đọc từ cảnh, để lõi vẫn tất định và chạy không cần Godot; `drive-hnhp_scene` so nó với nhà thật bằng tia va chạm: 67.252 cặp mắt và xe, không cặp nào sai.
- **Đầu cụt đang bị nhìn thì xe chờ ở đó** (`Why::Seen`), xe khác chọn lối ra khác. Xe chỉ rời mạng lúc chính thân nó khuất: lúc đầu xét chỗ cuối đường thay cho chỗ xe đang ở, và người chơi
  đi ngang ngã tư vừa kịp thấy nó biến mất.
- **Ba vùng khác nhau ở nhịp quyết định, không khác luật**: gần 20 Hz, giữa (từ 250 m) 5 Hz, xa (từ 950 m) 2 Hz. Giữa hai lần quyết định, xe giữ nguyên gia tốc và vẫn dời chỗ mỗi nhịp, nên
  đổi vùng không làm nhảy chỗ hay nhảy tốc độ. Đã cân nhắc trạng thái nhẹ riêng cho vùng xa (chỉ thứ tự và tốc độ trung bình): phải có luật nhường, đèn, đổi làn thứ hai và một bước đổi qua lại có thể
  làm hai xe chồng nhau. Xe sắp tới vạch hay đang giữ quyền trong nút thì vẫn được quyết định dày, nên luật không vượt đỏ giữ nguyên ở mọi vùng.
- **Phố ngang không bị đại lộ bỏ đói ở nút đông.** Mức Ùn tắc có làn phố ngang đứng tới 883 giây, không phải khóa vòng tròn mà vì chỗ trống ở làn ra luôn bị hướng kia lấy trước. Bốn nguyên nhân, sửa ở luật chạy,
  không nới bộ kiểm: (1) xe đã lỡ hơn 12 giây đèn xanh `[ước]` thì hướng kia chừa chỗ cho nó **trên cả bề ngang làn ra**, trước đó xe máy chỉ xét hàng trống bên trái rồi lại đứng ở hàng phải; (2) ai được chừa thì so **lúc bắt đầu
  chờ**, không so số giây đèn xanh đã lỡ, vì đại lộ xanh 28 giây còn phố ngang 18 giây; (3) xe máy chỉ vào nút khi **hàng dọc của chính nó** ở bên kia còn chỗ, không thì chúng đứng nối đuôi chắn giữa nút; (4) người đi bộ và xe rẽ vẫn
  thay phiên theo chu kỳ, nhưng xe đã lỡ trọn một pha xanh, 17 giây `[ước]`, thì người ở lại tới khi nó đi, trừ khi bên kia nút còn đầy.
- **Hai xe đứng chờ nhau thì xe nào đi được mà không chạm xe kia sẽ đi** (`goes_round`), xét bằng thân xe thật quét tới trước 3 m, sau khi cả hai đã đứng 3 giây `[ước]`. Các dải ngang để giữ khoảng cách rộng hơn thân, nên xe rẽ trái và xe
  máy rẽ phải từ cùng một làn, đứng ngang nhau, từng khóa cứng cả nút. Cùng ý đó, xe buýt ở cuối làn nhập không chờ xe máy đang đứng yên sau đuôi để chừa chỗ cho chính nó.
- **Xe máy đã qua vạch vẫn phải để người chơi đang chạy tới bên cạnh đi qua rồi mới rẽ cắt ngang** (`lets_player_by`). Trước đó luật này chỉ thu quyền vào nút, nên hết tác dụng từ lúc xe qua vạch.
- **Xe xếp sẵn lúc mở cảnh phải dừng êm được trước vạch, kể cả đèn xanh**, vì chưa ai có quyền vào nút; tốc độ tính lặp từ xe đầu hàng về sau tới khi không đổi.
- **Lỡ chỗ rẽ thì chọn đích khác** (`missed_the_turn`), không vòng quanh khối phố để thử lại: vòng lại là vào đúng đoạn ngắn ấy, lỡ lần nữa; có xe chạy ba vòng, 25 phút, và các xe như vậy làm tắc luôn khối phố nam. Lúc chọn lại, đích ở sau lưng cũng tính như phải đi vòng.
- **Giờ tới và qua nút tính cả quãng chậm lại trước chỗ rẽ** (`times`), và người chơi chạy nhanh thì được tính từ xa 14 giây `[ước]`. Trước đó xe rẽ trái ước theo tốc độ đang chạy nên cắt ngang mũi người chơi đi ngược chiều.
- **Gỡ vòng chờ thì chỉ đưa một xe lên đầu, các xe còn lại giữ thứ tự** (`untangle`). Đổi chỗ hai xe thì xe bị đẩy xuống có thể đang nằm trên đường của xe có lượt ở giữa. Xe vừa qua hết vùng cắt mà dừng thì xe sau vẫn xét đuôi thật của nó (`room_before_tail`).
- **Quyền vào nút cấp từ xa được xét lại khi người chơi có ưu tiên chạy nhanh lên** (`let_the_player_through`): xe còn dừng êm được thì trả quyền. Xe máy ở vạch không được đi khi ô tô rẽ phải cùng làn đã tới sát, không còn dừng kịp (`is_about_to_be_cut`).
- **Ô tô, xe buýt đang rẽ cũng dừng trước người chơi đang đứng yên** (cùng hàm `room_before_standing_player`). Đứng đúng vạch thì xe buýt vẫn rẽ qua được; đứng quá vạch thì nó dừng lại chứ không tông, và đợi tới khi họ lùi hay đi.
- **Người lên bờ đúng chỗ có vật cản thì đi ngang tới ô có lối lên vỉa hè** (`way_ashore`).
- **Xe máy không rẽ sát mũi người chơi đang đứng yên** (`room_before_standing_player`): đợi họ đi; đợi quá 15 giây `[ước]` thì bỏ rẽ, chọn hướng khác, để người chơi đỗ mãi ở vạch không làm kẹt đường.
- **Người đang qua đường mà 8 giây không tiến được 0,8 m trước xe chắn thì quay về bờ**, kể cả khi còn nhích qua nhích lại.
- **Tài xế máy của test nhìn sang bên trước khi rẽ hay sang làn** (`_speed_beside` trong `dev/traffic_sense.gd`). Các cú chạm nhẹ với xe máy ở `hnhp_guide` (seed 2, 16, 19) là do nó: xe máy giữ hàng, chạy thẳng, còn nó rẽ
  phải đè vào. Xe máy không tạt đầu ở các cú này, nên không thêm luật nào cho xe máy. Nó cũng thôi coi xe trên cầu vượt là xe trước, thứ từng gây phanh 8,9 m/s² giữa cao tốc trống.
- **Sửa hai chỗ của bộ kiểm dài, không nới ngưỡng nào**: người chơi giả dừng lố vài phân ở vạch rồi vượt đèn đỏ (hai lượt "chạm người chơi" là lỗi của nó); xe tới gần vạch mới đổi hướng thì không còn tính là "muốn đi hướng cũ".
- **Xe không được thả vào làn ngay trước người đang qua đường** (`has_room`): chỗ chắn của người bị bỏ qua khi xe "không còn dừng kịp", mà xe vừa hiện ra thì luôn không kịp.
- **Ở Giờ cao điểm và Ùn tắc, giới hạn 25 phút tính cho từng làn**, không cho cả chuyến: một chuyến dò được ở Giờ cao điểm (seed 10) sau 25 phút vẫn trên đường vì 7 phút trong hàng ở `pho_vong_nam` rồi 9 phút ở `ngang_2_nam`, và vẫn nhích đều. Giới hạn 240 giây đứng một chỗ (`STUCK`) giữ nguyên ở mọi mức.
- **Đo FPS cả tuyến mà chưa tới đích thì báo hỏng**: trước đó phép đo tự dừng ở 900 giây, nên lượt Giờ cao điểm thiếu phần cao tốc mà vẫn ra số. Ùn tắc cần khoảng 1390 giây.
- **Mức đồ họa Thấp và Vừa chỉ bớt hình, không bớt xe**: vẽ nhiều nhất 90 và 180 xe gần nhất, không bao giờ bỏ xe gần hơn 200 m. Số xe chạy trên đường luôn đúng mức mật độ.
- **Mức mật độ lưu cùng cài đặt và cùng chuyến đi**; mở lại chuyến thì cài đặt theo chuyến, như hộp số. Mục mới của file lưu không bắt buộc nên không tăng `VERSION`.

## 2026-12-25: Vô lăng, bàn đạp, cần số (V06-04)

- **Góc thật bằng góc trong xe, tính bằng độ**: xoay 90 độ thì vô lăng trong cabin ở 90 độ, dù vô lăng thật quay 270 hay 1080 độ. Vô lăng quay ít thì tăng Độ nhạy. Không làm mượt, không giới hạn theo tốc độ: người
  có vô lăng tự biết đánh bao nhiêu. Giới hạn tốc độ quay của lõi giữ nguyên, vì đổi nó là đổi vật lý xe cho cả phím và tay cầm.
- **Cân chỉnh chỉ lưu hai đầu của trục** (hết trái, hết phải; nhả, đạp hết). Trục đảo, trục nghỉ ở -1, ga và phanh chung một trục đều ra từ hai số đó, không cần cờ riêng.
- **Vô lăng cần bấm "Tiếp", bàn đạp thì tự xong.** Xoay hết lái phải đổi tay nên đứng giữa chừng không có nghĩa là đã hết; game nhớ chỗ xa nhất, nên buông tay để bấm chuột cũng được. Bàn đạp xong khi đã đi rồi quay
  về chỗ bắt đầu và đứng yên 0,4 giây `[ước]`.
- **Trục chưa báo lần nào thì coi như chưa đạp.** Godot trả 0 cho trục chưa có sự kiện, mà với bàn đạp nghỉ ở -1 thì 0 là đạp nửa chừng.
- **Thiết bị đã cân chỉnh thôi làm tay cầm**: trục của nó không lái theo đường tay cầm, không đi giữa các nút của menu; nút số của cần H không bấm hộ nút A. Các nút còn lại gán bằng khung gán phím có sẵn.
- **Cần H xin số tới khi vào được**: gạt mà chưa đạp côn thì lõi nghiến một lần và từ chối, giữ cần rồi đạp thêm côn là vào. Phím E, Q vẫn sang số được; cần thật chỉ giành lại khi nó dời chỗ.
- **Phím giành lái khi được nhấn, vô lăng giành lại khi xoay quá 3 độ** `[ước]`, để người cắm sẵn vô lăng vẫn chơi được bằng bàn phím.
- **Khóa của thiết bị là GUID và tên**, cái thứ hai giống hệt có thêm `#2` và giữ khóa đó tới khi rút.
- **Không làm giả phản hồi lực.** Godot 4.8 (`--dump-extension-api`) chỉ có `Input.start_joy_vibration`. Lõi đưa ra `steering_torque` tính từ lực ngang hai bánh trước có sẵn và khoảng lệch 0,04 m `[ước]`; chỉ đọc, không vào file lưu.

## 2026-12-25: Đối chiếu văn bản luật (V05-01)

- **Chỉ trích từ toàn văn tải ở nguồn chính thức** (Công báo, Cổng thông tin điện tử Chính phủ); báo và trang tra cứu chỉ dùng để biết số hiệu. Câu trích, mức tiền, điểm trừ do script cắt và đọc từ văn bản đã tải rồi so lại,
  không gõ tay, vì gõ lại một bảng 54 mức phạt thế nào cũng lệch một số.
- **File tải về và toàn văn không vào repo**: `data/` được chép ra cạnh exe, và `scripts/package.sh` chỉ nhận `.json`, `.toml`, `README.md` trong `data/`. `sources.json` giữ URL, giờ tải, SHA-256 để tải lại và so.
  Script dựng bảng nằm ở `tools/laws/` từ V05-02.
- **Mỗi mức phạt một dòng có khoảng hiệu lực riêng**. Điểm bị Nghị định 238/2026 thêm cụm từ có hai dòng (đến 14/08/2026 và từ 15/08/2026) dù mức tiền không đổi, để V05-02 chọn theo ngày mà không phải biết lịch sử sửa đổi.
  Dòng sau giữ câu gốc và thêm câu sửa nguyên văn (`amendment`): không có văn bản hợp nhất chính thức của hai nghị định, và tự ghép câu rồi gọi là trích dẫn là bịa nguồn.
- **`da_doi_chieu` chỉ khi đã đọc đúng điều khoản đó**. Thứ đã tìm mà không thấy (sai số thiết bị đo tốc độ) cũng là một dòng `chua_doi_chieu`, để người làm V05-03 không tự đặt một số rồi coi là luật.
- **`evidence` (bằng chứng cần) là điều dự án suy ra** từ cấu thành của điều khoản, ghi rõ như vậy trong README; văn bản không có mục này.
- **Luật 36/2024 trích từ bản gốc, rồi kiểm rằng câu đó còn nguyên trong Văn bản hợp nhất 55/VBHN-VPQH** (trường `consolidated`): bản gốc có ngày hiệu lực rõ ràng, bản hợp nhất cho biết Luật 118/2025 không đụng tới câu ấy.
- **Biển báo: chỉ sửa trường đối chiếu**. Tám mã lên `da_doi_chieu` sau khi so màu và hình với bản màu của quy chuẩn. `R.301g`, `R.301h` theo Phụ lục D, vì Phụ lục M của chính quy chuẩn ghi lệch tên hai hình này. `R.122` giữ
  `chua_doi_chieu` vì Bảng 1 Điều 12 (600 mm) và hình ở Phụ lục M (700 mm) của quy chuẩn không khớp nhau; game theo Bảng 1.
- **Không sửa số nào trong game ở ticket này**. Chỗ game khác luật ghi ở `data/laws/vietnam/game_numbers.json` và STATUS để mở ticket.

## 2026-12-25: Bộ đọc luật và màn hình Luật và biển báo (V05-02)

- **Một dòng sai thì từ chối cả bảng**. Bộ kiểm chạy mỗi lần đọc, không chỉ trong test: bảng luật nửa đúng nửa sai mà vẫn áp phạt thì tệ hơn là nói không tra được.
- **`Rule` không cho đọc thẳng mức tiền**, phải hỏi `penalty()`, và hàm đó trả `None` với dòng `chua_doi_chieu`. V05-03 không thể vô ý phạt theo dòng chưa đối chiếu, kể cả khi có người điền sẵn số tiền.
- **Ngày không có dữ liệu là một câu trả lời riêng** (`NoAnswer::NoData`), khác với "có luật nhưng không dòng nào nói về nơi này" (danh sách rỗng). Không bao giờ lấy tạm bản của ngày khác.
- **`params.carriageway` thêm vào bốn dòng tốc độ mặc định**: hai dòng của khu đông dân cư (và hai dòng ngoài khu) trước đó chỉ khác nhau ở chữ trong `context`, nên máy không chọn được. Bộ kiểm coi đó là xung đột.
- **Ngày áp dụng luật là một cài đặt có lưu, rỗng nghĩa là theo ngày của máy**. V05-03 đọc `Settings.law_day()`. Đổi ở màn hình Luật và biển báo, không ở màn hình chọn tuyến.
- **Hai câu trích để riêng** khi một điểm bị sửa, vì chưa có bản hợp nhất chính thức. `context`, `trigger`, `exceptions`, `effect` là lời tóm tắt của dự án nên hiện dưới nhãn "Cách trò chơi hiểu"; `evidence` chỉ dành cho V05-03 nên không hiện.
- **Hình biển trong menu vẽ từ đúng lưới của biển ngoài đường** (`Face.draw`, cùng tấm ảnh), làm phẳng bằng `sign_picture.gdshader`. Không có bộ hình thứ hai để lệch nhau.
- **Thư viện nói rõ mình thiếu**: số hiệu trong quy chuẩn được đếm bằng máy vào `standard_numbers.json`, câu trên màn hình tính từ hai file dữ liệu.

## 2026-12-25: Sân tập và bài cơ bản (V06-01)

- **Bài tập là dữ liệu** (`data/lessons/*.json`), lõi chỉ có các mảnh điều kiện nhỏ. Bài mới ghép từ mảnh đang có thì không phải sửa code; V06-02, V06-03 dùng tiếp `Session` và `Fault`.
- **Mọi kích thước sân và mức cho phép là `[ước]`**, chọn để xe 4,96 m tập được: quỹ đạo mẫu cách cọc và xe đỗ khoảng 0,2 tới 0,7 m. Không lấy theo sân sát hạch và màn hình danh sách nói rõ điều đó.
- **Sân là một mạng đường có thêm khóa `yard`**, không phải một cảnh Godot riêng, nên mặt đường, dốc, tải theo đoạn và va chạm dùng lại phần có sẵn. Tuyến của nó đánh dấu `internal` nên không hiện ở màn hình chọn tuyến.
- **Lõi xét bằng hình chữ nhật của thân xe**, không bằng va chạm của Godot: tất định, test được không cần cảnh, và cọc có thể đổ mà không đẩy xe. Cọc trong cảnh chỉ diễn lại kết quả của lõi; xe đỗ và hàng rào thì xe va vào thật.
- **"Khởi hành êm" ở bài côn hiện nghĩa là máy không chết lần nào và không đè vạch.** Chưa có mức giật tối đa: chưa có căn cứ để chọn số. Cần thì thêm một `Limit` đo gia tốc.
- **Đề-pa lên dốc cho tụt 30 cm và chết máy một lần**; bài côn không cho chết máy lần nào.
- **Bài quyết định hộp số và tắt hỗ trợ côn, số**, vì bật hỗ trợ thì không còn gì để tập. "Tự vào D, R" cũng tắt: giữ phanh lúc đứng yên là xe tự vào R, rồi phím phanh thành phím ga, trái với câu hướng dẫn. Đổi Cài đặt lúc đang tập chỉ có tác dụng khi rời bài.
- **Học lái không phải một chuyến**: không gọi `trips.begin()`, chuyến đang lưu còn nguyên. GPS và phần theo dõi tuyến đứng yên vì sân không có đích.
- **Tập lại là `world.restart()`**, cùng đường với phím về điểm đầu, nên không dựng lại cảnh. Esc ở màn kết quả cũng là tập lại, vì lượt đó đã xong.
- **Khung hướng dẫn lệch trái** để không che gương trong, thứ phải nhìn khi lùi.

## 2026-12-25: Biển khu đông dân cư, tốc độ tối thiểu, lối ra (V05-06)

- **Khu đông dân cư là các đoạn có dãy nhà phố** (`zone` `trung_tam`, `dan_cu`, `ven_do`), vì QCVN 41:2024 Phụ lục D (D.17) tả khu này bằng nhà sát đường và lối ra vào dày. `ngoai_thanh` có nhà lẻ thưa dần nên nằm ngoài.
  Ranh giới là nút `het_dai_lo`: `R.421` cho chiều ra, `R.420` cho chiều về. Phố Hàng Mây Tre là khu thứ hai, `R.420` đứng trên lối ra cao tốc. Không đặt ở các đầu cụt của mạng: đó là chỗ bản đồ dừng, phố vẫn đi tiếp;
  cũng không đặt lại sau từng ngã tư (Điều 34.3). Vì vậy Phố Hàng Mây Tre không có `R.421`, và người chơi xuất phát đã ở trong khu.
- **Giữ P.127 trong phố**. Khi đã có `R.420`, Thông tư 38/2024 Điều 6 tự cho 50 (hai chiều) và 60 (đường đôi), nên biển trùng mức đó không còn bắt buộc, nhưng vẫn hợp lệ. Vẫn cần nó sau đoạn 40 km/h, và ở ranh giới:
  `P.127` 60 đứng cùng cột `R.421`, vì hết khu dân cư thì mức mặc định cao hơn 60.
- **`R.306` đi cùng cột `P.127` ở đầu mỗi chiều cao tốc và sau chỗ nhập, tách**: Thông tư 38/2024 Điều 9 buộc cao tốc có biển tối đa và tối thiểu, Điều 34.3 của quy chuẩn buộc nhắc lại sau nút giao. Lõi báo lỗi khi số khác `min_kmh`.
  Biển hết hiệu lực là `R.307`, thư viện chưa có và ticket không cho thêm mã thứ năm.
- **`P.121` chỉ ở thư viện**: quy chuẩn không nói đoạn nào phải đặt, và Thông tư 38/2024 Điều 11 đã cho khoảng cách khi không có biển. Đặt lên tuyến là tự nghĩ ra một mệnh lệnh.
- **`IE.474` rời mũi tách ra lề phải `ct_3`, trước nút tách 50 m**: Điều 47.25 đặt nó bên lề hoặc trên giá, trước lối ra. Khoảng 50 m là số [ước], quy chuẩn không cho số. `thu_nut_giao.json` đã đặt ở lề, trước nút, nên không sửa.

## 2026-12-25: HUD lúc lái (V04-11)

- **Mỗi thứ trên HUD phải có nguồn thật và có ích lúc đang lái.** Giới hạn tốc độ: `CarSmlRoads.locate` tại chỗ xe đang đứng, vì người chơi có thể đi khỏi tuyến; ngoài mặt đường thì ẩn, không đoán.
  "Vượt giới hạn": so số đang hiện trên đồng hồ với số trên biển, để hai con số người chơi thấy không bao giờ trái nhau. "Phanh tay còn kéo": phanh tay của xe khi số tốc độ trên 0.
  "Chưa bật đèn cốt": trời tối (`environment.is_night`) mà đèn chưa ở nấc cốt; đèn vị trí không soi được đường nên vẫn báo.
- **Không báo xi nhan bật quá lâu**: lõi tự trả xi nhan theo vô lăng, không có trạng thái "đã rẽ xong", nên phải đoán. Không có dây an toàn, nhiên liệu vì game chưa có.
- **Ghế lái chỉ có giới hạn, cảnh báo, thẻ phím.** Tốc độ, số, chỗ rẽ đã ở táp-lô và GPS; chỉ hiện ở camera sau xe, thành một cụm góc trái dưới.
- **Mọi thứ nằm ở hai góc dưới**, chừa vùng giữa để nhìn đường và gương. Chữ dựa vào nền thẻ mờ, không dùng viền chữ.
- **Thẻ phím chỉ giữ việc cần để xe lăn bánh**; "về điểm đầu" bỏ khỏi HUD, vẫn có trong bảng F1. Mờ sau 12 giây xe lăn bánh `[ước]`: đọc hết các thẻ khoảng 10 giây. Hiện lại sau 45 giây đứng yên `[ước]`:
  lâu hơn lượt đỏ dài nhất trên tuyến (38 giây) để chờ đèn thì thẻ không bật lên. Hiện lại ngay khi hết tạm dừng, đổi thiết bị, đổi phím hay hộp số.
- **Tab tắt HUD là một cài đặt** (`hud`), nhớ qua lần chơi sau; vì vậy lúc tắt có câu nhắc phím bật lại. Câu báo đã đến nơi và câu nhắc lái không thuộc HUD nên vẫn hiện.

## 2026-12-25: Bộ cài và bộ gỡ, file hỏng (V09-03)

- **NSIS, cài theo tài khoản.** Dựng được trên Ubuntu trong image Docker của dự án, không cần Windows hay sudo. Ghi vào HKCU và mặc định vào `%LOCALAPPDATA%\Programs\CarSML`, nên không hỏi quyền quản trị và bộ
  tự cập nhật ghi đè được thư mục game. Không cài cho mọi tài khoản: khi đó tự cập nhật sẽ hỏng.
- **Bộ gỡ làm theo danh sách, không xóa đệ quy.** Gói có `CarSML-files.txt` kể mọi file; bộ gỡ xóa đúng các file đó rồi các thư mục đã rỗng. Người chơi có thể đã chọn `D:\` hay để ảnh, bản mod trong thư mục game.
  Dòng nào trỏ ra ngoài hay có ký tự đại diện thì bỏ qua. Chỉ thư mục dữ liệu `%APPDATA%\CarSML` được xóa cả cây, khi người chơi tự đánh dấu ô xóa, và không đi qua liên kết thư mục.
- **Danh sách nằm trong gói, không do bộ cài ghi ra**, để bản giải nén từ ZIP cũng có và bộ tự cập nhật thay nó như mọi file khác. Bản mới bỏ bớt file thì lần mở đầu sau cập nhật, game chép các dòng cũ mà file còn
  trên đĩa sang danh sách mới. Cùng lúc đó version trong mục Apps được sửa theo.
- **Từ chối thay vì đoán**: thư mục có sẵn file trùng tên mà không phải của CarSML, thư mục nằm trong dữ liệu người chơi, game đang chạy, thiếu chỗ, đang có bản mới hơn. Đã cài rồi thì nâng cấp tại chỗ, không hỏi lại thư mục,
  để không có hai bản mà mục Apps chỉ biết một.
- **Nén zlib, không LZMA.** Setup 235,5 MB dựng trong khoảng 15 giây; LZMA solid 211,5 MB nhưng hơn 90 giây. Bớt 10% không đáng để mỗi lần chạy test chờ thêm.
- **Chữ tiếng Việt của NSIS được đổi sang dạng dựng sẵn (NFC) lúc dựng**: file gốc dùng dấu tổ hợp rời, nhiều phông vẽ lệch dấu.
- **Mọi file JSON của người chơi đi qua `system/player_file.gd`**: ghi file tạm rồi đổi tên, giữ bản ngay trước đó, file hỏng đổi tên thành `.broken-N` chứ không xóa. Trước đây file cài đặt hỏng bị ghi đè lặng lẽ.
- **File đọc được mà có vài giá trị sai thì chỉ các giá trị đó về mặc định**, không coi cả file là hỏng và không báo. Người chơi tự xóa file là muốn về mặc định, nên bản dự phòng không chen vào.
- **Câu báo nằm ở menu chính, không phải hộp thoại**, và mất khi bắt đầu lái: người chơi cần biết nhưng không có gì phải chọn.
- **`--reset-settings` chỉ đưa cài đặt về mặc định**, không đụng phím, cân chỉnh vô lăng, ghế và chuyến đi: các phần đó có nút về mặc định riêng.
- **`scripts/tests/run.py` giữ đối tượng `Popen` tới khi đọc xong mã thoát.** Bỏ nó đi thì lần `Popen` sau tự dọn tiến trình đã xong, và bộ chạy sập với `ChildProcessError` khi có bài kết thúc rất nhanh.

## 2026-12-25: Game sập hiếm ở luồng dựng nhà phố (V04-10)

- **Không việc nào ở luồng phụ chạm vào cây cảnh.** Dòng `propagate_notification` trên `/root` là hệ quả, như ở V02-09: trình bắt sập của Godot (`crash_handler_linuxbsd.cpp`) gửi
  `NOTIFICATION_CRASH` từ luồng vừa sập. Thấy dòng đó thì tìm lỗi bộ nhớ, đừng tìm lời gọi node.
- **Nguyên nhân: bảng chỉ số dùng chung `Kit._pattern` bị thay mà không giữ khóa.** Mọi lưới của phố, ngoại thành, góc phố, đèn đều lấy bảng này ở luồng phụ. Gặp lưới lớn hơn thì luồng đó
  gán bảng mới, và Godot xóa bảng cũ ngay; luồng khác đang lấy đúng bảng đó thì tăng, giảm số đếm trên vùng nhớ đã xóa. Bộ nhớ hỏng rồi mới sập ở chỗ bất kỳ, nên ngăn xếp chỉ vào một vòng lặp
  số học trong `house.gd`. Chú thích cũ "thay cả mảng một lần nên luồng khác đang đọc bản cũ không sao" là sai: gán một mảng trong GDScript không phải một bước.
- **Hiếm vì bảng chỉ dài ra trong vài giây đầu sau khi mở game**, và chỗ hở chỉ là vài lệnh máy. Bảng đã đủ dài thì không ai thay nó nữa, nên mở lại cảnh trong cùng tiến trình hầu như không gặp.
- **Lần sập gốc không có core dump**: nói nó do đúng lỗi này là suy ra từ chỗ hỏng (`house.gd _window_bay`), thời điểm và thí nghiệm đối chứng, không phải thấy tận mắt.
- **Sửa bằng một `Mutex` quanh chỗ đọc và thay bảng**, chép phần cần dùng ở ngoài khóa. Không nạp sẵn bảng ở `warm_up`: không biết trước lưới lớn nhất, đoán thiếu thì lỗi cũ còn nguyên.
  Không để mỗi luồng tự tính: vòng lặp GDScript đó chậm. Một khúc phố 27 m xin khóa 5 lần (0,8 lần mỗi nhà), mỗi lần khoảng 0,3 µs khi bảng đã đủ dài; chưa đo FPS.
- **Bài `kit-threads` đưa bảng về rỗng nhiều lượt** để cửa sổ vài giây đầu lặp lại hơn nghìn lần; mã cũ sập ở cả 8 lần chạy. 200 lượt mở, rời cảnh cũng đưa bảng về rỗng trước mỗi lượt.

## 2026-12-25: Người đi bộ (V04-03)

- **Người là một phần của lõi giao thông**, chạy cùng nhịp 20 Hz, nhưng có dòng số ngẫu nhiên riêng: bật hay tắt người không đổi cách sinh xe. Vỉa hè và mỗi chỗ qua đường là một lưới ô (0,3 m dọc,
  0,1 m ngang); mỗi người chọn ô kế tiếp rẻ nhất trong vài mét tới, tính cả chỗ người khác sắp tới. Đã cân nhắc lực đẩy kiểu "social force": khó bảo đảm không ai xuyên cột hay bước xuống lòng đường.
- **Vật trên vỉa hè là một file dữ liệu** (`data/people/sidewalk_<mạng>.json`, ghi từ cảnh bằng `game/dev/traffic_sidewalk.gd`), lõi không hỏi cảnh: cảnh tải theo đoạn, sau khi người đã đi rồi, và
  test lõi không có Godot. Đổi cách bày vỉa hè mà quên ghi lại thì `hnhp_scene` báo FAIL.
- **Vỉa hè có nhiều khúc chỉ lọt một người** (cây, dãy xe máy đỗ). Chặn hẳn những khúc đó thì vỉa hè vỡ thành hơn 100 mảnh, nên giữ lại và coi mỗi khúc là một cái cổng: mỗi chiều được ưu tiên 20 giây, chiều kia lùi ra
  chỗ rộng. Ưu tiên theo từng người thì đám đông lẫn lộn kẹt mãi. Hai người lách qua nhau gần nhất 0,28 m giữa hai tâm `[ước]`: nghiêng vai chứ không xuyên nhau.
- **Người đã bị chặn thì được bước sát người khác, miễn là tới ô kế trước khi chạm.** Lúc đi thường, ai cũng chậm lại khi có người trong 0,34 m phía trước, kể cả đứng chéo. Áp luật đó cho người đang gỡ mình ra khỏi
  đám đông thì ô trống tìm được cũng không bước tới được: bốn người vừa lên bờ từng khóa nhau hơn 240 giây (tầng sâu, seed 43022). Khoảng cách tối thiểu giữa hai người vẫn giữ nguyên.
- **Người qua đường mà xe đứng chắn sát trước mặt thì lùi vài bước rồi vòng qua xe; xe chắn hết vạch thì sau 8 giây `[ước]` quay về bờ cũ.** Trước đó họ đứng đợi xe đi, còn xe thì đứng nhường họ: một lượt thử hai bên
  đợi nhau hơn 300 giây. Áp cho cả xe do máy lái lẫn xe người chơi.
- **Pha cho người đi bộ suy từ đèn của xe**: bước xuống khi mọi làn cắt vạch đều không xanh và còn đủ giờ qua hết, hay qua tới dải phân cách đủ rộng. Chưa có đèn cho người đi bộ; muốn có thì cần model đèn và một ticket riêng.
- **Người và xe rẽ thay phiên nhau theo chu kỳ đèn.** Hai bên được đi cùng một lúc, và phố ngang chỉ xanh 18 giây, nên người qua đại lộ không ngớt thì xe rẽ không bao giờ đi được (tầng sâu, seed 43003: hơn 240
  giây). Xe đã đứng cộng lại quá 8 giây `[ước]` vì người thì một chu kỳ người ở lại trên vỉa hè trong lúc xe ấy xanh, chu kỳ sau người đi. Đã cân nhắc "ai chờ lâu hơn đi trước": dòng người đều thì lúc nào cũng có
  người chờ lâu, xe lại đứng mãi.
- **Quyền bước xuống được hỏi lại mỗi nhịp khi còn trên bờ**, vì đám đông có thể chắn người ta tới khi đèn đã đổi. Trả lượt rồi thì đồng hồ chờ chạy tiếp chứ không
  về 0: người đi chậm chỉ có vài giây mỗi chu kỳ để bước xuống, bị chắn vài lần liền là đứng hơn 240 giây (tầng sâu, seed 61023); chờ đủ 150 giây thì đi đường khác.
- **Xe thấy người bằng một chỗ bị chiếm ngang cả làn** ở chỗ qua đường, đúng cách V04-02 đã chừa sẵn, cộng một lần nhìn cuối (`someone_before`) cho người đứng ngay trước thân xe. Người đứng trên vỉa hè không chiếm chỗ, nên xe
  không phanh vô cớ.
- **Chạm người chỉ ghi sự kiện** (`Event::Struck`, tín hiệu `struck` của `traffic.gd`): ai, ở đâu, tốc độ xe, có trên vạch không, đèn đang màu gì. Không kết luận lỗi, không có hiệu ứng thương tích (mục 27); v0.5 dùng sự
  kiện này.
- **Xe máy không rẽ cắt qua đầu người chơi đang đi cạnh**: lỗi có từ V04-02, lộ ra khi có người đi bộ làm dòng xe chậm lại. Nó giữ hay trả lượt vào nút như ô tô nhường xe máy bên phải (`is_hooked`).
- **Tài xế máy của test nhìn cả người** (`dev/traffic_sense.gd`). Trên tuyến này vạch nào cũng có đèn, nên gặp người trước mũi xe lúc xanh là chuyện may rủi; ca "đèn vừa xanh mà còn người trên vạch" được dựng riêng ở
  `hnhp_queue`, kèm ca âm là tài xế không nhìn.
- **Bài lái giữa dòng xe thì tài xế máy phải nhận `traffic`.** `hnhp_guide` và quãng vào phố của `hnhp_trip` từng chỉ nhìn đèn: mỗi lượt húc 26 đến 35 lần, kẹt giữa hàng chờ. Mặt đường tải bằng luồng phụ nên tốc độ xe
  người chơi có thể lệch cỡ 10⁻¹⁰ m/s giữa hai lượt cùng seed; các cú húc khuếch đại nó thành lệch 100 giây. Lõi giao thông vẫn tất định theo seed và theo chỗ của người chơi. Không ép Godot tất định từng bit: tài xế
  không húc ai thì mười lượt liền cùng một thời gian.

## 2026-12-26: Người chờ qua đường và xe quá hạn (V04-09)

- **Ai tới trước đi trước, giữa người chờ và xe đã lỡ trọn một pha xanh.** Trước đó xe quá hạn (17 giây) luôn được đi trước người. Ở phố tắc lúc nào cũng có một xe quá hạn, xe này đi thì xe sau lại quá hạn, nên người đứng quá 240 giây.
  Nay xe chỉ được đi trước khi nó bắt đầu chờ trước người ấy. So lúc bắt đầu chờ, không so số giây đã lỡ, như luật giữa hai hướng xe của V04-04.
- **Quyền vào nút giữ tới khi đuôi xe ra khỏi nút** (`keep_grants_in_line`). Làn giữa hai nút vừa là làn ra của nút trước vừa là làn vào của nút sau, nên xe vừa sang làn ấy từng bị thu quyền như thể đang xếp hàng ở nút sau: nút trước mở ra
  khi đuôi nó còn trong đó, và số giây đã lỡ ở nút trước dính theo nó tới nút sau, thành xe "quá hạn" giả bắt người nhường.
- **Người đang đứng chờ chỉ dời khi chỗ khác hơn hẳn, 0,5 m `[ước]`** (`WORTH_MOVING`). Trước đó người bên cạnh nhích đi thì chỗ tốt nhất của mình đổi, hai người đổi chỗ cho nhau mãi mà đồng hồ chờ chỉ chạy lúc đứng. Đã thử cho đứng yên hẳn: ba lượt
  sạch trước đó lại có người đứng quá 240 giây, nên bỏ.
- **Xe thấy cả người vừa lên bờ mà còn đứng sát mép bó vỉa** (`sticks_out`), dù lượt qua đường của họ đã xong. Người đứng sâu hơn trên vỉa hè vẫn không chắn xe.
- **Xe dài định vượt xe máy thì tính phần mũi văng ở cả quãng hai xe đi ngang nhau** (`swing_beside`), không chỉ ở chỗ xe máy đang đứng. Đó là gốc của `thu_nut_giao 80 120 0 119002`: lúc bắt đầu vượt đường còn thẳng, lúc ngang hàng thì đã vào khúc cong.
- **Người bị chặn, quay lưng lại mà không tìm được chuyến mới, thì đi hết phía đang quay mặt trước rồi mới xét phía kia** (`choose_other_way`). Trước đó lấy quãng dài nhất ở cả hai phía: vỉa hè ngắn thì quãng ấy nằm đúng phía vừa bị chặn, nên người
  quay đi rồi lại vào chỗ cũ mãi (`dong 151004`).

## 2026-12-26: Mật độ của các bài lái (V04-12)

- **Bài lái nào không đòi dòng xe dày thì chạy ở mức Thưa** (`hnhp_guide`, `hnhp_trip`); `hnhp_traffic` chạy ở mức mặc định Bình thường, là mức người chơi gặp khi chưa chỉnh gì. Mức đông hơn chỉ ở tầng sâu, nơi mỗi mức có 10 seed một dải: một
  lượt Giờ cao điểm ở tầng đầy đủ tốn thêm khoảng 100 giây CPU mà chỉ là một seed. Đã cân nhắc nâng ngân sách rồi bỏ: tầng đầy đủ chạy trước mỗi lần merge, dài thêm thì người ta chạy ít đi.

## 2026-12-26: Game sập ở lần chạy đầu của một phép tính không kiểu (V04-13)

- **Nguyên nhân là một lỗi của Godot 4.8, chưa bản nào sửa** (issue godotengine/godot#124010, PR #124887 còn mở). Phép tính mà trình biên dịch GDScript không biết kiểu của hai vế (`spot.x - y`, phần tử của mảng không kiểu, `==` trong `match`
  trên giá trị không kiểu) tự ghi lại mã máy của nó ở lần chạy đầu: ghi dấu kiểu trước, địa chỉ hàm sau, còn luồng khác đọc mà không giữ khóa. Luồng nào đọc đúng lúc ấy thì nhảy tới địa chỉ 0. Dữ liệu bị dùng chung là chính mã của
  hàm GDScript, không phải biến nào của game, nên khóa `Mutex` quanh dữ liệu không giúp được.
- **Dấu hiệu để nhận ra:** signal 11, vết gọi C++ chỉ một dòng (`libc`), vết gọi GDScript trỏ vào một dòng số học thường. Log của `menu-routes` (2026-12-26, `signals.gd` dòng 232) và của `menu-trip_back` (V05-02, `house.gd` dòng 112) đều như vậy.
  Lỗi bảng `Kit._pattern` của V04-10 là lỗi thật và vẫn giữ bản sửa, nhưng lần sập gốc của V05-02 khớp lỗi này hơn.
- **Sửa ở phía game: mọi phép tính chạy ở luồng phụ có hai vế đã khai kiểu**, để trình biên dịch gắn thẳng hàm và không có gì phải ghi lại. Kế hoạch nhà đọc ở luồng phụ là một lớp có kiểu (`HousePlan.Typed`), không phải Dictionary. Hình dựng ra
  không đổi: lưới, vị trí, hình va chạm của mọi phần trên năm mạng đường trùng từng số với mã cũ.
- **Không chia `/` hai số nguyên, không dùng `%` giữa hai số nguyên ở luồng phụ**, dù đã khai kiểu: Godot luôn dịch hai phép này theo đường tự ghi lại. Bản editor chạy test né được, bản phát hành thì không, nên test trên Linux không bao giờ bắt được.
  Dùng `posmod`, `& 1`, `>> 1`, hoặc chia cho số thực.
- **Đã cân nhắc rồi bỏ:** chạy trước mọi hàm một lần ở luồng chính (phải đi qua đủ mọi nhánh, sót một nhánh là còn lỗi, và thêm thời gian mở cảnh); tắt luồng phụ (cảnh mở chậm); tự vá Godot (phải tự dựng và giữ bản export cho Windows).
- **Tìm chỗ sót bằng máy, không bằng mắt:** một bản Godot vá thêm vài dòng in ra mọi phép tính loại này lúc biên dịch, và phép nào thật sự chạy ở luồng phụ. Bản vá và cách chạy ở `.scratch/V04-13/`. Khi Godot có bản sửa thì bỏ được quy tắc này.
- **Bài `first-run-threads` chép hàm `wall` ra nhiều bản và biên dịch lại mỗi lượt**, vì mỗi phép tính chỉ có một lần đầu trong đời tiến trình. Không dùng `_stop_post`: hàm đó ít phép tính, phải chạy lâu hơn ngân sách 10 giây CPU mới chắc sập.

## 2026-12-26: Tình huống bất ngờ (V04-05)

- **Tình huống là dữ liệu, máy diễn nằm trong lõi giao thông** (`data/scenarios/`, `traffic/scenario/`). Vai diễn là xe và người đang có sẵn trong dòng xe, không phải vật riêng: chúng vẫn qua đúng vật lý 20 Hz, vẫn bị mọi xe khác nhìn thấy, và khi
  xong thì đi tiếp như thường. Chỉ xe đang diễn được làm sai luật, ở vài hàm ghi rõ "nới luật" (`lanes::cut_in`, `bike::may_swerve`, `walkers/stray.rs`); mọi xe còn lại giữ nguyên luật cũ.
- **"Kịp phản ứng" được tính chứ không tin vào số trong file.** Trước khi bắt đầu, lõi tính người chơi còn bao nhiêu giây từ lúc *nhìn thấy được* dấu hiệu tới lúc buộc phải phanh, theo tốc độ và khoảng cách thật. Dưới 1,5 giây `[ước]` thì không diễn.
  Xi nhan không được tính là dấu hiệu: người lái không để ý xi nhan vẫn phải thoát được. Người sau xe đỗ chỉ tính từ lúc ló ra khỏi xe.
- **Mức phanh dùng để tính lấy từ thông số xe đã trừ hao**, có một bài so với quãng phanh thật của xe, để phép tính không lạc quan hơn chiếc xe người chơi đang lái.
- **Xe đỗ khai trong `data/scenarios`, nằm trên vỉa hè, và luôn có mặt**, kể cả khi tắt tình huống: nếu chỉ hiện khi sắp có người lao ra thì chính nó là lời báo trước.
- **Thưa: cách nhau ít nhất 120 giây, cùng một tình huống thì 420 giây.** Trên tuyến đang chơi là khoảng 1 tới 6 lần trong 30 phút.
- **Lưu chuyến nay lưu cả dòng xe** (file lưu bản 2), vì tình huống dở dang chỉ chạy tiếp đúng khi mọi xe quanh nó về đúng chỗ. File bản cũ vẫn mở được, dòng xe được rải lại như trước. File lớn từ 7 KB lên khoảng 0,3 MB (Ùn tắc: 0,9 MB), nên việc
  đổi ra chữ chuyển sang luồng ghi; luồng chính chỉ chép trạng thái, 0,4 tới 0,5 ms.
- **Xếp lại xe cùng seed phải trùng với một dòng xe vừa mở**: `Traffic::clear` nay đưa cả id và lịch đổi xe về đầu. Trước đó lượt chơi lại lệch từ nhịp đầu tiên, bài `hnhp_scenarios` bắt được.
- **"Kịp phản ứng" tính cả việc người chơi đang tăng tốc.** Lúc đầu phép tính coi tốc độ là không đổi: xe bên tạt vào lúc người chơi mới 30 km/h và đang đạp ga, hai giây sau họ đã 60 km/h, không tránh được nữa. Cận trên (`within`, để còn bất ngờ) thì tính như
  họ thôi tăng tốc.
- **Cú chạm giữa hai nhịp giao thông vẫn được ghi.** Lõi chạy 20 Hz, vật lý xe 60 Hz: ở 60 km/h người chơi chạm đuôi xe rồi bật ra gọn giữa hai nhịp, nên cú chạm mất và xe kia chạy tiếp. Nay người chơi khựng quá 2 m/s trong một nhịp `[ước]` thì dò cả chỗ
  đáng lẽ đã đi qua. Lỗi này có từ V04-01 và từng che lỗi ở dòng trên: bài "thoát được" của `cat_dau` xanh trong khi xe đã đâm.
- **Dựng sẵn cảnh (`--scenario`) thì vai diễn đi cùng người chơi từ lúc đứng yên**, tăng tốc được như xe người chơi, và làn của nó được dọn trống. Thiếu việc này thì giữa dòng xe `cat_dau` chỉ diễn ra 8 tới 9 trên 20 lượt. Chỉ ở cảnh dựng sẵn; khi chơi thường vai diễn lấy từ dòng xe đang chạy.
- **Đồng hồ đèn về 0 khi gọi `--scenario`**: pha đèn cũng là đầu vào của dòng xe.
- **Trong bài thử, ảnh chụp và phép đo FPS thì tình huống không tự xảy ra** (`Traffic.surprises`), trừ bài nào tự bật. Một xe phanh gấp hay hỏng giữa làn làm hỏng số đo của bài về chuyện khác và làm bài ấy dài thêm tới 75 giây. `hnhp_traffic` bật, vì nó
  là chuyến đi của người chơi mới; `hnhp_scenarios` gọi từng cái.

## 2026-12-26: Xe máy sang làn trong nút, xe buýt quét mép vỉa hè (V04-09)

- **Xe máy vừa dời sang làn kế thì xin lại lượt vào nút** cho đường rẽ của làn mới, không mang theo lượt của làn cũ.
- **Xe buýt đang rẽ dừng cho người mà mũi xe sẽ quét qua ở mép vỉa hè**, kể cả khi người ấy chỉ đang đứng chờ. Trước đó chỉ thân xe ở chỗ hiện tại được xét (`130 210 250 151002`).
