# CarSML: master prompt

Đây là bản đang có hiệu lực. Bản gốc của chủ dự án giữ nguyên ở [game-requirement.md](game-requirement.md) để tra lại;
chỗ nào khác nhau thì theo file này. Chi tiết từng mảng nằm trong [spec/](spec/), số mục giữ như bản gốc.

## 1. Sản phẩm

CarSML là game mô phỏng lái ô tô ở Việt Nam: 3D, một người chơi, offline, chạy native trên Windows 10/11 64-bit.
Giao diện tiếng Việt, kiến trúc chừa sẵn tiếng Anh. Người chơi tải về, mở `CarSML.exe`, chọn xe, chọn tuyến, ngồi vào ghế
lái và đi một chuyến có giao thông, luật lệ, thời tiết, phạt nguội và phong cảnh Việt Nam.

Dành cho người đang học lái, mới có bằng, muốn luyện số sàn, cao tốc, đường dài hoặc tìm hiểu luật.

Thứ tự ưu tiên khi phải chọn:

1. Cảm giác điều khiển xe
2. Độ chính xác của giao thông và luật Việt Nam
3. Ổn định
4. Hiệu năng
5. Độ chân thực của cabin và môi trường
6. Số lượng nội dung
7. Hiệu ứng trang trí

Không phải game đua xe. Không thưởng điểm cho việc chạy quá tốc độ. Chưa làm: Android, iOS, web, multiplayer, tài khoản
online, mua hàng trong game.

## 2. Quyết định đã chốt (2026-12-24)

| Việc | Quyết định |
|---|---|
| Engine | Godot 4.8 cho hình ảnh, giao diện, âm thanh, input. Không dùng Bevy |
| Ngôn ngữ | Rust cho lõi mô phỏng, gắn vào Godot bằng GDExtension. GDScript chỉ để nối giao diện và cảnh |
| Asset | Ưu tiên model miễn phí có giấy phép cho phép phát hành lại, thiếu mới tự dựng bằng Blender. Không mua |
| Chuẩn hình ảnh | [concept-01.png](concept-01.png). Tên "Việt Lộ" trong ảnh đổi thành CarSML |
| GitHub | Repo `MinhTuan2405/CarSML` công khai từ 2026-12-24 theo quyết định của chủ dự án. Được push code và release lên đó. Không đưa token, mật khẩu, dữ liệu riêng vào repo |
| Nhịp làm | Làm liên tục qua các bản, không dừng chờ duyệt. Góp ý của chủ dự án về bản nào thì xử lý ngay khi nhận được |

## 3. Kiến trúc

- **Lõi mô phỏng** là crate Rust thuần, không phụ thuộc Godot: động lực học xe, hộp số, AI giao thông, luật, định tuyến, chấm điểm,
  replay, save. Chạy test được trên Linux không cần GPU.
- **Cầu nối** là một crate GDExtension mỏng, đưa trạng thái từ lõi sang Godot. Build ra `.so` để thử trên server và `.dll` cho
  Windows (`x86_64-pc-windows-gnu`).
- **Godot** lo render, giao diện, âm thanh, thiết bị điều khiển và va chạm (Jolt có sẵn).
- Vật lý xe chạy fixed timestep, có substep cho lốp và phanh; kết quả không phụ thuộc FPS.
- Thông số xe, luật, biển báo, tuyến, bài tập nằm trong file dữ liệu, không viết cứng trong code.
- Bắt đầu với ít crate; chỉ tách thêm khi có lý do.
- Ghim phiên bản Godot, toolchain Rust và thư viện; commit `Cargo.lock`. Bản đầu tiên phải thử việc gắn Rust vào Godot 4.8 và
  build DLL Windows trước khi viết tính năng.

Chi tiết: [spec/06-ky-thuat.md](spec/06-ky-thuat.md).

## 4. Hình ảnh và asset

**Đạt chuẩn khi** đặt ảnh chụp trong game cạnh `concept-01.png` thì cùng bố cục, cùng không khí, và nhìn gần không thấy lỗi:

- Không móp, gợn sóng, thủng, răng cưa ở xe và cabin. Không cắt lưới tự động hàng loạt trên phần nhìn gần (vỏ xe, vô lăng, táp-lô,
  tấm cửa, lưới tản nhiệt); phần khuất mới cắt mạnh, chi tiết nhỏ chuyển sang normal map.
- Gỡ logo xong phải vá kín chỗ gỡ, kể cả vết hằn trong normal map.
- Mỗi model đưa vào game có ảnh chụp cận cảnh và đã được xem lại.
- Đồng hồ, gương, màn hình GPS hiển thị dữ liệu thật của game.

**Nguồn dùng được:** Objaverse (model gốc Sketchfab, không cần tài khoản), Poly Haven, ambientCG, MakeHuman, đồ tự dựng.

**Giấy phép:** chỉ CC0, CC BY hoặc giấy phép cho phép phát hành lại và chỉnh sửa. Kiểm tra giấy phép của từng model, ghi tác giả,
đường dẫn và phần đã chỉnh vào `CREDITS.md` ngay khi thêm. Không lấy model bóc từ game khác.

**Thương hiệu:** gỡ logo và chữ hiệu ngay khi nhập. Trước khi repo hoặc bản game được mở public, xe người chơi phải đổi dáng đầu và
đuôi, hoặc thay bằng xe khác, để không nhận ra là xe của hãng.

File model nặng không đưa vào git; có script tải và xử lý lại từ nguồn. Danh sách đồ còn thiếu ghi ở `ASSETS_TODO.md`.

## 5. Hiệu năng

- Máy chính: Ryzen 5, RTX 3050, 16 GB RAM. Mục tiêu 1080p, 60 FPS.
- Máy tối thiểu: 4 nhân, card tích hợp, 8 GB RAM. Mục tiêu 720p, 30 FPS. Chỉ công bố khi đã đo trên máy như vậy.
- Mỗi bản phải đo FPS trong cabin **khi cả ba gương đang bật** và ghi vào `STATUS.md` cùng tên máy đo. Số đo trên server chỉ để so
  giữa các bản.
- Mốc đầu: mẫu ngày 2026-12-24 đạt 27-30 FPS ở 1080p trên RTX 3060 khi bật ba gương. Đây là việc phải xử lý ở v0.1.
- Gương: vẽ luân phiên, độ phân giải thấp, dùng bản xe và cảnh rút gọn.
- Chia chunk, LOD và mức Low/Medium có từ tuyến đầu tiên, không để dồn về cuối.

## 6. Luật giao thông

- Chỉ lấy từ văn bản chính thức. Không ghi mức phạt từ trí nhớ, không suy diễn. Luật chưa đối chiếu thì không dùng để phạt.
- Mỗi quy định có nguồn, điều khoản, ngày bắt đầu và ngày hết hiệu lực. Game áp dụng theo ngày, đổi văn bản không phải sửa code.
- Cần theo dõi: Nghị định 238/2026 sửa Nghị định 168/2024; dự thảo QCVN 41:2026/BXD thay QCVN 41:2024/BGTVT. Số hiệu văn bản hợp nhất
  55/VBHN-VPQH chưa kiểm chứng được.
- Tách riêng ba thứ: điểm kỹ năng, điểm giấy phép mô phỏng, tiền phạt mô phỏng.

Chi tiết: [spec/03-giao-thong-luat.md](spec/03-giao-thong-luat.md).

## 7. Lộ trình

Mỗi bản là một file ZIP chạy được trên Windows, đưa lên GitHub Release của repo (công khai từ 2026-12-24).

| Bản | Nội dung | Xong khi |
|---|---|---|
| **v0.1** Lái được | Rust gắn vào Godot, build Windows. Một xe hết lồi lõm, đoạn cao tốc mẫu, cabin, camera ngoài, bàn phím, số tự động và số lùi, đồng hồ chạy thật, tiếng máy và lốp, menu và cài đặt cơ bản có lưu, gương đã giảm tải | Lái được từ đầu đến cuối đoạn đường; có số đo FPS |
| **v0.2** Xe thật | Hệ thống treo, lốp, hộp số tự động và số sàn có côn, đề-pa, chết máy. Đèn, xi nhan, gạt mưa, chỉnh ghế và gương, tay cầm | Bộ test vật lý ở mục 18 đạt |
| **v0.3** Tuyến đầu | 5-8 km theo hành lang Hà Nội - Hải Phòng: bãi đỗ, khu phố, ngã tư, đường dẫn, cao tốc, lối ra. Biển báo, đèn chạy theo chu kỳ, GPS tính lại đường. Chunk, LOD, mức đồ họa Low/Medium/High, lưu chuyến đi | Đi hết tuyến, đi sai đường GPS dẫn lại được |
| **v0.4** Giao thông | Ô tô, xe máy, xe tải, xe buýt, người đi bộ, mật độ, tránh va chạm | Chạy 30 phút không kẹt vĩnh viễn, không xuyên nhau |
| **v0.5** Luật | Bộ luật, thư viện biển, phát hiện vi phạm, camera, phạt nguội, replay, xem lại | Mọi mức phạt hiển thị đều có nguồn đã đối chiếu |
| **v0.6** Học lái | Sân tập, đỗ xe, côn, dốc, cao tốc, tình huống, chấm điểm, hồ sơ tài xế, vô lăng USB | Mỗi bài có điều kiện đạt, trượt và tập lại |
| **v0.7** Mở rộng | Đủ tuyến Hà Nội - Hải Phòng, quốc lộ thay thế, Đà Nẵng - Huế, đèo và hầm Hải Vân. Ba xe, gara, nhiên liệu, thu phí, trạm nghỉ, thời tiết, ngày đêm | Hai tuyến đi được từ đầu đến cuối |
| **v0.8** Tối ưu | Mức Very Low và Ultra, tự nhận cấu hình, streaming, benchmark, rò rỉ bộ nhớ | Có báo cáo đo trên máy Windows thật |
| **v0.9** Hoàn thiện | Đủ màn hình, bỏ đồ tạm, rà luật, rà giấy phép, bộ cài đặt | Không còn đồ tạm ở phần cốt lõi |
| **v1.0** Phát hành | Kiểm thử trên Windows, cài, gỡ, chơi offline | Đạt mục 9 |

Force feedback cho vô lăng làm sau v0.6, khi có thiết bị để thử.

## 8. Cách làm việc

- Tự làm trọn: viết code, dựng asset, chạy, đọc lỗi, sửa, test, đóng gói. Không trả về hướng dẫn để chủ dự án tự làm.
- Chỉ hỏi khi cần: đổi phạm vi, tiền, tài khoản hoặc mật khẩu, mở public, xóa dữ liệu không phải của mình. Trong lúc chờ, làm tiếp việc
  không phụ thuộc.
- Máy Windows của chủ dự án chỉ để chơi và thử; không yêu cầu cài công cụ phát triển trên đó.
- Server dùng chung và không có sudo: cài công cụ trong home hoặc Docker rootless. Không đụng project, service, firewall, port của người khác.
- Làm trong worktree riêng, `main` luôn build được. Không đưa mật khẩu, token vào code.
- Việc cần làm chia thành ticket ở [tickets/](../README.md), trạng thái từng việc nằm trên board. Chọn việc từ đó, xong thì cập nhật board.
- Trạng thái dự án nằm trong bốn file ở gốc repo: `CLAUDE.md` (cách làm việc, lệnh build), `STATUS.md` (đã kiểm chứng gì, số đo,
  lỗi còn lại), `DECISIONS.md` (quyết định và lý do), `ASSETS_TODO.md`. Mỗi phiên đọc `CLAUDE.md` và `STATUS.md` trước, cập nhật trước khi dừng.
- Sau mỗi bản, báo cáo ngắn bằng tiếng Việt: chơi được gì, chưa được gì, lỗi còn lại, số đo, phần chưa thử trên Windows, link tải.

## 9. Thế nào là xong

Một tính năng xong khi có code thật, đã gắn vào game, build được, mở được từ trong game, có xử lý lỗi và đã được kiểm tra. Mới viết code mà
chưa thử thì ghi là chưa kiểm chứng.

Bản 1.0 chỉ phát hành khi trên Windows thật: cài và chơi offline được, đi hết tuyến, cabin, gương, đồng hồ, giao thông, phạt nguội, replay, lưu game
đều hoạt động, luật đã đối chiếu, giấy phép asset đầy đủ, không còn lỗi crash nghiêm trọng đã biết. Chưa thử được trên Windows thì vẫn là bản RC.

## 10. Không được

- Bịa FPS, kết quả test, luật, mức phạt hoặc dữ liệu bản đồ.
- Để nút bấm không hoạt động, dùng ảnh tĩnh thay cảnh 3D, hoặc gọi build thành công là game hoàn chỉnh.
- Di chuyển xe bằng cách đổi vị trí trực tiếp, hoặc để vật lý phụ thuộc FPS.
- Đưa asset không có quyền phân phối vào bản phát hành.
- Xóa test hoặc tắt tính năng cốt lõi để qua lỗi hay tăng FPS.
- Tự mở public, đổi tên CarSML, bỏ Rust, hoặc chuyển sang web, Unity, Unreal.
