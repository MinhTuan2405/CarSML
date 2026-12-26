# Trạng thái

Chỉ ghi điều đã thử thật. Cập nhật lần cuối: 2026-12-26, sau V01-07 tới V01-12, V01-14, V01-16, V02-01 tới V02-10, V03-01, V03-02, V03-03, V03-04, V03-05, V03-06, V03-07, V04-01, V04-02, V04-03a, V04-03, V04-04, V04-05, V04-06, V04-07, V04-08, V04-09, V04-10, V04-11, V04-12, V04-13, V05-01, V05-02, V05-06, V06-01, V06-04, V09-03.

## Đã kiểm chứng

| Việc | Cách thử | Kết quả |
|---|---|---|
| Hàm Rust chạy trong Godot trên Linux | `scripts/test.sh`, Godot 4.8 headless | PASS |
| Gói phát hành: ZIP, `SHA256SUMS`, ghi chú | `scripts/package.sh && scripts/test-package.sh`, Wine headless, `CarSML.exe` mở thẳng từ thư mục vừa giải nén | PASS ở bản thử 0.3.0 (2026-12-25, chưa phát hành): ZIP 224 MB, smoke test và lái hết tuyến đạt, PCK có đủ 9 model |
| Gói không mang đường dẫn máy dựng (V02-09b) | `scripts/test-package.sh`, 2026-12-24; ca âm: DLL có chèn đường dẫn home | PASS: `carsml_godot.dll` không còn tên tài khoản ở dạng nào (trước: 136 chuỗi đường dẫn và 20 tên ký hiệu thư viện import); hai ca âm FAIL đúng |
| Bản 0.0.1 tự cập nhật lên đúng ZIP và `SHA256SUMS` của `package.sh` | `scripts/test-package.sh`, Wine headless, máy chủ giả | PASS: mở lại đúng bản mới, mọi file trong gói đúng chỗ |
| Cập nhật thật qua HTTPS: bản 0.0.1 lên v0.1.0 trên GitHub | `scripts/test-update-live.sh`, 2026-12-24, Wine có mạng, chứng chỉ gốc của server | PASS: mở lại đúng 0.1.0, mọi file giống ZIP tải bằng curl, cài đặt còn nguyên, smoke test đạt. Không có file chứng chỉ thì Wine báo `TLS handshake error: -9984` |
| Gói hỏng hoặc thiếu model bị chặn | `test-package.sh` (checksum sai, thiếu `data/`); đổi tên `game/models/` hoặc một model rồi chạy `package.sh` | FAIL đúng, câu báo nói chạy `tools/build_models.sh` |
| Xuất `CarSML.exe`, `CarSML.pck`, `carsml_godot.dll` | `scripts/build-windows.sh` | Đạt; DLL chỉ cần thư viện có sẵn của Windows |
| Bản Windows mở được, hàm Rust chạy đúng, tài xế máy lái hết tuyến | `scripts/test-windows.sh`, Wine 10.0 headless, thư mục có dấu và khoảng trắng | PASS, số đo trùng bản Linux |
| Một lệnh từ clone mới | `scripts/build-all.sh` trong bản `git clone`, không có `game/models/` | Thoát 0, 485 giây lúc V04-08 (2026-12-25, tải máy 20 tới 25; trước ticket đó là 503 và 515 giây) |
| Lưu chuyến đi trong lõi: chụp trạng thái, nạp vào xe khác, chạy tiếp 10 giây | `cargo test -p carsml-core --test save`: số tự động, số sàn đang nửa côn, máy chết | Đạt, trùng từng bit. Số đo của xe trước và sau thay đổi giống hệt |
| Lưu giữa tuyến, bỏ cảnh, dựng lại từ file, lái tới đích | `--drive-test trip` | PASS: lệch 0,000 mm lúc mở lại và cả sau 2 giây chạy tiếp; tới đích thì file lưu bị xóa |
| Lưu ngay sau khi rẽ ở ngã tư của mạng thử, dựng lại cảnh, lái tới lối ra; lưu giữa ngã tư ở lượt qua thứ hai của tuyến; chuyến của tuyến khác bị từ chối | `--drive-test net_trip` | PASS: lệch 0,000 mm, đúng lượt. Bỏ phần nhớ lý trình thì FAIL ở lượt hai |
| Xe do máy lái trong lõi (V04-01): 30 phút mô phỏng trên ba mạng, ba seed, hai mật độ; ca âm: đặt sẵn hai xe đè nhau, xe vượt đỏ, nút bị khóa thì bộ kiểm phải báo | `cargo test -p carsml-core --test traffic --test traffic_long` | PASS: không xe nào đè nhau, vượt đèn đỏ hay kẹt; cả bài chạy khoảng 6 giây |
| Như trên với 25 seed khác, 150 lượt | `many_more_seeds`, nay là `scripts/test-deep.sh traffic 700` | PASS ở năm khoảng seed đã thử; đứng lâu nhất 99 giây, là hàng chờ đèn đỏ |
| Xe máy đi chung với ô tô (V04-02): 30 phút mô phỏng trên ba mạng, ba seed, hai mật độ (tuyến đang chơi 80 ô tô và 130 xe máy, 130 và 210); hộp thân xe có hướng của ô tô, xe máy, người chơi đứng yên | `cargo test -p carsml-core --test traffic_long --test traffic`; bộ kiểm có ca âm cho hộp hẹp và cho xi nhan | PASS: không chồng nhau, không vượt đỏ, không kẹt, không xe máy nào lên đường dẫn hay cao tốc |
| Như trên với 28 seed khác, 308 lượt mỗi dải (nửa ít nửa đông, có và không có xe máy) | `many_more_seeds`, nay là `scripts/test-deep.sh traffic 9100`, rồi `12000` | PASS cả 616 lượt; đứng lâu nhất 122 giây, phanh gấp nhất 9,5 m/s²; ô tô sang làn 485.045 lần, xi nhan trước ít nhất 3,0 giây; xe máy 143.541 lần, ít nhất 1,6 giây. Dải 9100 từng bắt được một làn đứng 60 giây (seed 9113), đã sửa, ca nhỏ ở `traffic_bikes.rs` |
| Lỗi hiếm ở mật độ cao (V04-09): xe đè nhau trong nút, nút khóa cứng, người và xe chờ nhau mãi | Ba lượt của ticket và mọi lượt từng hỏng, 61 lượt `scripts/test-deep.sh one`; `scripts/test-deep.sh traffic 151000` (2026-12-26, 485 lượt 30 phút, 8 luồng, 37 phút 19 giây) | 61 lượt có tên sạch. **Dải 151000 chưa sạch: 3 trên 485 lượt hỏng** (dải 119000 trước đó: 5). Một lượt ở mức game (`dong 151004`) đã sửa, có ca nhỏ, chạy lại sạch cùng 25 seed mới của mức Đông (161000). Hai lượt trên mức game: `130 210 250 151000` hết nhờ cùng cách sửa, `130 210 250 151002` còn hỏng, xem "Chưa xong". Sau lần sửa cuối chưa chạy dải mới nào |
| Sáu mức mật độ của game, 25 seed mỗi mức từ 131000, có người đi bộ và người chơi lái | `.scratch/V04-04/levels.sh`, 150 lượt 30 phút, 2026-12-26 | 4 lượt hỏng: hai đã sửa (`binh_thuong 131024`, `thua 131009`), hai còn lại (`un_tac 131005`, `dong 131022`) sửa ở V04-09, có ca nhỏ. Sau khi sửa: 25 seed mới mỗi mức ở Bình thường và Thưa (143000) sạch cả 50 |
| Bốn tình huống bất ngờ, sáu cách diễn (V04-05): người lái chậm 1 giây thoát được, không phản ứng thì va chạm | `scripts/test-deep.sh scenarios` (2026-12-26): 20 seed mỗi cách, mọi chỗ khai, giữa dòng xe, lúc đang chạy và lúc xuất phát từ đứng yên | 240 trên 240 lượt diễn ra; người lái cẩn thận không va chạm lượt nào; không phản ứng thì lượt nào cũng va chạm |
| Như trên bằng xe thật trong cảnh thật; cùng seed cùng diễn biến; xe hỏng nháy hai bên; câu báo; công tắc trong Cài đặt | `drive-hnhp_scenarios` | PASS. Gọi lần lượt từng chỗ khai: chỗ nào ở làn mà tài xế máy đi theo tuyến thì đều diễn ra, trừ hai chỗ sau xe `xe_tai_pho_2_cuoi` (xem hạn chế) |
| Tình huống tự xảy ra khi chơi, thưa | `drive-hnhp_traffic`: 2 lần trong 13 phút mô phỏng. Dải sâu 181000, 60 lượt 30 phút có người chơi: 92 lần | PASS. Nhiều nhất là người băng ngang (39), xe hỏng (27), xe máy tạt (21); xe trước phanh gấp chỉ 3 |
| Lỗi cấy cho V04-05 và V04-09 | `.scratch/V04-05/loi_cay.py`: sửa hỏng chín chỗ, mỗi chỗ chạy bài của nó | Cả chín đều đỏ, bản không sửa thì xanh |
| Ảnh sáu cách diễn: dấu hiệu, lúc nguy hiểm, sau đó, từ trên cao, cận cảnh | `tools/shoot.sh scenario` (RTX 3090), đã mở từng ảnh | 30 ảnh. Thấy đèn phanh, xi nhan, hai đèn báo nguy, người đứng dưới lòng đường ngay sau xe đỗ |
| Lỗi hiếm V04-09, hai lượt còn lại | `scripts/test-deep.sh one ha_noi_hai_phong_01 130 210 0 171002` và `130 210 250 151002`, mã cuối; ca nhỏ của mỗi lỗi đỏ khi bỏ cách sửa. Chạy lại cả ba lượt gốc của ticket (seed 20000, 20006, 20016) | Sạch cả năm |
| Toàn bộ build và test sau V04-05 | `scripts/build-all.sh`, 6 bài cùng lúc, 2026-12-26 | PASS, không bài nào vượt ngân sách CPU. `hnhp_traffic` 198 trên 210 giây, còn sát: có lần đo 227 ngay sau khi máy khởi động |
| Dải sâu của V04-05, V04-09 | `scripts/test-deep.sh traffic 181000` (2026-12-26, 485 lượt, 8 luồng, 35 phút 46 giây) | **Chưa sạch: 2 trên 485 lượt hỏng**, đều ở 130 ô tô, 210 xe máy, 250 người (trên mức game). 60 lượt ở sáu mức game sạch cả |
| Từng thói quen của xe máy: vượt ô tô bò ở làn rộng, không vượt ở làn hẹp; đi song song; luồn lên vạch ở lề và giữa hai hàng xe, đứng lại khi khe hẹp; dồn ở vạch rồi đi trước ô tô; ô tô rẽ phải nhường xe máy bên phải, còn xe máy ở sau đuôi ô tô đang xi nhan phải thì không len vào; rẽ trái từ lề; không chui vào khe hẹp bên phải người chơi; ghi điểm mù một lần; người chơi quệt đuôi xe máy đang lướt qua thì được báo là va chạm | `cargo test -p carsml-core --test traffic_bikes` | PASS |
| Trong game: xe máy có trên phố, đại lộ, ngoại thành, không có trên đường dẫn và cao tốc; đứng ở vạch khi đèn đỏ tại ba ngã tư; hình nằm đúng chỗ lõi nói; tài xế máy đi hết tuyến không chạm ai | `--drive-test hnhp_traffic`, `hnhp_queue` | PASS: hình lệch lõi nhiều nhất 4 cm; 25 lần xe máy ở điểm mù quá một giây được báo |
| Hình xe máy: chờ đèn đỏ với xe máy hai bên và phía trước, gương trái, sát lề phố, hàng chờ từ trên cao, chở hai người | `tools/shoot.sh traffic` (`TRAFFIC_VIEWS=xe_may_den_do,...`), đã mở ảnh xem và đặt cạnh `concept-01.png` | Đạt |
| Tài xế máy đi hết tuyến đang chơi giữa 90 ô tô và 130 xe máy; gặp xe trên phố, đại lộ, ngoại thành, đường dẫn, cao tốc, cả hai chiều | `--drive-test hnhp_traffic` | PASS: không chạm xe nào, không vượt đèn đỏ, 608 giây |
| Xe dừng ở vạch khi đèn đỏ tại ba ngã tư của tuyến, hình trong cảnh nằm đúng chỗ lõi nói | `--drive-test hnhp_queue`, nhìn 170 giây | PASS: không xe nào qua vạch lúc đỏ |
| Xe do máy lái không lấn vào cột, thân cây, thùng rác, hộ lan: mọi loại xe quét qua mọi đường rẽ của tuyến, rồi 150 ô tô và 120 xe máy chạy 20 phút, đều phải hở trên 0,1 m; có ca âm dựng cột giữa làn | Bài `hnhp_posts`; từ V04-08 là cuối `--drive-test hnhp_scene`, 90 ô tô và 130 xe máy, 10 phút | PASS: 504 lượt rẽ, 3,2 triệu lần dò (cả xe máy, V04-02), không lần nào vướng |
| Tài xế máy lái hết tuyến giữa dòng xe không cạ vào vật ven đường | `--drive-test hnhp_traffic` | PASS: chỗ sát nhất còn hở trên 1 m |
| Người chơi đạp hết ga húc vào đuôi xe đang đứng | Cuối `--drive-test hnhp_queue` | PASS: không xuyên qua, xe kia đứng lại một lúc rồi đi tiếp |
| Hình xe do máy lái: chờ đèn đỏ, ngược chiều, đổi làn, nhập làn, ngã tư từ trên cao, cận cảnh bánh | `tools/shoot.sh traffic`, đã mở ảnh xem và đặt cạnh `concept-01.png` | Đạt |
| Đèn xe do máy lái (V04-06): đèn phanh sáng trong một nhịp lõi, tắt sau 0,55 giây (trễ 0,6 trừ sai số một nhịp), đứng chờ vẫn sáng; xi nhan đúng bên từ trước khi dịch ngang, 90 lần/phút; trời tối thì mọi xe bật đèn gần và đèn hậu, nhiều nhất 4 xe rọi mặt đường | `--drive-test hnhp_lamps`; ngưỡng và trễ: `cargo test -p carsml-godot` | PASS |
| Hình đèn của bảy loại xe, trước và sau; đèn phanh ở đèn đỏ, xi nhan trên cao tốc, đêm trong phố, trên cao tốc, trong ba gương | `tools/shoot.sh traffic`, đã mở ảnh xem | Đạt |
| Xếp lại xe (`Traffic.restart`) ở mọi 25 m trên ba tuyến của mạng thử, rồi chạy tiếp 60 giây | `--drive-test net_traffic`, xe do bài thử thêm vào | PASS: xe nào cũng ở trên làn đúng chiều hoặc trong nút, không đè nhau hay đè người chơi |
| Tiếp tục và Chuyến mới trong menu bằng chuột, phím, tay cầm giả; về menu, Thoát, đóng cửa sổ; file hỏng | `--menu-test trip`, rồi `trip_back` ở tiến trình khác | PASS |
| Bấm nút X của cửa sổ thật khi xe đang chạy | Game mở bình thường trên Xvfb có GPU, gửi `WM_DELETE_WINDOW` | Thoát mã 0 sau 0,9 giây, mở lại đúng quãng đường |
| Cập nhật game không đụng chuyến đang lưu | `scripts/test-update.sh`, Wine headless | PASS: file giống từng byte, cả bản cũ và bản mới đều đọc được |
| Một lần tự lưu | `--drive-test trip`, bản dev, Linux | Luồng chính bận khoảng 0,3 ms, file 7 KB |
| Tải cảnh theo đoạn (V03-06): vật dò chạy 230 km/h theo tuyến và theo mọi làn của mạng, dưới bánh luôn có va chạm; biển và đèn kịp hiện; dựng lại một đoạn giống hệt; mở chuyến lưu giữa tuyến chỉ dựng quanh xe; thoát giữa lúc đang dựng | `--drive-test stream_fast`, `stream_lanes`, `stream_rebuild`, `stream_quit`; mở chuyến lưu: `hnhp_trip` | PASS: 25.428 và 133.504 lần dò, không hụt lần nào; không lần nào phải dựng vội mặt đường |
| Đổi mức đồ họa 20 lần khi đang chạy | Cuối `--drive-test stream_rebuild` | PASS: số node, object, bộ nhớ không tăng; biển, đèn, vạch, gương, đồng hồ có ở mọi mức |
| Hình ba mức đồ họa ở ngã tư phố và cao tốc | `tools/shoot.sh quality`, đã mở ảnh xem | Đạt. Mức Thấp: chữ nhỏ trên GPS hơi nhòe, không thấy núi ở xa |
| Mạng thử không hiện ở màn hình chọn tuyến khi mở game bình thường | `--menu-test routes` | PASS |
| Model người và xe máy (V04-03a): 6 người đi bộ, 2 người lái, 2 xe; đủ node, clip, vật liệu, tam giác trong ngân sách; cổ chân trôi dưới 12 mm lúc đặt chân, đế giày sát đất; tay người lái ở tay cầm khi lái hết hai bên | `--people test` (trong `scripts/test.sh`), Godot headless. Chưa dựng model thì bỏ qua phần file | PASS |
| Người đi bộ trong lõi (V04-03): 30 phút trên tuyến đang chơi ở mật độ game (90 ô tô, 130 xe máy, 150 người): không ai chạm xe, xuống đường ngoài chỗ qua, bước xuống lúc xe có đèn xanh, đi xuyên vật, chồng nhau hay kẹt; ca âm cho từng loại lỗi | `cargo test -p carsml-core --test traffic_long --test traffic_walkers` | PASS |
| Như trên với 25 seed mỗi mức, 425 lượt, 125 lượt có người tới 250 người | `scripts/test-deep.sh traffic 52000` (2026-12-25, 8 luồng, 22 phút) | **Còn 3 lượt hỏng**, đều ở 130 ô tô, 210 xe máy, 250 người (trên mức game): 52004, 52013 xe đè nhau trong nút, 52018 nút khóa cứng. Không lỗi nào của người đi bộ. Ba lượt này, và 43018 của dải trước, đã sạch với V04-09 |
| Người đi bộ trong game: hình lệch lõi 0 mm, chân trụ trượt trung bình 0,13 m/s, người ở gần có thân va chạm; tài xế máy lái hết tuyến không chạm ai; đèn vừa xanh mà còn người trên vạch thì xe xuống 0,3 m/s, tài xế không nhìn người thì chạm và lõi ghi đúng một sự kiện | `--drive-test hnhp_traffic`, `hnhp_queue`; vật trên vỉa hè khớp cảnh: `hnhp_scene` | PASS |
| Xe máy có tạt đầu người chơi không (`hnhp_guide`, V04-09) | Ghi vết 4 giây trước cú chạm ở seed 2, 16, 18, 19, 22; sửa tài xế máy rồi chạy lại đúng năm seed, 2026-12-26 | Ba cú chạm (2, 16, 19) đều do tài xế máy rẽ phải đè vào xe máy đang đi thẳng bên cạnh. Sau khi sửa: cả năm seed không chạm. Seed 16 và 19 quá hạn 400 giây ở chặng về lại tuyến; đã xem vết của 19: hàng chờ đèn ở `ngang_3_nam`, khoảng năm chu kỳ, rồi qua được. Seed của bộ test mất 169 giây |
| Hình người đi bộ: qua vạch trước mũi xe đang chờ đèn đỏ, đi hai chiều trên vỉa hè, đứng chờ ở bờ, ngã tư từ trên cao, cận cảnh | `TRAFFIC_VIEWS=nguoi_qua_duong,nguoi_via_he,nguoi_cho_goc_pho,nguoi_nga_tu_tren_cao,nguoi_can_canh tools/shoot.sh traffic`, đã mở ảnh xem và đặt cạnh `concept-01.png` | Đạt |
| Hình người và xe máy trên phố mẫu | `tools/shoot.sh people`, 24 ảnh (có cận mặt đủ 8 người), đã mở xem và đặt cạnh `concept-01.png` | Đạt; nhìn sát thì tóc còn là khối cứng |
| Bộ test gọn, bám yêu cầu (V04-08): mỗi bài ghi yêu cầu nó bảo vệ, ba tầng, bảng thời gian ở cuối | `scripts/test.sh` đo xen kẽ ba lượt với bản trước; số giữa. Lỗi cấy: báo cáo của ticket | PASS: `test.sh` từ 1.985 xuống 1.505 giây CPU, 209 xuống 157 giây thật; `cargo test` từ 485 xuống 110 giây CPU; `--quick` 17 giây. Lỗi cấy nào cũng có bài đỏ |
| Tầng đầy đủ sau khi có mức mật độ (V04-12) | Đo từng bài trước và sau; lỗi cấy cho mỗi bài bị đổi, 2026-12-26 | Giây CPU: `hnhp_traffic` 225 xuống 119, `hnhp_trip` 146 xuống 111, `hnhp_guide` 138 xuống 67, `traffic_long` 93; ngân sách ba bài lái giữ nguyên. Lỗi cấy: cả bốn bài đều đỏ |
| Bảng quy định giao thông (V05-01): 117 dòng ở `data/laws/vietnam/`, mỗi dòng có văn bản, điều khoản, hiệu lực, câu trích, URL nguồn chính thức; 46 mã biển so lại với bản màu của QCVN 41:2024 | Script dựng bảng cắt từng câu trích từ toàn văn đã tải và dừng nếu câu không có trong văn bản; mức tiền đọc từ câu đầu của khoản, điểm trừ từ khoản 16 Điều 6; `uv run tools/signs/draw_atlas.py --check` | 113 dòng đã đối chiếu, 4 chưa (lý do ghi ở từng dòng). Biển: 32 mã đã đối chiếu, 14 chưa. Nghị định 238/2026/NĐ-CP có thật, hiệu lực 15/08/2026, không đổi mức tiền hay điểm trừ của ô tô trong bảng |
| Đổi ngày thì áp đúng bản luật của ngày đó (V05-02): 14/08/2026 và 15/08/2026 chỉ khác ở điểm có `amendment`; trước 01/01/2025 thì báo không có dữ liệu; bốn bậc vượt tốc độ ở biên; dòng chưa đối chiếu không có mức phạt; thêm văn bản chỉ bằng dữ liệu | `cargo test -p carsml-core --test law` | PASS; bộ kiểm có ca âm cho từng phép kiểm |
| Màn hình Luật và biển báo: đổi ngày bằng nút thì nội dung đổi ngay, mở lại vẫn giữ ngày; tìm biển theo mã, theo tên có dấu và không dấu; mọi nút bằng chuột, cuộn bằng phím | `--menu-test law`, `layout`; giữ ngày qua hai tiến trình: `write` rồi `read` | PASS |
| `tools/laws/` tải lại 19 file từ nguồn chính thức và dựng lại bảng | `fetch.py` rồi `build_laws.py` vào thư mục khác, so bằng `diff -r`, 2026-12-25 | SHA-256 khớp cả 19; bảng giống hệt bản V05-01, chỉ thêm `carriageway` ở bốn dòng tốc độ |
| HUD lúc lái (V04-11): giới hạn tốc độ đúng ở hai bên cả 10 chỗ đổi trên tuyến đang chơi và đổi trong một nhịp hỏi khi xe chạy qua; ba cảnh báo bật tắt theo trạng thái thật; thẻ phím mờ rồi hiện lại; ghế lái không lặp táp-lô; Tab ẩn hết trừ câu báo; các phần không đè nhau, không vào vùng nhìn đường | `--drive-test hnhp_hud`, `controls`, `gamepad_parts`; `--menu-test controls` | PASS |
| Hình HUD: ghế lái và sau xe, ở 1920x1080, 1280x720, 960x540; ngày có và không có thẻ phím, đêm có hai cảnh báo; thẻ số sàn, tay cầm; HUD tắt | `tools/shoot.sh hud`, 22 ảnh, đã mở xem | Đạt: không cắt, không tràn |
| Test báo lỗi khi hỏng thật | Bỏ DLL khỏi bản Windows; để lệch version | Cả hai FAIL, thoát 1 |
| Vật lý xe trong lõi | `cargo test -p carsml-core`, số đo ở dưới | Đạt |
| Hệ thống treo và lốp (mục 18): treo, chuyển tải, đường ướt, dốc, gờ, rơi 0,5 m, lăn xuống taluy | `cargo test -p carsml-core --test suspension` | Đạt |
| Phanh gấp từ 100 km/h trong cảnh chơi: thân xe chúi, quãng phanh khớp lõi | `--drive-test brake`, Godot headless | PASS: 36,47 m, chúi nhất 2,4 độ |
| Nhìn thấy thân xe chúi khi phanh, nghiêng khi cua | `--shot <thư mục> body`, đã mở ảnh xem | Đạt |
| Hộp số tự động, số sàn, côn, chết máy, đề-pa ngang dốc, hỗ trợ (mục 19) | `cargo test -p carsml-core --test gearbox`: 28 test | Đạt |
| Lái hết đoạn cao tốc mẫu bằng số sàn, tắt hết hỗ trợ: tự nổ máy, đạp côn, lên tới số 5 | `--drive-test manual`, Godot headless | PASS: 111 s, đề một lần, không chết máy |
| Số sàn bằng phím: đề-pa đúng thì đi; nhả côn không ga thì chết máy, có câu nhắc, đồng hồ và tiếng máy theo đúng; đề lại đi tiếp | `--drive-test manual_keys` | PASS |
| Đổi hộp số và từng hỗ trợ trong Cài đặt tác động ngay lên xe, và giữ qua lần mở sau | `--drive-test manual_keys`; `--menu-test buttons`, `write` rồi `read` | PASS |
| Hình đồng hồ số sàn, câu nhắc chết máy, màn hình Cài đặt hai cột, bảng phím | `--shot <thư mục> manual`, `scripts/shoot-menus.sh`, đã mở ảnh xem | Đúng |
| `CarSim` chạy trong Godot: tăng tốc, đụng tường, lùi | Smoke test, Linux và Wine | PASS |
| Lái hết đoạn cao tốc mẫu (2.6 km) | `scripts/test.sh`: tài xế máy lái bằng `CarSim.set_input`, có xe giao thông | PASS: 111 s, cao nhất 90 km/h, không nhịp nào ra khỏi mặt đường hay hẫng bánh, không khựng (giảm tốc mạnh nhất 0.4 m/s²) |
| Đâm chéo vào hộ lan ngoài và dải phân cách | `scripts/test.sh`: 12 lần, 45-125 km/h, nhiều góc | PASS: không xuyên, không rơi, lấn sâu nhất 1.6 cm; cà nhẹ thì xe vẫn trượt đi tiếp |
| Bàn phím: ga, phanh, lái, P R N D, phanh tay | `scripts/test.sh`: gửi phím giả vào game | PASS |
| Mọi phím trong Input Map có tác dụng và có trong bảng F1 | `--drive-test controls`: gửi phím giả cho từng phím, đọc chữ trên bảng | PASS |
| Hỗ trợ sang số: chỉ giữ W là đi, dừng rồi giữ S là lùi; tắt thì theo luật cũ và có câu nhắc | `--drive-test controls` | PASS |
| Giữ hết phím lái ở 60, 100, 150 km/h, độ nhạy 1 và 2, phải 4 giây rồi trái 4 giây | `--drive-test controls`, trên bãi phẳng | PASS: đầu xe lệch hướng chạy nhiều nhất 2.3 độ, không quay đầu |
| Biển báo (V03-04, V04-07): 46 mã, 24 mã đối chiếu đủ với QCVN 41:2024/BGTVT; mọi chỗ khai biển có đủ tấm, quay về xe tới, cách mép đường ít nhất 0,5 m, đủ độ cao, người lái nhìn thấy | `cargo test -p carsml-core --test signs`; `--drive-test signs`. Ca âm: biển quay ngược, biển lấn đường | PASS; hai ca âm FAIL đúng |
| Bốn biển V05-06 (`R.420`, `R.421`, `R.306`, `P.121`): 50 mã, 35 đã đối chiếu; ba mã đầu đứng trên tuyến, `P.121` chỉ ở thư viện; `IE.474` ở bên phải cao tốc, trước lối ra | `cargo test -p carsml-core --test signs`; `--drive-test hnhp_signs`; `tools/shoot.sh signs`, đã mở ảnh xem và đặt cạnh bản màu của quy chuẩn | PASS. Ở 1080p mức Thấp, `IE.474` cách 80 m thấy biển và mũi tên nhưng chữ mờ |
| Đèn tín hiệu: dò cả chu kỳ không có hai hướng cắt nhau cùng xanh; mở lại chuyến đã lưu thì đèn đúng pha | `cargo test -p carsml-core signals`, `--test signs`; `--drive-test net_trip` | PASS |
| Tài xế máy dừng ở vạch khi đèn đỏ, đi khi xanh, qua ba lượt nút có đèn (ngã tư, ngã ba, ngã tư) | `--drive-test net_straight`, `net_left`, `net_merge`. Ca âm: tài xế không nhìn đèn | PASS: chờ đỏ khoảng 43 giây, không lần nào vượt; ca âm vượt đỏ hai lần, FAIL đúng |
| Cây ven đường không mọc trên đường khác của mạng, cả ba tuyến của `thu_nut_giao`; cảnh cao tốc mẫu không đổi | `--drive-test signs` (`no_tree_on_any_road`); so ảnh `tools/shoot.sh` trước và sau | PASS; trước khi sửa thì FAIL với 128 cây trên tuyến `di_thang` |
| Hình biển và đèn: bảng từng nhóm, ghế lái 30 m và 80 m, ba màu đèn, giá long môn, ban đêm | `tools/shoot.sh signs`, đã mở ảnh xem | Đạt: chữ biển chỉ hướng và biển cao tốc đọc được ở 30 m |
| Góc phố đô thị mẫu: cùng seed ra cùng lưới, khác seed ra dãy khác; 75 dãy ở ba khu không có hai nhà sát nhau cùng kiểu hay cùng màu tường, cửa hàng nào cũng có chữ trên biển, mọi nhà chắn được xe; số mặt lưới dưới ngưỡng | `--drive-test town`, Godot headless | PASS |
| Lái qua ngã tư mẫu ở 40 km/h; leo vỉa hè tông vào dãy nhà ở 35 km/h | `--drive-test town_drive`, Godot headless | PASS: không rơi, không lệch làn; mũi xe dừng ở mặt nhà |
| Hình ngã tư mẫu: ghế lái, dọc phố, trái, phải, dãy nhà, cột điện, vỉa hè | `tools/shoot.sh town`, đã mở ảnh xem và đặt cạnh `concept-01.png` | Đạt; khác biệt còn lại ghi ở mục hạn chế |
| Đổi camera ở 80 km/h, bấm dồn dập, vừa đổi vừa nhìn quanh | `--drive-test camera` | PASS: camera chỉ đổi chỗ ở khung hình tối hẳn, không khung nào nằm trong thân xe |
| Lái hết tuyến ở camera sau xe, có giao thông, đổi góc 20 lần (cạnh cột đèn, dưới giá long môn, sát hộ lan) | `--drive-test chase`, Godot headless | PASS: 114 s, không khung nào camera ở trong vật cản hay thân xe, mỗi khung dời nhiều nhất 1,7 cm so với xe |
| Tốc độ, số đang gài, chữ máy tắt và chết máy ở camera sau xe khớp lõi mọi khung hình, ẩn ở ghế lái | `--drive-test chase`: D1-D7, P R N D S, số sàn, chết máy | PASS |
| Đâm vào cột và cây (V04-07): cột đèn tín hiệu, đèn nhắc lại, biển tròn, biển chỉ hướng, giá long môn mới và cũ, đèn cao tốc, cây cao tốc, cây phố, cột điện, thùng rác, biển tên phố; mỗi loại một cú chính giữa, một cú lệch 0,6 m, khoảng 30 km/h | `--drive-test poles`, `poles_ct`, bỏ hộ lan để xe tới được cột. Ca âm: tắt lớp va chạm của cột | PASS: xe dừng, lấn sâu nhất 2,3 cm, bật lại nhiều nhất 12,4 km/h, cao lệch nhiều nhất 0,16 m; ca âm FAIL đúng. Riêng cột đèn cao tốc ở 90 km/h (thử tay một lần): dừng, lấn 0,4 cm |
| Chữ hoa hai dấu chồng (Ấ, Ế, Ổ, Ỗ...) trên biển không bị cắt đầu | `uv run tools/signs/draw_atlas.py --check`, nằm trong `scripts/test.sh`. Ca âm: ô chữ cao như cũ | PASS: 231 chữ; ca âm báo đúng 16 chữ bị cụt |
| Hình va chạm của cột đèn, giá long môn, biển, 1280 thân cây: đúng chỗ, mặt biển trên cao thì chỉ camera chạm; camera tránh êm khi đỗ cạnh cột và khi cột lướt qua ở 50, 100 km/h | `--drive-test chase_blocks`, bỏ hộ lan để chỉ còn cột chắn | PASS; bỏ từng phần xử lý (lớp va chạm, dò cung xoay, dò trước) thì FAIL |
| Hình camera sau xe: cạnh cột đèn, dưới giá long môn, sát hộ lan, lúc đổi góc, chữ ở 0 và 100 km/h | `--shot <thư mục> chase`, đã mở ảnh xem | Đạt |
| Camera ngoài với hộ lan, dải phân cách, xe buýt, khi đỗ sát ở 10 góc và khi đâm | `--drive-test camera` | PASS: không khung hình nào ở trong hay sau vật cản |
| Hình ở góc ngoài, lúc đổi góc, nhìn trái, phải, sau, bảng phím | `--shot <thư mục> camera`, đã mở ảnh xem | Đúng; ba gương vẫn chạy khi nhìn từ ngoài |
| Hình ở góc cabin, dọc tuyến và trong ba gương | `tools/shoot.sh`, `close`, `drive`, đã mở ảnh xem | Không còn bóng gợn sóng; gương khớp vỏ, thấy xe phía sau và hông xe mình |
| `CarSim` với hộ lan mỏng 2 cm và 30 cm, vào ở 132 km/h | Script tạm, Godot headless, cả Jolt và GodotPhysics | Không xuyên, lấn sâu nhất 1.5 mm |
| Luật chọn card: tích hợp + rời, chỉ tích hợp, hai card rời, danh sách rỗng, chỉ có bộ vẽ phần mềm | `cargo test -p carsml-core gpu`; `--gpu-test logic` trên Linux và Wine | PASS |
| Mở lại game bằng tiến trình mới: con chạy tốt, từ chối, chết, treo | `--gpu-test relaunch`, Linux và Wine | PASS: chỉ khi con chạy tốt thì tiến trình cũ mới thoát |
| Chuyển card trọn vẹn trên RTX 3060, giả vờ đang ở card tích hợp; rồi với driver không tồn tại | `--gpu-test switch`, Linux và bản Windows trong Wine có GPU | PASS: lên RTX 3060; driver hỏng thì chơi tiếp, có câu báo, lần sau không thử lại |
| FPS đúng giới hạn ở menu (30), lúc lái (theo màn hình, 30, 120, không giới hạn), mất focus (20), đang tải bản mới; chỉ `frame_limit.gd` quyết định | `--menu-test fps`, đếm khung hình theo đồng hồ thật, Linux và Wine headless | PASS |
| Cài đặt đã lưu, F11, Alt+Enter, bấm trong menu và Khôi phục mặc định không đè được `--safe-mode`; file cài đặt còn nguyên | `--menu-test safe`, Linux và Wine headless; thêm một lần có cửa sổ thật, từ Vulkan mở lại thành OpenGL (Xvfb, openbox) | PASS |
| Tự mở lại game thì giữ `--windowed`, `--update-test <địa chỉ>` và mọi tham số sau `--`, kể cả có dấu, khoảng trắng, `&` | `--gpu-test relaunch` (tiến trình con tự kiểm tham số nhận được), Linux và Wine | PASS |
| Cài đặt hiện tên card, card rời hay tích hợp, driver | `--menu-test buttons`; `scripts/shoot-menus.sh` trên RTX 3060, đã mở ảnh xem | Đúng: `NVIDIA GeForce RTX 3060 (card rời)`, `Vulkan 1.4.357` |
| Lớp F3, bảng F1 có dòng F3 | `--gpu-test shot <thư mục>` trên RTX 3060, đã mở ảnh xem | Đúng: `NVIDIA GeForce RTX 3060 (card rời)`, `Vulkan 1.4.357` |
| `--safe-mode` tự mở lại bằng OpenGL 1280x720 và vào được cảnh lái | Linux (Xvfb) và bản Windows trong Wine | PASS; trên server OpenGL chạy bằng CPU nên chưa biết tốc độ thật |
| Bản Windows ghi log của người chơi, có tên card | `scripts/test-windows.sh` | PASS |
| `CarSmlGpu` hỏi được Windows danh sách card, trùng card số 0 của driver D3D12 trong Godot | Smoke test của bản Windows trong Wine có GPU | PASS; mới thử với danh sách một card |
| Menu chính, tạm dừng, cài đặt: bấm từng nút và thanh trượt, Esc, dừng thật | `scripts/test.sh` (`--menu-test buttons`), chuột giả trong Godot headless; lặp lại dưới Wine | PASS |
| Cài đặt giữ qua lần mở sau, tác động thật lên RenderingServer, AudioServer, Viewport | `--menu-test write` rồi `read` ở tiến trình khác, Linux và Wine (thư mục có dấu và khoảng trắng) | PASS |
| File cài đặt hỏng hoặc sai kiểu thì về mặc định | `--menu-test broken`, Linux và Wine | PASS |
| Chữ và nút nằm trọn trong cửa sổ | `--menu-test layout`: sáu cỡ, có 1280x720, 1920x1080, 2560x1440 | PASS |
| Hình của mọi menu ở ba cỡ cửa sổ, cabin ở ba mức đồ họa, toàn màn hình | `scripts/shoot-menus.sh` trên Xvfb có openbox, đã mở ảnh xem | Đạt |
| Tự cập nhật trọn vòng: 0.1.0 thấy 99.0.0, tải, kiểm checksum, thay file, mở lại đúng bản mới | `scripts/test-update.sh`, bản Windows bằng Wine headless, máy chủ giả, thư mục có dấu, ngoặc và `&` | PASS; cài đặt và file người chơi còn nguyên |
| Cập nhật lỗi: checksum sai, ZIP có `../`, hết đĩa (tmpfs nhỏ), JSON hỏng, không có mạng | `scripts/test-update.sh`, Wine | PASS: báo lỗi hoặc im lặng, bản cũ còn nguyên |
| Đang thay file mà lỗi thì trả lại bản cũ | `scripts/test-update.sh`: chạy `apply.cmd` với gói thiếu một file | PASS |
| Đứt mạng giữa chừng, hủy, máy chủ đứng, bản mới thấp hơn, địa chỉ ngoài danh sách | `--menu-test update`, Godot headless trên Linux | PASS |
| Bảng đồng hồ khớp lõi: kim, số tốc độ, vòng tua, số đang gài, xăng, quãng đường | `scripts/test.sh` (`gauge_test`): 0, 60, 100 km/h, phanh, lùi, N, P; so mọi khung hình với `CarSim.get_state()` | PASS: kim lệch 0, chữ số tốc độ lệch nhất 0.6 km/h, xăng lệch 0 |
| Kim và số vẽ ra đúng, đọc được từ ghế lái ở 1080p | `tools/shoot.sh gauges`, mở ảnh so với số in ra | Khớp ở 0, 60, 100 km/h và lúc lùi |
| Vô lăng quay đúng chiều và tỉ lệ | Ảnh `lai_phai` của `tools/shoot.sh gauges` | Lái phải thì quay theo chiều kim đồng hồ, vô lăng 136° khi bánh 8.4° |
| Tiếng xe trong cảnh chơi | `gauge_test`, driver Dummy | PASS: máy nổ khi vào cảnh, không khung nào câm |
| Mô-đun tiếng xe `game/audio/car_audio.gd` | `scripts/test.sh`, driver âm thanh Dummy | PASS |
| Tiếng máy, lốp, gió khi nổ máy, tăng tốc, phanh gấp, trượt | `tools/record_car_audio.sh`: `CarSim` thật chạy 37 giây, thu ra WAV rồi đo bằng script | PASS, xem dưới |
| Tiếng vào số, nghiến số, máy chết, đề máy: phát đúng khung hình của sự kiện trong lõi, đúng số lần; hộp số tự đổi số ở D, đặt lại xe, đổi hộp số thì im | `--drive-test shifter`, bằng phím giả | PASS |
| Cần số trong cabin đi theo rãnh tới đúng ô ở mọi số: R, mo, 1-6 và P R N D S M | `--drive-test shifter`; `tools/shoot.sh shifter`, đã mở ảnh xem | PASS; ảnh đúng ô |
| Đề-pa lên dốc bằng số sàn trong cảnh chơi, nhả phanh 1,2 giây rồi mới nhả côn | `--drive-test hill` | PASS. Dốc 10 % dựng riêng: không hỗ trợ tụt 79 cm, có hỗ trợ 0 cm. Chỗ dốc nhất của tuyến mẫu (1,36 %): tụt 1,1 cm, có hỗ trợ cũng vậy |
| Bản thu có tiếng vào số, rít số, chết máy, đề lại | `tools/record_car_audio.sh gearbox`: `CarSim` thật chạy 20 giây | PASS, xem dưới |
| Luật đèn, xi nhan, còi, gạt mưa trong lõi | `cargo test -p carsml-core lights` | 10 test đạt |
| Bật từng đèn: đúng nguồn sáng, đúng vật liệu trên xe, đúng đèn báo trên bảng đồng hồ, và chỉ những thứ đó | `--drive-test lights`: 12 trường hợp, đọc `dashboard.reading()` và lưới của xe | PASS |
| Xi nhan 1,5 Hz, đèn báo cùng nhịp đèn ngoài, mỗi lần đổi một tiếng; tự trả sau khi cua hai bên, chuyển làn nhẹ thì không trả | `--drive-test lights` | PASS |
| Hai cần gạt quét hết tầm rồi về chỗ | `--drive-test lights`: quét 79 và 76 độ | PASS |
| Người lái thấy hai cần gạt quét qua kính | `--drive-test lights`: dò tia từ mắt tới lưới cần ở giữa hành trình, cố tình ẩn cần thì FAIL; ảnh `ngay_gat_mua_cabin` | PASS (cần `game/models/`, clone mới thì bỏ qua) |
| Cần xi nhan và cần gạt mưa trên trục lái quay đúng góc, đúng chiều | `--drive-test lights`: 7,4 độ mỗi bên, 3,4 độ mỗi nấc | PASS (cần `game/models/`) |
| Đèn chiếu lên mặt đường và hộ lan khi trời tối, pha xa hơn cốt; ban ngày đèn vẫn trông sáng; đèn phanh, lùi, xi nhan | `tools/shoot.sh lights`, đã mở ảnh xem | Đạt. Trời tối chỉ có trong dev |
| Chỉnh ghế, gương: đúng chiều, đúng lượng, mắt không ra khỏi khoảng trống của cabin; mỗi khung vẫn vẽ một gương | `--drive-test camera` | PASS |
| Màn hình chỉnh ghế và gương: từng nút, phím mũi tên, F4, về mặc định, đóng thì lái tiếp ở góc cũ | `--menu-test buttons` | PASS |
| Ghế và gương giữ qua lần mở sau, riêng từng xe; file hỏng thì về mặc định | `--menu-test write` rồi `read`; `--menu-test broken` | PASS |
| Hình ở ba tư thế ghế, ba gương trước và sau khi chỉnh | `tools/shoot.sh seat`, đã mở ảnh xem | Đạt |
| Lái hết đoạn cao tốc mẫu chỉ bằng sự kiện tay cầm giả (cần, cò analog), có đoạn phanh xuống 40 km/h, đổi camera, xi nhan | `--drive-test gamepad`, Godot headless | PASS: 119 s, không nhịp nào ra khỏi mặt đường, không phím nào được nhấn |
| Vùng chết, đường cong, hết cần ở 100 km/h, rút và cắm lại, số sàn bằng LB, rung khi ABS, đụng và cà hộ lan, dòng phím ở HUD theo hộp số | `--drive-test gamepad_parts` | PASS: đầu xe lệch nhiều nhất 1,7 độ. Rung mới kiểm lệnh gửi tới Godot |
| Mọi nút tay cầm mặc định có tác dụng; mọi hành động có dòng trong màn hình Điều khiển | `--drive-test controls` | PASS |
| Vô lăng, bàn đạp rời, cần chữ H **giả lập** (V06-04): lái hết đoạn cao tốc mẫu bằng xe số sàn không hỗ trợ, tự đề-pa, gạt cần H lên tới số 5 | `--drive-test wheel`, Godot headless | PASS: 110 s, không ra khỏi mặt đường, không nghiến số, không chết máy |
| Cân chỉnh vô lăng giả lập: tự nhận trục, chiều, trục đảo, trục nghỉ ở -1; bỏ dở không lưu gì; file hỏng bỏ từng phần; góc trong cabin lệch dưới 0,5 độ ở bảy góc từ -450 tới 450 độ; chưa đạp côn thì nghiến số một lần và có câu nhắc; rút giữa chừng thì lái tiếp bằng phím; hai vô lăng cùng tên và GUID giữ cân chỉnh riêng | `--drive-test wheel_parts`; phần menu: `--menu-test controls`, `layout` | PASS |
| Gán lại phím: từng ô, trùng phím thì hỏi, đổi chỗ, hủy, về mặc định, F11 bị từ chối, lái bằng phím mới, file hỏng bỏ từng dòng; đi menu bằng tay cầm giả; rút tay cầm thì dừng | `--menu-test controls`; giữ qua lần mở sau: `write` rồi `read` | PASS |
| Hình màn hình Điều khiển ở ba cỡ cửa sổ, lúc chờ phím và lúc hỏi đổi chỗ | `scripts/shoot-menus.sh`, đã mở ảnh xem | Đạt |
| Bộ cài (V09-03): cài lặng vào thư mục có dấu cách và chữ Việt, đủ file, giống ZIP từng byte, game chạy được từ bản đã cài; cài đè bản cũ giữ dữ liệu; từ chối thư mục lạ, game đang chạy, thiếu chỗ, bản cũ hơn | `scripts/test-installer.sh`, Wine 10 | PASS |
| Bộ gỡ: hết file của game, hết khóa registry và lối tắt; file riêng của người chơi trong thư mục game còn nguyên; giữ hoặc xóa chuyến đi và cài đặt theo lựa chọn | `scripts/test-installer.sh`, Wine 10 | PASS |
| Bản cài bằng bộ cài tự cập nhật rồi gỡ vẫn sạch, kể cả file mà bản mới đã bỏ; mục Apps đổi version | `scripts/test-update.sh`, ca `installed` | PASS |
| Bản 0.1.0, 0.2.0, 0.3.0 **đã phát hành** (ZIP tải từ GitHub) đọc được `SHA256SUMS` có thêm dòng của bộ cài và cập nhật được | `scripts/test-update.sh --released` | PASS cả ba |
| Các trang của bộ cài và bộ gỡ bằng tiếng Việt, đủ dấu, không tràn | Bấm qua từng trang bằng Wine trên Xvfb, đã mở ảnh xem | Đạt |
| File cài đặt, phím, vô lăng, ghế, chuyến đi bị cụt, rác, rỗng, sai checksum, version lạ: game vẫn tới menu và lái được, nói file nào hỏng và đã làm gì, giữ file hỏng dưới tên khác; file lành thì không báo | `--menu-test damaged` | PASS |
| Hình câu báo file hỏng ở menu chính | `scripts/shoot-menus.sh`, đã mở ảnh xem | Đạt |
| Sập signal 11 của luồng trộn âm thanh (V02-09) | Giữ riêng luồng trộn 25 ms ở chỗ chép bảng bus, `manual_keys` và `route` | Trước: sập 3/3, backtrace trùng log cũ. Sau: 0 lần trong 4 lần chạy, 67 lần giữ ở `route` |
| Nhiều luồng phụ cùng dựng lưới phố không làm hỏng bộ nhớ (V04-10) | Bài `kit-threads`, chạy với `kit.gd` cũ rồi mới | Mã cũ: sập signal 11 ở `_indices`. Mã mới: PASS, 1.200 lượt không bảng nào sai |
| Mở và rời cảnh lái 200 lượt liền, lượt nào cũng rời lúc luồng phụ đang dựng (V04-10) | `scripts/test-open-leave.sh 200 1`, Godot headless, 2026-12-25, tải máy 18 tới 45 | PASS: không sập, log không có ERROR hay WARNING, 8 phút 23 giây |
| Lần chạy đầu của phép tính không kiểu ở luồng phụ không làm game sập (V04-13) | Bài `first-run-threads`, chạy với cây mã cũ rồi mới, 2026-12-26 | Mã cũ: sập signal 11 cả 20 lần. Mã mới: PASS 5/5 |
| Không còn phép tính tự ghi lại nào chạy ở luồng phụ (V04-13) | Bản Godot 4.8 vá để in ra các phép tính ấy, dựng hết cảnh của năm mạng đường | Mã cũ: 282 phép tính. Mã mới: 0. Lưới, vị trí, hình va chạm trùng mã cũ |
| `menu-routes` 100 lượt liền, rồi mở và rời cảnh lái 200 lượt liền (V04-13) | `scripts/test.sh --only menu-routes` lặp 100 lần; `scripts/test-open-leave.sh 200 1`, Godot headless, một tiến trình một lúc, 2026-12-26, tải máy 8 tới 90 | PASS: không sập, log không có ERROR hay WARNING, 16 phút 48 giây và 7 phút 22 giây |
| Thoát game không rò tài nguyên, Jolt không báo đầy chỗ | `scripts/build-all.sh` rà mọi log, có dòng ERROR, WARNING lạ thì FAIL | PASS lúc tải máy trên 80: dòng rò 34 -> 0, Jolt 0. 34 cảnh báo còn lại đều do ca âm, có `[MONG ĐỢI]` |
| Thu âm không phụ thuộc tải máy | `tools/record_car_audio.sh`, cả `gearbox`, 5 lần liền lúc máy bận | PASS 10/10 ở tải 32-74; bản thu trùng từng byte với lúc máy rảnh |
| `tools/shoot.sh`, `scripts/shoot-menus.sh`, `tools/record_car_audio.sh` báo lỗi khi thiếu kết quả, bị cắt, có lỗi script | `scripts/test-shoot.sh`, Godot giả; `tools/shoot.sh` thật 5 lần liền lúc máy bận | PASS; `body` 5/5 lần đủ ảnh ở tải 40-93, lần lâu nhất 162 giây kể cả chờ khóa GPU; cả 11 chế độ đủ ảnh |
| Lớp F3 và câu báo không che logo, nút của menu chính | `--menu-test layout` ở sáu cỡ cửa sổ; ảnh `menu_chinh_f3` ở ba cỡ, đã mở xem | PASS |
| Đọc và kiểm dữ liệu đường: mỗi loại lỗi (đoạn hở, làn không nối, bán kính nhỏ, dốc lớn, chồng lấn, gãy góc, tuyến không đi được) nêu đúng dòng và tên | `cargo test -p carsml-core --test road_errors` | 10 test đạt |
| Đồ thị làn, định vị (mọi làn, trong nút giao), tìm đường ngắn nhất kể cả khi đi nhầm; tim đường cao tốc mẫu trùng bản cũ | `cargo test -p carsml-core --test road_network` | 10 test đạt; lệch dưới 2 mm |
| Mặt đường không khe, không chồng; vạch nằm trên mặt đường; chỉ sửa chữ trong file dữ liệu (bán kính, thêm làn, dời nút giao) là lưới và đồ thị làn đổi | `cargo test -p carsml-core --test road_mesh` | 7 test đạt |
| Mạng thử: rẽ phải, rẽ trái, đi thẳng ở ngã tư và ngã ba, nhập cao tốc, ra ở lối ra | `--drive-test net_merge`, `net_straight`, `net_left`, Godot headless | PASS: 152, 114, 138 s; luôn đủ bốn bánh chạm đường, lệch mặt đường dưới 1 cm |
| Mặt va chạm dọc mọi làn, mọi đường rẽ | `--drive-test net_seams`: 518 nghìn tia dò | PASS: không chỗ hở, không gờ |
| Màn hình xem mạng đường, hiện lỗi dữ liệu | `--drive-test net_view`; `tools/shoot.sh roads`, đã mở ảnh xem | PASS |
| Cao tốc mẫu dựng từ dữ liệu mới giống bản cũ | `tools/shoot.sh`, `drive` trước và sau, đã mở ảnh so | Số lệnh vẽ ở năm góc bằng nhau: 556, 578, 354, 414, 640 |
| Tuyến Hà Nội - Hải Phòng, chặng 1 (V03-03): tài xế máy lái từ ô đỗ tới bãi cuối, theo đèn ở 5 nút có đèn, dừng ở vạch của ngã ba không đèn | `--drive-test hnhp_drive`, Godot headless | PASS: 6774 m trong 389 s mô phỏng, đứng chờ đèn đỏ 12 s, không lần nào qua vạch khi đỏ, cao nhất 100 km/h, đủ bốn bánh chạm đường, lệch làn nhiều nhất 0,54 m, vượt giới hạn nhiều nhất 2,8 km/h (lúc giảm tốc ở lối ra) |
| Cảnh dọc tuyến: hai nhà cạnh nhau không giống nhau, không vật nào trong lòng đường, không gì che vạch dừng và chỗ đèn, chỗ biển còn trống, ánh sáng đổi dần khi ra khỏi phố | `--drive-test hnhp_scene` | PASS: mọi làn và đường rẽ, 38 dãy phố, 1572 nhà |
| Biển và đèn trên tuyến đang chơi, dựng cùng phố, cây và ngoại thành: đủ tấm, quay về xe tới, người lái nhìn thấy, kể cả biển tốc độ tự sinh; đứng ở vạch thấy đèn; không cây nào trên đường cắt ngang | `--drive-test hnhp_signs` | PASS: 40 tấm, 18 cụm đèn, không còn chỗ trống (V04-07). Trước khi dời cột điện, 5 nút đều có đèn bị cột che và bài này FAIL |
| Mặt va chạm của cả mạng tuyến mới | `--drive-test hnhp_seams`: 1,0 triệu tia dò | PASS: không chỗ hở, không gờ |
| Lưu ở giữa phố, trong bãi đỗ, trên cao tốc của tuyến mới rồi mở lại | `--drive-test hnhp_trip` | PASS: đúng chỗ, đúng tốc độ, đúng pha đèn, lái tiếp được |
| Chuyến lưu ở cao tốc mẫu vẫn tiếp tục được khi game đã mở tuyến mới; "Chuyến mới" thì về tuyến mới | `--menu-test trip_roads` | PASS |
| Rẽ phải nhầm ở ngã tư thứ hai trong phố, GPS tính lại một lần rồi dẫn tới đích | `--drive-test hnhp_guide` | PASS. Thời gian tính lại ở luồng phụ: 4,4 ms lúc lái; từ 58 chỗ khắp mạng 7 km thì giữa 0,4 ms, lâu nhất 5,2 ms (lúc máy bận từng đo 28 ms). Luồng chính bận 0,23 ms. Tới đích sau 382 giây ở cả mười lượt liền, có người đi bộ; đổi seed thì chặng tới chỗ rẽ sai mất 158 đến 383 giây tùy hàng chờ đèn, hạn 600 |
| Hình dọc tuyến: 20 chỗ, mỗi chỗ một ảnh ghế lái và một ảnh trên cao | `tools/shoot.sh route`, đã mở từng ảnh xem | Đạt; chỗ còn yếu ghi ở mục hạn chế |
| Dọn thư mục build ở worktree đã gộp (V02-10) | `scripts/test-clean-worktrees.sh` trên repo git tạm; `scripts/clean-worktrees.sh` (chỉ liệt kê) trên repo thật | PASS 17 ca. `--apply` chưa chạy trên repo thật |
| Chỉ đường trong lõi (V03-05) | `cargo test -p carsml-core --test road_guidance` | PASS: chỉ dẫn, đếm ngược tới 0 trên mọi tuyến, rẽ sai, lỡ lối ra, ngõ cụt, ngược chiều; mọi làn mỗi 20 m của hai mạng thử đều ra đường không quay đầu hoặc báo không có |
| Tài xế máy cố tình đi sai rồi theo GPS tới đích (V03-05) | `--drive-test guide_wrong_turn`, `guide_missed_exit`, `guide_right`, `guide_no_way` | PASS: hai ca sai đều tính lại đúng một lần và tới Phố Đích; đi đúng thì không tính lại lần nào |
| Chọn tuyến, đổi mạng, tiếp tục chuyến ở mạng khác mạng mặc định (V03-05) | `--menu-test routes`, `trip`, `trip_back` | PASS: đúng tuyến, đúng đường đã tính lại, đúng lý trình; mọi nút đều có tác dụng |
| Năm bài ở sân tập (V06-01): mỗi bài lái sai thì trượt đúng lý do, tập lại về chỗ đầu mà cảnh không dựng lại, lái đúng thì đạt | `--drive-test lessons`, xe thật và tài xế máy; lõi: `cargo test -p carsml-core --test lesson` | PASS: đỗ dọc 30,5 giây, đỗ ngang 26,3, côn 35,8, dốc 33,1, quay đầu 42,9 |
| Menu Học lái: vào ra danh sách, kết quả lưu lại, tập lại, bài kế, về danh sách, tạm dừng, phím thật lái được, chuyến đang lưu còn nguyên | `--menu-test lessons`, `buttons`, `layout` | PASS |
| Hình sân tập, từng bài, danh sách, màn đạt và trượt ở ba cỡ cửa sổ | `tools/shoot.sh lessons`, `scripts/shoot-menus.sh`, đã mở ảnh xem | Đạt |
| Chi phí màn hình GPS (V03-05) | Cùng cảnh, cùng đoạn đường, 1080p, xen kẽ bản cũ và mới ba lượt 8 giây, tải máy 40-49 | Script mỗi khung hình 0,010 lên 0,032 ms (trung bình), cỡ 11 lần vẽ mỗi giây; CPU luồng chính 14,7 và 14,9 ms, chênh nhỏ hơn dao động giữa các lượt. Thời gian GPU của khung nhìn này chưa đo được (Godot trả 0) |

Lần thử clone mới dùng lại cache cargo, toolchain, export template và image đã có trên server; máy chưa có các thứ đó sẽ lâu hơn.

### Số đo của sedan D (mô phỏng)

| Số đo | v0.1 | Từ V02-06 | Bảng thông số xe tham chiếu |
|---|---|---|---|
| 0-50 km/h | 2,95 s | 2,83 s | không có |
| 0-100 km/h | 7,00 s | 7,02 s | 6,8 s |
| Tốc độ tối đa | khoảng 267 km/h | 229 km/h, máy tự giảm ga ở 230; không giới hạn thì 242 | 230 km/h |
| Phanh 100-0 km/h, gồm độ trễ chân phanh | 38,5 m | 36,5 m | 35 m |
| Phanh 50-0 km/h | chưa đo | 10,3 m | không có |
| Phanh 100-0 km/h đường ướt (độ bám 0,7) | chưa có | 50,2 m | không có |
| Đường kính quay đầu giữa hai lề | 11,65 m | 11,65 m | 11,4-11,8 m |
| Thả trôi 100-50 km/h ở N / ở D | 1575 / 975 m | 1355 / 876 m | không có |
| Chúi khi phanh gấp / nghiêng khi cua | không có | 2,0 độ / 4,3 độ mỗi g | không có |
| Gia tốc ngang lớn nhất | 7,8 m/s² | 9,1 m/s² | không có |
| Dốc lớn nhất đề-pa lên được / tốc độ trên dốc 6 % | chưa đo | 40 % / 200 km/h | không có |
| Thả lái 10 s ở 100 km/h, đường phẳng | chưa đo | lệch 0 m | không có |
| Tự bò ở D / R | 6,4 km/h / chưa đo | 5,9 / 7,6 km/h | không có |
| Tiêu hao ở 90 km/h đều | 5,8 l/100 km | 6,6 l/100 km | không có số cùng điều kiện |
| Kịch bản 35 s ở 30 so với 60, 120, 144 FPS và FPS thất thường | lệch 0 | lệch 0 (ngưỡng 1e-6 m, rad, m/s) | |

Bản số sàn (cùng xe, hộp số khác): 0-100 km/h 8,6 s với cách sang số của test; nhả ga ở 60 km/h chậm lại 0,31 / 0,50 / 0,76 m/s² ở số 5 / 3 / 2; đề-pa đúng
giật 2,1 m/s², nhả côn đột ngột giật 4,6 m/s² rồi chết máy; dốc 10 % nhả phanh 2 giây tụt 1,25 m, có hỗ trợ thì không tụt.

### Số đo tiếng xe (bản thu, chưa ai nghe bằng tai)

| Phép đo | Kết quả |
|---|---|
| Đỉnh của bản trộn | -6.1 dBFS, không vỡ tiếng |
| Tần số nổ đo được so với vòng tua / 30 | 245/247 cửa sổ lệch dưới 5%, từ 23 đến 214 Hz |
| Máy không tải / hết ga | -34.4 / -23.9 dBFS |
| Giọng rít nhô hơn nền: lăn bình thường / phanh gấp có ABS / bánh khóa | 8.7 / 20.8 / 26.0 dB (trung vị) |
| Gió ở 10-30 / 50-70 / trên 90 km/h | -49.4 / -39.5 / -30.4 dBFS |

Đạp ga từ đứng yên không còn rít: khi đạp ga, `CarAudio` bỏ qua mức trượt mà kiểm soát lực kéo cho phép (0.4 m/s + 9% tốc độ, lúc lăn bánh thì rộng hơn).
Phanh gấp và trượt ngang giữ ngưỡng cũ.

Tiếng hộp số, mức trong dải tần của từng tiếng ở bản trộn cuối, ngay trước và trong lúc phát, máy nổ không tải:

| Tiếng | Dải | Trước -> sau |
|---|---|---|
| Vào số sàn / về mo | 900-4000 Hz | -55,4 -> -37,7 / -55,6 -> -39,5 dBFS |
| Cần số tự động | 1200-5000 Hz | -58,8 -> -39,9 dBFS |
| Rít số | 1500-5000 Hz | -61,3 -> -29,7 dBFS |
| Máy chết | 40-160 Hz | -36,1 -> -21,7 dBFS |
| Đề máy | 250-2000 Hz | -97,4 -> -30,8 dBFS |

### FPS trong cabin (V01-04)

**Mốc 60 FPS: đạt**, tính bằng `scripts/benchmark.sh 3 --small-window` (vẽ đủ 1920x1080, thu vào cửa sổ nhỏ để bỏ khâu chép hình của Xvfb; quyết định và lý do ở
DECISIONS.md). Đo ngày 2026-12-24 trên main 5e32f2f, RTX 3060, tải server lên 55:

| Cách đo | Trung bình ba lần | 1 % thấp |
|---|---|---|
| `--small-window` (tính mốc) | 83,6 / 78,7 / 88,5 | 35,5 / 44,3 / 70,7 |
| Cửa sổ Xvfb 1080p, cùng lúc | 53,5 / 32,8 / 31,9 | không ghi lại |

Các bảng dưới đây là số cũ, đo qua cửa sổ Xvfb 1080p trừ khi ghi khác.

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

Vòng 2 (giảm CPU, đã gộp đèn và ghế của v0.2), cùng cách đo, đèn tắt trừ khi ghi khác. **Chưa đạt** mục tiêu ba lần liền từ 70 FPS và 1% thấp từ 45:

| Loạt | Trung bình | 1% thấp | Tải CPU lúc đo |
|---|---|---|---|
| 17:43 | 48.4 / 39.6 / 47.3 | 23.2 / 21.5 / 20.4 | 19-47 |
| 17:46, đèn cốt | 36.8 / 31.4 / 50.4 | 21.4 / 17.0 / 26.3 | 34-53 |
| 18:07 | 49.1 / 48.9 / 52.7 | 25.3 / 24.2 / 33.3 | 17-30 |
| 18:17 | 57.2 / 64.0 / 47.2 | 21.0 / 32.7 / 18.6 | 14-31 |

Đo xen kẽ trước/sau, `benchmark.sh` không cho thấy FPS tăng: mỗi khung bị chặn bởi GPU (7.1 ms và một gương) cộng khâu chép hình qua Xvfb, phần CPU tiết kiệm nằm
khuất trong lúc chờ. CPU thuần thì giảm rõ: 5.4 xuống 3.4 ms mỗi khung ở tải 26-34; lệnh vẽ 877 xuống khoảng 610. Với `--small-window` (vẫn vẽ 1080p, gần
như bỏ khâu chép hình) ba cặp cho 74.5 / 75.2 / 87.1 trước và 53.2 / 87.0 / 92.0 sau, dao động theo tải nên chưa kết luận được mức tăng; đèn cốt 68.5 và 75.0.

Số của vòng 1: mỗi khung hình: 3.32 triệu tam giác, khoảng 820 lượt vẽ, một gương được vẽ lại, giống nhau ở mọi lần. GPU mất 7.0-8.2 ms cho camera chính, 0.5-0.7 ms cho
một gương. Trước V01-04, góc cabin đứng yên đo được 30.8 FPS với 31.9 triệu tam giác. Các số này gồm 5-6.5 ms mỗi khung do server không có màn hình (xem
DECISIONS.md).

Có xe do máy lái (V04-01), 2026-12-25, `scripts/benchmark.sh 3 --small-window --whole-route --quality high`, RTX 3060:

| Bản | FPS trung bình ba lần | 1% thấp | Khung dài nhất (ms) |
|---|---|---|---|
| Trước (vài xe chỉ trên cao tốc) | 90,1 / 93,2 / 89,6 | 50,2 / 70,9 / 48,5 | 37,7 / 20,5 / 31,3 |
| Sau (90 xe khắp mạng) | 83,7 / 87,7 / 88,2 | 30,4 / 65,5 / 67,2 | 116,8 / 22,6 / 20,9 |

Lần đầu của loạt sau bắt đầu lúc tải CPU 31 trên 32 luồng, nên có 29 khung dài hơn 50 ms trong 300 m đầu; hai lần sau tải dưới 3 thì không khung nào quá 33 ms. Hai loạt không cùng
chuyến lái: tài xế máy giờ dừng đèn đỏ và bám xe trước nên ở trong phố lâu hơn. Phần giao thông tốn 0,2 ms mỗi khung hình ở luồng chính.

Đèn xe do máy lái (V04-06), cùng lệnh, cùng máy, 2026-12-25, tải CPU 3-8 trừ chỗ ghi riêng:

| Bản | FPS trung bình | 1% thấp |
|---|---|---|
| Trước, ban ngày | 80,1 (lúc máy đang biên dịch, tải 12) / 88,8 / 89,2 | 40,2 / 64,2 / 67,7 |
| Sau, ban ngày | 86,7 / 86,5 / 86,8 | 45,9 / 59,4 / 56,6 |
| Một cặp đo liền nhau, trước rồi sau | 86,7 rồi 85,4 | 58,4 rồi 59,8 |
| Sau, `--night --low-beam` | 79,2 | 53,0 |

Đèn làm chậm khoảng 1-3 FPS ban ngày; số lệnh vẽ nhiều nhất không tăng (2034 trước, 2026 sau), ban đêm 2530. 1% thấp dao động theo tải
máy, cặp đo liền nhau không thấy giảm. Số nguồn sáng rọi đường, đo ở phố lúc đêm (`--at pho --night --low-beam`, hai lần mỗi mức): 1 nguồn 71,6 / 70,8 FPS, GPU 8,8 ms; 4 nguồn
71,7 / 70,5, 9,0 ms; 8 nguồn 71,6 / 71,6, 9,0 ms.

Có xe máy (V04-02: 90 ô tô và 130 xe máy, trước là 90 ô tô), cùng lệnh, cùng máy, 2026-12-25; ba cặp đo xen kẽ trước rồi sau vì máy chủ lúc bận lúc rảnh:

| Cặp | Trước: trung bình, 1% thấp | Sau: trung bình, 1% thấp | Khung trên 33 ms, trước và sau | Tải CPU: đầu, giữa, cuối cặp |
|---|---|---|---|---|
| 1 | 75,5, 43,0 | 76,7, 29,1 | 11 và 182 | 17, 9, 2 |
| 2 | 88,5, 66,6 | 76,4, 45,8 | 0 và 1 | 2, 2, 10 |
| 3 | 78,2, 38,1 | 74,7, 33,2 | 8 và 65 | 10, 39, 5 |

**Mức Cao vẫn trên 60 FPS trung bình ở cả ba lần.** Lúc máy rảnh, đo riêng ở phố (`--at pho`, ba cặp, tải 2-9): 82,8 / 82,0 / 82,1 trước, 73,3 / 74,0 / 75,6 sau, tức xe máy lấy khoảng 8 FPS. Cả tuyến thì chênh
nhiều hơn một phần vì tài xế máy ở trong phố lâu hơn (khoảng 475 giây so với 333 tới 390). Các đợt khung trên 33 ms nằm ở chỗ khác nhau mỗi lần, và mọi phần của khung cùng chậm, nên coi là do máy bận; chưa đo được loạt
nào lúc máy rảnh suốt. Lệnh vẽ nhiều nhất 2026 lên 2130; phần giao thông ở luồng chính 0,24 lên khoảng 0,7 ms.

Có người đi bộ (V04-03: 90 ô tô, 130 xe máy, 150 người), 2026-12-25, mức Cao, `--small-window`, **card RTX 3090** (các bảng trên đo ở RTX 3060, không so thẳng được). Ba cặp đo xen kẽ trong cùng một loạt; "không người" là cùng bản, tắt người:

| Lệnh | Có người: trung bình (1% thấp) | Không người: trung bình (1% thấp) | Tải CPU |
|---|---|---|---|
| `--at pho` | 112,7 (78,0) / 119,3 (73,7) / 116,5 (84,1) | 124,5 (91,7) / 121,8 (86,6) / 132,5 (98,9) | 2-4 |
| `--whole-route` | 128,9 (78,4) / 101,6 (49,3) / 112,5 (57,8) | 137,9 (84,5) / 125,4 (62,5) / 132,9 (82,9) | 1-4; lượt 2 có người 7-9, lượt 3 có người 9 rồi 2 |

**Mức Cao vẫn trên 60 FPS trung bình ở mọi lượt.** Người lấy khoảng 0,7 ms mỗi khung ở phố. Khung trên 33 ms: 0 / 4 / 2 khi có người, 0 / 1 / 0 khi không. Chưa đo lại trên RTX 3060.

Từng mức mật độ (V04-04), 2026-12-26, bản có V04-09 và người đi bộ, **card RTX 3090** (driver 620.73.04), `scripts/benchmark.sh 1 --small-window --whole-route --quality <mức> --density <mức>`: 1080p, ba gương bật,
tài xế máy lái **hết tuyến**, ba lượt mỗi mức, xen kẽ theo vòng, mỗi lúc một tiến trình. Không so thẳng được với các bảng RTX 3060. Thời gian giao thông là ms trung bình mỗi khung ở luồng chính, số giữa của ba lượt:

| Mức | FPS trung bình | 1% thấp | Khung dài nhất (ms) | Khung trên 33 ms | Quãng 500 m chậm nhất (FPS) | Xe trên mạng, vẽ nhiều nhất | Lõi, đặt hình (ms) | Tải máy trước/sau từng lượt |
|---|---|---|---|---|---|---|---|---|
| Cao, Vắng | 160,6 / 160,4 / 103,9 / 160,4 | 104,0 / 105,3 / 47,2 / 105,2 | 16,1 / 16,3 / 56,0 / 15,7 | 0 / 0 / 5 / 0 | 132,3 / 131,4 / 64,3 / 131,9 | 64, 48 | 0,18, 0,17 | 1/2 ; 2/1 ; 1/44 ; 1/1 |
| Cao, Thưa | 145,5 / 144,5 / 143,7 | 90,8 / 91,5 / 87,9 | 15,9 / 16,5 / 17,8 | 0 / 0 / 0 | 117,1 / 116,9 / 116,2 | 164, 106 | 0,27, 0,26 | 2/1 ; 1/2 ; 1/1 |
| Cao, Bình thường | 132,6 / 129,6 / 106,7 | 75,9 / 73,0 / 51,7 | 19,3 / 18,3 / 32,7 | 0 / 0 / 0 | 98,1 / 94,3 / 71,6 | 328, 237 | 0,35, 0,39 | 1/1 ; 1/1 ; 2/3 |
| Cao, Đông | 100,2 / 98,4 / 85,4 | 55,1 / 54,1 / 26,3 | 22,0 / 23,0 / 58,6 | 0 / 0 / 362 | 72,2 / 70,0 / 59,3 | 504, 370 | 0,51, 0,62 | 1/2 ; 1/2 ; 3/3 |
| Cao, Giờ cao điểm | 85,6 / 80,5 / 81,6 | 48,6 / 38,1 / 45,8 | 27,4 / 35,5 / 27,9 | 0 / 6 / 0 | 63,6 / 59,0 / 60,5 | 693, 540 | 0,68, 0,91 | 1/2 ; 3/2 ; 1/1 |
| Cao, Ùn tắc | 69,4 / 67,3 / 70,4 | 37,4 / 34,5 / 37,9 | 32,9 / 40,5 / 39,2 | 0 / 7 / 3 | 51,4 / 46,5 / 50,3 | 998, 715 | 0,92, 1,23 | 2/3 ; 2/1 ; 1/1 |
| Vừa, Đông | 111,4 / 109,5 / 100,5 | 58,7 / 57,4 / 47,0 | 25,3 / 23,2 / 32,9 | 0 / 0 / 0 | 78,2 / 76,7 / 73,0 | 504, 182 | 0,53, 0,5 | 2/1 ; 1/2 ; 43/2 |
| Thấp, Đông | 142,9 / 135,7 / 132,9 | 69,9 / 62,9 / 61,4 | 18,4 / 22,7 / 20,1 | 0 / 0 / 0 | 91,9 / 87,3 / 86,4 | 504, 161 | 0,49, 0,38 | 1/1 ; 2/2 ; 2/3 |

**Mọi mức đều từ 60 FPS trung bình trở lên ở mọi lượt**, kể cả Ùn tắc; mức Cao ở Bình thường đạt mốc 60. Riêng quãng phố thì có lúc dưới 60: Ùn tắc 46-51, Giờ cao điểm 59-64, Đông 59 ở một lượt. 1% thấp ở mức Cao dưới 60 từ Đông trở lên ở mọi lượt, và ở lượt 3 của Vắng, Bình thường.
Vòng 3 chậm hơn hai vòng đầu ở năm mức. Tải máy lên 44 ngay sau lượt 3 của Vắng, nên mức này có thêm lượt 4; ở các mức kia tải đầu và cuối lượt chỉ 2-3, chưa rõ nguyên nhân. Không xóa lượt nào. Chưa đo ở RTX 3060 và RTX 3050 Laptop.

Ngã tư đô thị mẫu (V03-01), `scripts/benchmark.sh 3 --small-window --town`: 1080p mức Cao, ghế lái, xe đứng ở vạch dừng, ba gương bật. Đạt mốc 60 FPS trung bình cả ba lần:

| Lần | Trung bình | 1% thấp | Thấp nhất | Tải CPU trước, sau khi đo (32 luồng) |
|---|---|---|---|---|
| 1 | 80.9 | 55.9 | 48.2 | 9.0, 7.1 |
| 2 | 70.4 | 37.8 | 22.7 | 7.1, 41.0 |
| 3 | 84.2 | 74.6 | 69.6 | 41.0, 26.2 |

Mỗi khung hình 614 lệnh vẽ, 3.66 triệu tam giác; GPU 8.15 ms cho camera chính, 1.5-1.7 ms cho một gương; 1122 MB bộ nhớ hình. Đây là số `--small-window`, chưa
gồm khoản chép hình của Xvfb. Chạy 20 km/h dọc phố (`--town-drive`, một lần, trước lần chỉnh hình cuối): trung bình 85.9, 1% thấp 73.2.

Tuyến Hà Nội - Hải Phòng (V03-03, đã gộp biển và đèn của V03-04), `scripts/benchmark.sh 3 --small-window --at <chỗ>`: 1080p mức Cao, ghế lái, ba gương bật, xe đang chạy.
**Đạt mốc 60 FPS trung bình ở cả ba chỗ, cả ba lần**:

| Chỗ | Trung bình ba lần | 1% thấp | Thấp nhất | Lệnh vẽ, tam giác mỗi khung | GPU camera chính | Tải CPU một phút (32 luồng) |
|---|---|---|---|---|---|---|
| `pho`: đại lộ, qua hai ngã tư | 79.1, 79.4, 79.4 | 65.4-66.1 | 60.6 | 1640; 5.68 triệu | 8.5 ms | 2.8-5.7 |
| `duong_dan`: lên đường dẫn rồi nhập | 97.7, 97.7, 97.8 | 81.6-83.2 | 68.4 | 797; 3.83 triệu | 7.0 ms | 2.3-2.8 |
| `cao_toc`: giữa cao tốc | 96.8, 96.8, 96.6 | 78.0-79.7 | 61.2 | 861; 4.00 triệu | 7.0 ms | 2.2-2.8 |

Số này đo lúc máy chủ rảnh. Trước khi giảm bóng cây, lúc tải CPU 22-49 thì phố chỉ còn 44-51 FPS; bản hiện tại chưa đo lại lúc máy bận. Dựng cả cảnh tuyến: 3,8 giây
(headless, chạy một mình, tải 9).

Tải theo đoạn và ba mức đồ họa (V03-06), RTX 3060, `scripts/benchmark.sh 3 --small-window --whole-route --quality <mức>`: tài xế máy lái **hết tuyến** Hà Nội - Hải Phòng,
1080p, ba gương bật, tải CPU 1,7-3,7 trên 32 luồng. Mức Vừa và Thấp vẽ cảnh 3D ở 85 % và 67 % độ phân giải. Không khung nào trên 33 ms ở cả chín lượt:

| Mức | Trung bình ba lượt | 1% thấp | Khung dài nhất | Lệnh vẽ lớn nhất | RAM đầu tuyến | Bộ nhớ hình đầu tuyến |
|---|---|---|---|---|---|---|
| Cao, trước V03-06 | 90.7, 91.5, 91.3 | 66.0-70.8 | 31.7 ms | 2200 | 2601-2604 MB | 1794 MB |
| Cao | 93.8, 93.8, 93.8 | 71.3-72.3 | 20.5 ms | 1875 | 1564-1578 MB | 1457 MB |
| Vừa | 130.2, 129.8, 129.6 | 94.4-95.8 | 17.2 ms | 1613 | 1587-1661 MB | 1272 MB |
| Thấp | 224.9, 222.0, 223.9 | 145.4-149.3 | 16.6 ms | 1337 | 1532-1562 MB | 1081 MB |

Ba chỗ cũ, mức Cao: `pho` 82.8, 82.8, 82.4; `duong_dan` 100.3, 100.1, 100.0; `cao_toc` 100.1, 99.9, 100.3. Mở cảnh lái khi menu đã đọc xong model: 1,42-1,49 giây
(trước: 3,30-3,46). Lúc 12 tiến trình test khác cùng chạy thì vẫn có khung tới 67 ms, vì luồng chính bị chiếm CPU.

## Xem game đang chạy trên card nào (chủ dự án làm trên laptop)

Chưa kiểm chứng trên laptop hai card; server chỉ có một card. Cách xác nhận:

1. Mở `CarSML.exe`, vào cảnh lái, nhấn **F3**. Dòng đầu phải là `Card: NVIDIA GeForce RTX 3050 Laptop GPU (card rời)`; dòng `Vsync` ghi giới hạn bằng tần số
   màn hình, và số ở dòng `FPS` không vượt mức đó.
2. Để game chạy, mở Task Manager, thẻ Hiệu suất, chọn RTX 3050: phải có tải. Nếu F3 ghi RTX mà biểu đồ vẫn 0 %, bấm vào tên biểu đồ (3D, Copy...) để
   chọn loại tải khác. Bấm ra cửa sổ khác thì game tự giảm còn 20 FPS nên tải cũng tụt.
3. Màn hình có thể hiện "Đang chuyển sang card rời" rồi cửa sổ game mở lại một lần. Đó là cách sửa đang hoạt động.
4. Vẫn ghi card tích hợp thì đọc câu báo ở góc trái trên, và gửi các file `.log` trong thư mục log. Dòng `[GPU] Card trong máy` cho biết Windows
   thấy những card nào.

Thư mục log: gõ `%APPDATA%\CarSML\logs` vào thanh địa chỉ của File Explorer. Bản xem trước cũ ghi ở
`%APPDATA%\Godot\app_userdata\CarSML\logs`: dòng `Using Device #` trong `godot.log` cho biết lần chơi báo 0 % thật ra dùng card nào.

Máy không vẽ được: chạy `CarSML-an-toan.bat` cạnh exe. Không muốn tự chuyển card: `CarSML.exe --keep-gpu`.

## Chưa kiểm chứng

- Tình huống bất ngờ (V04-05): chưa có người lái thử. 1,5 giây phản ứng, nhịp 120 giây và mọi số trong `data/scenarios` là `[ước]`; FPS lúc có tình huống chưa đo; chưa thử trên bản Windows ngoài những gì `build-all.sh` chạy.
- HUD (V04-11): chưa có người ngồi lái thử. 12 giây rồi mờ và 45 giây đứng yên rồi hiện lại là số `[ước]`; FPS sau thay đổi chưa đo.
- Luật (V05-01): chưa đọc ý nghĩa từng loại vạch kẻ đường (QCVN 41:2024 Phụ lục G), Điều 47 Nghị định 168/2024 (xử phạt qua thiết bị kỹ thuật), Luật Đường bộ 35/2024; không tìm thấy quy định về sai số thiết bị đo tốc độ và
  thời gian đèn vàng. `vbpl.vn`, `moc.gov.vn`, `tieuchuan.vsqi.gov.vn` không vào được từ máy dựng, nên việc tìm văn bản sửa đổi chỉ dựa vào Công báo. Chưa có người có chuyên môn pháp luật xem bảng.
- Luật và biển báo (V05-02): chưa thử bằng tay cầm thật và trên Windows thật; tên ngắn của các hành vi ở `ui/texts.gd` do dự án đặt, chưa có người có chuyên môn luật xem. Thư viện có 50 biển, thuộc 34 trong 180 số hiệu của quy chuẩn. Phần học nhận biết biển và tình huống có hình của mục 28 chưa làm.
- **Bài tập (V06-01) chưa có người lái thử**: mới có tài xế máy. Mức khó, câu hướng dẫn, mức cho phép có hợp lý không thì phải người chơi mới biết. "Khởi hành êm" chưa đo độ giật. FPS trong sân chưa đo.
- Lưu chuyến đi trên Windows thật: đóng bằng Alt+F4, tắt máy lúc đang chơi, ổ đĩa đầy.
- Tự chuyển sang card rời trên laptop hai card, và Direct3D 12 với cảnh của game.
- Tiếng xe nghe có giống thật và dễ chịu không: server không có loa, mới đo bằng script.
- Cảm giác lái với bộ phím mới, hỗ trợ sang số và camera ngoài: mới thử bằng phím giả, chưa có người ngồi lái.
- Côn bằng phím có dễ dùng không: mới thử bằng phím giả. Tốc độ nhả côn nằm ở đầu `game/player/manual_feet.gd`.
- Xe giao thông húc xe người chơi vào hộ lan.
- Vì sao ban đêm lệnh vẽ lên 2530: bóng của đèn cốt và quầng sáng là suy đoán, chưa đo tách riêng.
- FPS khi bật pha. Bật cốt thêm khoảng 95 lệnh vẽ và 0.4 triệu tam giác mỗi khung, FPS xem bảng vòng 2.
- **Bộ cài trên Windows thật (V09-03)**: SmartScreen với file chưa ký, dòng CarSML trong Settings, Apps, lối tắt trên Desktop và Start Menu, phần mềm diệt virus. Wine không có các phần này; mới kiểm khóa registry và file `.lnk`.
  Cách thử: chạy Setup, cài vào `D:\Games\CarSML`, mở game từ lối tắt, tạo một file riêng trong thư mục đó, gỡ từ Settings, Apps; chỉ file riêng được còn lại.
- Tay cầm thật: thứ tự nút, độ trôi của cần, rung mạnh yếu, cắm rút thật, trên Windows thật. Mới thử bằng sự kiện giả, chưa có thiết bị nào được thử.
- **Vô lăng, bàn đạp, cần số (V06-04): đã thử bằng thiết bị giả lập, chưa thử thiết bị thật nào.** Chưa biết Godot báo trục, nút, tên, GUID của thiết bị thật ra sao, nhất là trên Windows. Khi có thiết bị thì thử năm bước:
  1. Cắm thiết bị, mở game, vào Cài đặt, Điều khiển, "Vô lăng, bàn đạp, cần số": dòng "Đang cắm" phải có tên thiết bị.
  2. Cân chỉnh vô lăng (thẳng, hết trái, Tiếp, hết phải, Tiếp), đặt Góc quay đúng số độ của vô lăng; rồi ga, phanh, côn (đạp hết, nhả). Thanh phải chạy đúng chiều và về 0 khi nhả.
  3. Có cần chữ H thì bấm từng ô R, 1 tới 6 rồi gạt cần. Cần tuần tự: gán hai nút ở màn hình Điều khiển.
  4. Lái: vô lăng trong xe phải ở cùng góc với tay, cả khi xoay nhanh. Đổi sang số sàn, tắt Tự côn, thử đề-pa bằng côn thật.
  5. Rút vô lăng khi đang chạy: game dừng và báo; cắm lại thì lái tiếp, không phải cân chỉnh lại. Tắt mở lại game: cân chỉnh còn nguyên.
- GPS với người thật ngồi lái: chữ có đủ to trên màn hình 15 inch không, báo làn có đủ sớm không.
- Tiếng xi nhan, còi, gạt mưa nghe có giống thật không: mới kiểm số lần phát.
- Tiếng hộp số (vào số, rít, máy chết): chưa ai nghe bằng tai. Mới đo lúc máy không tải, chưa đo có bị tiếng máy át ở vòng tua cao không.
- FPS trên máy có màn hình thật.
- FPS theo mức mật độ trên RTX 3060, RTX 3050 Laptop: chỉ có số của RTX 3090. Ùn tắc trên card yếu hơn có thể dưới 60.
- Chạy trên Windows thật, gồm cả toàn màn hình không viền, thanh taskbar và cảnh báo SmartScreen khi game tự cập nhật.
- Tự cập nhật từ GitHub trên Windows thật (kho chứng chỉ của Windows, SmartScreen). Trong Wine đã thử được, xem bảng trên.
- FPS trên card tích hợp và RTX 3050 Laptop. Mức Thấp nhắm 720p 30 FPS trên card tích hợp: đó là mục tiêu thiết kế, chưa đo. Mức này vẫn còn 2,4 tới 3,5 triệu tam giác một khung.
- Thanh âm lượng nghe có vừa tai không: mới kiểm giá trị trên AudioServer.
- Direct3D 12 ở bản Windows (Wine 10 không đủ bản, game tự lùi về Vulkan), âm thanh. Vulkan đã vẽ được trong Wine có GPU.
- Hình ảnh của bản Windows có kèm `game/models/`: đã xuất được (`.pck` 170 MB) và lái hết tuyến dưới Wine headless, chưa ai nhìn hình.

## Chưa xong: lỗi giao thông hiếm (V04-04, V04-09)

Không còn lượt nào đã biết là hỏng ở mức mật độ của game. Hai lượt trên mức game, chưa sửa và chưa tìm nguyên nhân, tất định, chạy lại bằng lệnh ở bảng. Cả hai không có người chơi nên không dính tới tình huống bất ngờ:

| Lượt | Mức game? | Lỗi |
|---|---|---|
| `scripts/test-deep.sh one ha_noi_hai_phong_01 130 210 250 181006` | không, 250 người | Giây 1467: người 1307 đứng chờ một chỗ 240 giây ở `dai_lo_2`, lý trình 256 |
| `scripts/test-deep.sh one ha_noi_hai_phong_01 130 210 250 181017` | không, 250 người | Giây 554: ba xe máy đầu hàng ở `ngang_1_nam` làn -1 đứng chờ đèn quá 240 giây |

Dòng **Xong khi** "một dải `scripts/test-deep.sh traffic` mới sạch" của V04-09 **chưa đạt**: dải 151000 hỏng 3 trên 485, dải 171000 hỏng 1, dải 181000 hỏng 2.
Chưa có ca nhỏ: xe chạy vòng quanh khối phố nam quá 1500 giây ở `dong 119006`, và lượt `thua 119003` (lỗi ở người chơi giả của bộ kiểm); cả hai chỉ được bảo vệ bằng lượt 30 phút.

## Lỗi và hạn chế còn lại

- **Tình huống bất ngờ mới có bốn trong hai mươi của mục 41** (phanh gấp, cắt đầu, người băng ngang, xe hỏng). Chưa có: xe buýt rời trạm, xe trước rẽ bất ngờ, vật cản, xe tải che tầm nhìn, đường thi công, xe cứu thương và các ca cần thời tiết;
  điều kiện theo thời tiết chưa có (v0.7), ghi vào dữ liệu thì bị từ chối.
- `--scenario` ở hai chỗ sau xe `xe_tai_pho_2_cuoi` (`phanh_gap` seed 2, `nguoi_bang_ngang` seed 3) thường không diễn ra: biển cho tăng từ 40 lên 50 km/h ngay trước đó, người chơi đang đạp ga nên phép tính an toàn từ chối. Đi khỏi làn lúc mở cảnh thì cũng không diễn ra.
- **Game khác luật ở hai chỗ, V05-01 tìm ra, chưa sửa** (chi tiết ở `data/laws/vietnam/game_numbers.json`): (1) xe do máy lái bám xe trước gần hơn Bảng 3 của Thông tư 38/2024 từ 60 km/h trở lên (sedan, tài xế thường: 38 m ở
  100 km/h, luật ghi 70 m); (2) xe do máy lái gặp đèn vàng vẫn đi tiếp nếu phanh êm không kịp, luật chỉ cho đi tiếp khi đã ở trên hoặc qua vạch dừng. Luật không cho số giây phải xi nhan trước khi chuyển làn: 3 giây của game là thói quen lái, không phải ngưỡng phạt.
- **Mức Ùn tắc: phố ngang chờ lâu ở `nga_tu_2`.** Xe đầu hàng ở `ngang_2_bac` đứng tới 219 giây (bốn chu kỳ đèn) trong các lượt đã chạy, dưới giới hạn 240 giây của bộ kiểm nhưng sát. Làn ra `dai_lo_1` bò theo nút kế tiếp nên mỗi
  chu kỳ chỉ nhận được vài xe.
- Tiếp tục một chuyến lưu bằng bản game trước V04-05 thì xe giao thông xếp lại quanh người chơi. Chuyến lưu từ V04-05 thì mọi xe về đúng chỗ. Góc camera, nhìn quanh không lưu.
- Vào số khi chưa đạp côn chỉ có câu nhắc, chưa có tiếng nghiến số. Máy quá vòng tua không hỏng: chỉ vọt vòng tua, bánh trượt và có câu nhắc.
- Chưa có tiếng chuyển số, má phanh, đường ướt.
- 1% thấp dưới 60 FPS ở hầu hết lần đo, và FPS tụt mạnh khi CPU bị chiếm.
- Đóng game trong khoảng một giây đầu, lúc model đang nạp ở luồng nền, thì log còn báo rò vài `RefCounted`. Không ảnh hưởng người chơi.
- Bảng đồng hồ: ở tư thế mặc định vành vô lăng không còn che số và đèn báo; nâng ghế cao thì vành lại che, như xe thật. Quãng đường tính
  từ lúc đặt xe, chưa có công tơ mét tổng. Chưa có nhiệt độ máy, đồng hồ giờ.
- Ở ghế lái mà thiếu `game/models/` thì không thấy tốc độ, vì bảng đồng hồ nằm trong model. Camera sau xe có tốc độ và số ở góc màn hình.
- Bóng hộ lan trên dải phân cách còn răng cưa khi nhìn gần từ ngoài xe.
- Hông xe trong gương ngoài là lưới rút gọn nên còn thấy mặt phẳng gãy ở tay nắm và góc kính sau.
- Mỗi gương được 20 hình một giây ở 60 FPS, nên vật lướt nhanh sát xe trông hơi giật trong gương. Hình trong gương không đổi theo vị trí mắt.
- Xe do máy lái chưa có đèn lùi, đèn pha, đèn khẩn cấp.
- Xe do máy lái (V04-01): mỗi loại xe chỉ có một màu. Xe vào và rời mạng ở các đầu cụt; đầu phố ngang chỉ cách ngã tư khoảng 100 m nên đứng gần có thể thấy xe hiện ra hay mất đi ở đó.
- Xe máy (V04-02): bề rộng, khe hở, tốc độ luồn, tỉ lệ chở hai, số xe trên mạng đều là `[ước]`, chưa đối chiếu với số đo ngoài đường. Xe máy luôn đi đúng chiều, dừng đèn đỏ và ở trên mặt đường: chưa có
  người đi ngược chiều, leo vỉa hè. Muốn rẽ trái mà tới sát vạch vẫn không sang được làn trong thì đi thẳng, tìm đường khác. Trong gương, xe máy ở gần là bản rút gọn nên thân xe và người còn thấy mặt phẳng.
- Người đi bộ (V04-03): số người theo khu, tốc độ, khoảng cách tránh nhau, thời gian nhường đều là `[ước]`. Chưa có đèn cho người đi bộ. Trên tuyến đang chơi vạch nào cũng có đèn nên cảnh xe
  nhường người ở vạch không đèn chỉ mới thử ở mạng thử. Người vẫn đi xuyên phần tán lá thấp; ngoài phố (`ngoai_thanh`, cao tốc) không có ai. Chưa có người bán hàng, người ngồi quán, trẻ em.
- Bộ cài và exe chưa ký số nên SmartScreen có thể cảnh báo (V09-04). Chữ trên nút của hộp thoại (OK, Retry) theo ngôn ngữ của Windows.
- Một file cài đặt đọc được nhưng có vài giá trị sai thì các giá trị đó về mặc định mà không có câu báo.
- Camera ngoài tránh thân cây chứ không tránh tán lá, cọc tiêu và cột kilomet.
- Xe vẫn đi xuyên qua cọc tiêu, cột kilomet, cây ở xa đường, bụi chuối, chậu cây và bàn ghế vỉa hè (V04-07 chỉ làm cột, thân cây gần đường, thùng rác).
- Tay cầm: cần phải nhìn trái, phải theo nấc như phím, chưa quay theo độ đẩy. Côn là nút nên phần nhả côn do game làm. Pha, đèn khẩn cấp, gạt mưa, chọn thẳng
  P R N D chưa có nút mặc định vì hết nút; gán được trong màn hình Điều khiển.
- **Vô lăng (V06-04): chưa hỗ trợ phản hồi lực**, vì Godot 4.8 chỉ có rung kiểu tay cầm; mô-men để nối sau này là `steering_torque` của `CarSim.get_state()`. Bánh xe trong lõi quay nhiều nhất 32 độ mỗi giây (khoảng 500 độ mỗi giây
  ở vành vô lăng; trả lái lúc đứng yên bằng nửa mức đó), nên đánh lái nhanh hơn thì vô lăng trong xe theo sau tay một chút. Xe số tự động bật "Tự vào D, R" thì khi lùi hai bàn đạp ga và phanh đổi việc cho nhau, như phím; tắt mục đó để có bàn đạp như xe thật.
  Trục của thiết bị đã cân chỉnh chỉ dùng cho lái, ga, phanh, côn: chưa có phanh tay analog. Hai thiết bị giống hệt nhau (cùng tên, cùng GUID) phân biệt theo thứ tự Godot thấy, đổi cổng cắm thì có thể đổi chỗ.
- Màn hình Điều khiển chỉ đổi phím chính của mỗi hành động; phím phụ (mũi tên, phím số) chỉ đổi khi việc khác lấy mất.
- Laptop phải chuyển card thì mỗi lần vào game là mở hai lần, thêm khoảng một lần khởi động.
- Hộp báo lỗi khi mọi driver đều hỏng là tiếng Anh, vì nó nằm trong Godot.
- Hỗ trợ sang số: dừng rồi vẫn giữ S quá 0.4 giây là vào R, kể cả khi chỉ định đứng chờ.
- Model xe người chơi đổi dáng và đổi tên ở V01-15 (`player_sedan.glb`, `player_sedan_lod.glb`): checkout nào còn file tên cũ phải chạy lại
  `tools/build_models.sh player`, lệnh này xóa file cũ.
- Thân xe, cửa, kính, gương và nội thất vẫn là lưới gốc. Hốc biển số sau để trống.
- Game chưa có ban đêm, nên đèn pha chỉ thấy rõ trong ảnh thử của dev.
- Ghế trong model không tách riêng nên chỉnh ghế chỉ dời mắt; lùi được 5 cm là tới tựa đầu.
- Nhịp nháy 1,5 Hz và tốc độ gạt mưa là số ước, chưa đối chiếu được nguyên văn quy chuẩn.
- Đường ướt mới có trong test: game chưa có tuyến nào ghi độ bám khác 1, chưa có trượt nước, chưa có hình mặt đường ướt.
- Bánh xe không có khối lượng riêng theo phương đứng, nên không có rung bánh khi cán đường xấu. Mặt đường trong game phẳng tuyệt đối, chưa có gì để xóc.
- **Hai lần sập signal 11 ở luồng dựng cảnh** (`menu-trip_back` ở V05-02, `menu-routes` 2026-12-26): log khớp với một lỗi của Godot 4.8 ở lần chạy đầu của phép tính không kiểu (issue godotengine/godot#124010), đã ép ra được và đã tránh ở V04-13. Không lần nào để lại core dump, nên việc chúng do đúng lỗi này là suy ra. Các bản đã phát hành từ v0.3 còn lỗi. Mã GDScript mới ở luồng phụ phải theo quy tắc khai kiểu trong CLAUDE.md. Gặp lại signal 11 ở luồng dựng cảnh thì giữ core dump.
- `scripts/tests/run.py` thỉnh thoảng dừng với `ChildProcessError` khi chạy nhiều bài: Python tự thu tiến trình của đối tượng `Popen` đã bị bỏ, trước khi `os.wait4` kịp hỏi. Chạy lại thì qua. Cách sửa: giữ `child` trong `running`.
- Biển báo (V03-04, đối chiếu lại ở V05-01): 15 trong 50 mã (thêm bốn mã ở V05-06) còn điều chưa đối chiếu hoặc game vẽ khác quy chuẩn (ghi ở `unverified` của từng mã trong `data/signs/signs.json`), chưa có người có chuyên môn xem lại. Màu đã
  so với bản màu của quy chuẩn; mã sRGB vẫn là số ước vì quy chuẩn chỉ gọi tên màu. Biển phụ cỡ đô thị ở 30 m thấy có biển nhưng chữ khó đọc ở 1080p. Cao tốc mẫu vẫn dùng biển cũ, chưa theo thư viện.
  Thư viện chưa có R.307 "Hết tốc độ tối thiểu". Chiều về phố trên `duong_ngoai` sau nút đường dẫn chưa có P.127 ghi 60 cho tới chỗ có `R.420`.
- Đèn tín hiệu: chưa có chế độ nháy vàng, đèn cho người đi bộ.
- Mạng đường (V03-02): chưa có vòng xuyến. Kích thước vạch, ngưỡng bán kính, độ dốc là số ước. Hai đường khác mức chỉ được kiểm tĩnh không, chưa dựng cầu và trụ. Mũi tên
  chỉ hướng trên mặt đường chưa có. Cảnh hai bên của mạng thử rải theo tuyến đang chọn, nên đoạn ngoài tuyến không có cây, cọc.
- Tuyến Hà Nội - Hải Phòng (V03-03): Số hiệu cao tốc trên biển là số giả `CT.00`. Giới hạn tốc độ đã so với Thông tư 38/2024 (V05-01, `data/laws/vietnam/game_numbers.json`): không số nào vượt mức luật cho, nhưng tuyến chưa có biển khu đông dân cư. Hình học tự dựng, không phải bản sao đường có thật.
- Cảnh của tuyến mới còn yếu: tường hông nhà ngoại thành trơn; bụi chuối thô khi đứng sát; núi đá vôi ở xa không
  đúng với đồng bằng dọc hành lang này; chữ của `--road-view` chồng nhau khi xem cả tuyến.
- GPS (V03-05): chưa có giọng nói vì chưa có file tiếng. Đi khỏi tuyến trong file thì hai bên đường trống, vì cảnh dựng theo tuyến đó. Tay cầm
  không còn nút trống cho bốn trong năm phím GPS, phải gán tay. Hai mạng thử cũng hiện trong màn hình chọn tuyến, ghi rõ là mạng thử.
- Khu phố (V03-01): chưa có xe và người chạy trên phố; ở cảnh ngã tư mẫu đèn tín hiệu đứng yên một màu, màn hình giữa xe để trống.
  Lưới xe máy là hình đơn giản, nhìn gần dưới 1 m thì thấy cạnh. Nội thất cửa hàng là kệ hàng vẽ sẵn, giống nhau giữa các tiệm cùng loại.
