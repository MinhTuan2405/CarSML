# Bài test nào bảo vệ yêu cầu nào

Kiểm kê của V04-08. `scripts/test.sh` so các bảng có tên bài với danh sách bài có thật và báo FAIL khi thiếu hay thừa dòng, nên thêm, đổi tên hay bỏ bài thì
sửa file này trong cùng commit.

Loại: **yêu cầu** (một dòng **Xong khi**, một mục đặc tả), **chắn lỗi cũ** (lỗi đã gặp thật), **hạ tầng** (ca âm của bộ kiểm, phép đo, công cụ), **vượt yêu cầu** (ticket
không đòi, giữ ở mức nhỏ và nói vì sao).

Thời gian là số giữa của ba tới năm lần chạy ngày 2026-12-25, tải máy từ 12 tới 47 trên 32 luồng. Máy dùng chung nên giây đồng hồ thay đổi theo tải; **so giữa các lần thì dùng giây CPU**. Ngân sách
CPU của từng bài nằm ở `scripts/tests/godot.txt` và `scripts/tests/core.txt`, vượt thì cuối `test.sh` in cảnh báo. CPU của một bài
vẫn chênh tới gần hai lần khi máy bận, nên chênh vài chục phần trăm giữa hai cột trước và sau chưa nói lên điều gì.

Ba tầng:

| Lệnh | Khi nào | Gồm gì | Thời gian |
|---|---|---|---|
| `scripts/test.sh --quick` | Trong lúc sửa. Sửa cảnh hay menu thì thêm `--only <bài>...` cho bài liên quan | fmt, clippy, test lõi trừ mô phỏng dài, build `.so`, smoke test | 16 tới 21 giây khi chỉ dịch lại ít. Ngân sách 2 phút |
| `scripts/test.sh`, `scripts/build-all.sh` | Trước khi báo xong; trước khi merge thì `build-all.sh` | Thêm mô phỏng 30 phút, mọi bài Godot; `build-all.sh` thêm bản Windows, Wine, cập nhật | `test.sh` 134 tới 170 giây, khoảng 1.500 giây CPU; `build-all.sh` 309 tới 326 giây khi đã dựng sẵn. Với `nice`, `TESTS_AT_ONCE=6`: sau V04-04 381 giây, 2.231 giây CPU; sau V04-12 314 giây, 1.935 giây CPU, `build-all.sh` 12 phút, lúc máy có tải 50 tới 140 của việc khác |
| `scripts/test-deep.sh traffic <seed đầu>` | Chỉ khi sửa `crates/core/src/traffic`, một lần trước khi báo xong | 485 lượt 30 phút: 17 bộ mạng và số xe cố định không có người chơi (5 bộ có người đi bộ, V04-03), mỗi bộ 25 seed; sáu mức mật độ của game có người đi bộ và người chơi lái dọc tuyến, mỗi mức 10 seed (V04-04) | 30 tới 37 phút với 8 luồng |
| `scripts/test-deep.sh scenarios` | Khi sửa `data/scenarios` hay `traffic/scenario` | V04-05: 20 seed cho mỗi cách diễn ra, qua mọi chỗ khai, giữa dòng xe: người lái chậm 1 giây không chạm ai | 40 giây |

Thêm test giao thông (V04-03 người đi bộ, V04-04 mật độ): ca nhỏ một điều vào `traffic.rs`, `traffic_bikes.rs` hoặc file riêng cho người đi bộ; lượt 30 phút
chỉ thêm vào `mod long` của `traffic_long.rs` khi một dòng **Xong khi** đòi, còn mạng và mật độ khác thì thêm dòng vào bảng `DEEP` cùng file.

## Bài Godot: `godot`

Tên như trong `scripts/tests/godot.txt`; chạy riêng một bài: `scripts/test.sh --only <tên>`. CPU trước là của bộ test trước V04-08.

| Bài | Giây thật | Giây CPU | CPU trước | Loại | Bảo vệ | Quyết định |
|---|---|---|---|---|---|---|
| `smoke-linux` | 2 | 1 | 1 | yêu cầu | V01-01 "một hàm Rust chạy được trong Godot trên Linux"; mỗi hàm của cầu nối một dòng kiểm | Giữ; chạy cả ở tầng nhanh |
| `drive-hnhp_traffic` | 193 | 198 | 93 | yêu cầu | V04-01, V04-02, V03-04: lái hết tuyến giữa dòng xe, không chạm xe nào; V04-03: phố có người trên vỉa hè và qua đường, không chạm ai; không vượt đỏ, xe máy không vào cao tốc, thân xe không quẹt vật ven đường; V03-03; V04-04 "không thấy xe xuất hiện hoặc biến mất trước người chơi" | Giữ, dài vì phải đi hết tuyến, và từ V04-05 còn gặp vài tình huống bất ngờ (thêm 60 tới 80 giây CPU; ngân sách giữ 210 nên còn sát, đã có lần đo 227). Chạy ở mức mặc định Bình thường (V04-12): không dòng **Xong khi** nào đòi đông hơn, và mức Đông tốn 225 giây CPU. Các mức đông hơn: lõi ở tầng sâu, đổi mức trong cảnh ở `hnhp_queue`. Không gộp với `hnhp_drive`: ở đây tài xế nhường xe nên không đo được đường trống |
| `drive-hnhp_guide` | 52 | 67 | 63 | yêu cầu | V03-05 "rẽ sai thì GPS dẫn lại được đến đích" trên tuyến thật; thời gian tìm đường | Rút ngắn: về lại tuyến 400 m thì nhảy tới 400 m cuối, vì đoạn cao tốc ở giữa là của `hnhp_drive`. Bớt ít: 62 xuống 55 giây CPU khi chạy riêng. Tài xế nhìn xe và người (V04-03), nên cùng seed thì cùng thời gian. Mức Thưa (V04-12): bài này kiểm đường GPS tìm, không đòi đường đông; ở mức Bình thường tốn 138 giây CPU |
| `drive-hnhp_drive` | 48 | 48 | 45 | yêu cầu | V03-03 "lái được từ bãi đỗ đến lối ra": đúng làn, dừng đèn đỏ, không vấp, không rời đường | Giữ, dài vì phải đi hết tuyến |
| `drive-hnhp_queue` | 69 | 79 | 47 | yêu cầu | V04-01 dừng đèn đỏ ở cả ba ngã tư, hình đúng chỗ lõi nói; húc xe đang đứng thì không xuyên; V04-03: hình người đúng chỗ, chân không trượt, người ở gần có thân va chạm, tài xế máy chờ người còn trên vạch lúc đèn sang xanh, tài xế không nhìn (ca âm) thì chạm và game ghi sự kiện; V04-04 đổi mức mật độ mười lần không dựng thừa hình | Gộp `hnhp_hit` vào cuối, dùng chung cảnh. Dài vì phải nhìn hai chu kỳ đèn |
| `drive-hnhp_trip` | 49 | 111 | 74 | yêu cầu | V03-07 "thoát giữa đường, mở lại đúng vị trí và trạng thái xe" trong phố, trong ô đỗ, trên cao tốc; V03-06 mở lại giữa tuyến chỉ dựng đoạn quanh xe | Gộp `stream_trip` vào phần cao tốc. Dài vì dựng cảnh bốn lần. Mức Thưa (V04-12): bài này kiểm việc lưu và mở lại, không đòi đường đông; ở mức Bình thường tốn 146 giây CPU |
| `drive-hnhp_scene` | 32 | 60 | 48 | yêu cầu | V03-03, V03-04: không vật nào chắn làn, vạch dừng và đèn không khuất, hồ sơ tuyến đủ; V04-07: không xe nào lấn vào cột, cây, nhà; V04-03: `data/people/sidewalk_*.json` khớp vật trên vỉa hè của cảnh | Gộp `hnhp_posts`: cả hai đều cần dựng hết mạng. Dài vì dựng hết mạng |
| `drive-hnhp_signs` | 12 | 56 | 41 | yêu cầu | V03-04 "biển và đèn đúng vị trí, nhìn rõ từ ghế lái"; V04-07 ba chỗ trống có biển; V05-06 biển khu đông dân cư, tốc độ tối thiểu và IE.474 đúng chỗ, đúng chiều | Giữ; dài vì dò tia nhìn tới từng biển qua cây và nhà |
| `drive-hnhp_lamps` | 19 | 31 | 35 | yêu cầu | V04-06 đèn phanh, xi nhan trước khi đổi làn, đèn lúc trời tối | Giữ |
| `drive-hnhp_hud` | 5 | 30 | mới | yêu cầu | V04-11: giới hạn tốc độ đúng ở hai bên mọi chỗ đổi, cảnh báo bật tắt theo trạng thái thật, thẻ phím mờ rồi hiện lại, ghế lái không lặp táp-lô, Tab ẩn hết trừ câu báo | Thêm (V04-11). Trên 10 giây CPU vì dựng cảnh tuyến đang chơi, nơi có mọi chỗ đổi giới hạn; lúc dò các chỗ đó thì ngừng tải cảnh |
| `drive-hnhp_scenarios` | 35 | 60 | mới | yêu cầu | V04-05, Xong khi: bốn tình huống gọi được bằng mã, người lái chậm 1 giây thoát được bằng xe thật, không leo vỉa hè, không vượt đỏ; cùng seed cùng diễn biến; không phản ứng thì chạm; xe hỏng nháy hai bên; câu báo; công tắc | Thêm (V04-05). Trên 10 giây CPU vì mỗi tình huống phải lái thật tới chỗ xảy ra; cả bốn dùng chung một cảnh |
| `drive-hnhp_seams` | 6 | 4 | 5 | yêu cầu | V03-03: mặt va chạm dưới mọi làn, mọi đường rẽ không hở, không gờ | Giữ |
| `drive-stream_lanes` | 46 | 63 | 89 | yêu cầu | V03-06 "không khựng khi tải", cả khi đi sai tuyến: 230 km/h qua mọi đoạn, mặt đường luôn có trước xe | Rút ngắn: mỗi chiều của mỗi đoạn chạy một làn thay cho mọi làn. Đoạn cảnh tải theo khoảng cách nên các làn cạnh nhau tải như nhau; mặt đường dưới từng làn đã có `hnhp_seams` |
| `drive-stream_quit` | 18 | 34 | 70 | yêu cầu | V03-06: thoát giữa lúc luồng phụ đang dựng thì không sập, không rò tài nguyên (log sạch, V02-09) | Rút ngắn: bỏ cảnh 3 lần thay cho 7, ở khung hình 0, 2, 7. Lần nào cũng phải đang dựng dở |
| `drive-stream_rebuild` | 24 | 65 | 53 | yêu cầu | V03-06: đoạn dựng lại giống hệt, đèn đúng pha; đổi mức đồ họa 20 lần không rò, không tắt gương, biển, đèn, vạch | Gộp `stream_levels` vào cuối, dùng chung cảnh |
| `drive-stream_fast` | 36 | 30 | 26 | yêu cầu | V03-06 "đi hết tuyến không khựng khi tải": 230 km/h theo tuyến, biển và đèn có trước khi vào tầm nhìn | Giữ |
| `drive-poles` | 14 | 41 | 50 | yêu cầu | V04-07 "đâm xe vào từng loại cột và cây đều dừng lại" | Giữ; dài vì dựng hết mạng để tìm đủ loại cột |
| `drive-poles_ct` | 5 | 5 | 6 | yêu cầu | V04-07 trên cao tốc mẫu: cột đèn, giá long môn kiểu cũ | Giữ |
| `drive-net_trip` | 17 | 18 | 24 | yêu cầu | V03-07: tuyến qua một ngã tư hai lần thì mở lại đúng lượt; chuyến của tuyến khác bị từ chối | Rút ngắn: bỏ đoạn lái tới đích sau khi mở lại. Tới đích và xóa file đã có `trip`, đi hết tuyến này đã có `net_merge` |
| `drive-net_left` | 17 | 16 | 18 | yêu cầu | V03-02, V03-04: rẽ trái theo dữ liệu, chờ đèn | Giữ |
| `drive-net_straight` | 17 | 15 | 17 | yêu cầu | V03-02: đi thẳng qua ngã tư hai lần | Giữ |
| `drive-net_merge` | 15 | 15 | 17 | yêu cầu | V03-02, mục 16: rẽ phải, đường dẫn, nhập làn, ra khỏi cao tốc | Giữ |
| `drive-net_traffic` | 5 | 3 | 4 | yêu cầu | Mục 25 "không sinh xe trước đầu xe người chơi": xếp lại xe quanh người chơi ở mọi chỗ, không xe nào đè nhau hay ra ngoài làn | Giữ |
| `drive-net_seams` | 4 | 3 | 4 | yêu cầu | V03-02: mặt đường mạng thử không hở | Giữ |
| `drive-net_view` | 3 | 2 | 3 | yêu cầu | V03-02, mục 49: màn hình xem đường báo lỗi dữ liệu | Giữ |
| `drive-guide_missed_exit` | 18 | 17 | 17 | yêu cầu | V03-05, mục 33: lỡ lối ra vẫn tới đích | Giữ |
| `drive-guide_wrong_turn` | 16 | 15 | 15 | yêu cầu | V03-05 đúng câu **Xong khi**, trên mạng nhỏ | Giữ: tuyến thật (`hnhp_guide`) chỉ rẽ sai trong phố ô bàn cờ |
| `drive-guide_right` | 14 | 14 | 14 | yêu cầu | Mục 33: đi đúng thì không tính lại, chỉ dẫn đổi đúng lúc | Giữ |
| `drive-guide_no_way` | 8 | 8 | 7 | yêu cầu | Mục 33: ngõ cụt thì nói không có đường | Giữ |
| `drive-route` | 13 | 13 | 14 | yêu cầu | V01-06 "đi từ đầu đến cuối không rơi khỏi đường, không vướng vật vô hình" | Giữ; `test-windows.sh` chạy lại đúng bài này bằng Wine |
| `drive-manual` | 13 | 13 | 15 | yêu cầu | V02-02: lái hết đoạn mẫu bằng số sàn, không hỗ trợ | Giữ |
| `drive-gamepad` | 15 | 15 | 17 | yêu cầu | V02-05 "lái hết đoạn mẫu bằng tay cầm" | Giữ |
| `drive-gamepad_parts` | 7 | 7 | 8 | yêu cầu | V02-05: vùng chết, đường cong, rung, rút tay cầm | Giữ |
| `drive-wheel` | 11 | 11 | – | yêu cầu | V06-04 "kiểm tra bằng thiết bị giả lập": lái hết đoạn mẫu bằng vô lăng, ba bàn đạp, cần chữ H của xe số sàn, không hỗ trợ | Mới (V06-04). Dài vì phải đi hết đoạn mẫu; gộp luôn đề-pa và lên số bằng cần H |
| `drive-wheel_parts` | 5 | 5 | – | yêu cầu | V06-04, mục 24: tự nhận trục và chiều, bỏ dở, lưu, file hỏng, góc khớp, nghiến số, rút, trùng tên | Mới (V06-04) |
| `drive-chase` | 13 | 13 | 15 | yêu cầu | V02-08 "lái hết tuyến ở camera sau xe, không khung hình nào camera nằm trong vật cản" | Giữ |
| `drive-chase_blocks` | 9 | 9 | 11 | yêu cầu | V02-08: camera tránh cột, biển, giá long môn | Giữ |
| `drive-trip` | 15 | 14 | 16 | yêu cầu | V03-07: chạy tiếp trùng với xe không dừng, tới đích thì xóa file, file hỏng, số sàn | Giữ |
| `drive-camera` | 16 | 15 | 17 | yêu cầu | V01-09 "đổi góc không giật, camera ngoài không xuyên vật"; V02-04 | Giữ |
| `drive-controls` | 15 | 15 | 17 | yêu cầu | V01-08 "mọi phím hoạt động và có trong màn hình hướng dẫn phím" | Giữ |
| `drive-crash` | 9 | 10 | 11 | yêu cầu | V01-06, mục 18: 12 cú đâm hộ lan trong cảnh thật | Giữ |
| `drive-keys` | 6 | 5 | 6 | yêu cầu | V01-08: phím giả qua hệ thống input của Godot | Giữ |
| `drive-manual_keys` | 7 | 7 | 8 | yêu cầu | V02-02: đề-pa và chết máy bằng phím | Giữ |
| `drive-brake` | 5 | 5 | 6 | yêu cầu | V02-01: hình xe chúi thật khi phanh, quãng phanh khớp lõi | Giữ |
| `drive-hill` | 5 | 5 | 6 | yêu cầu | V02-07 "test trong game đề-pa lên dốc đạt" | Giữ |
| `drive-lights` | 7 | 7 | 9 | yêu cầu | V02-03 "đèn chiếu sáng thật ra cảnh và báo đúng trên táp-lô" | Giữ |
| `drive-shifter` | 5 | 5 | 7 | yêu cầu | V02-07 "cần số ở đúng vị trí từng số", tiếng hộp số | Giữ |
| `drive-lessons` | 15 | 12 | mới | yêu cầu | V06-01 "năm bài đều đạt được, trượt được và tập lại được": xe thật, mỗi bài một lượt sai đúng lý do, một lượt đúng | Dài vì là mười lượt lái, khoảng ba phút giờ game; dùng chung một cảnh sân |
| `drive-signs` | 8 | 17 | 14 | yêu cầu | V03-04 trên mạng thử, có cả biển không dùng ở tuyến đang chơi | Giữ |
| `drive-town` | 5 | 5 | 6 | yêu cầu | V03-01, mục 15: góc phố mẫu, số vật liệu | Giữ |
| `drive-town_drive` | 7 | 8 | 9 | yêu cầu | V03-01: lái qua phố, đâm nhà thì dừng | Giữ |
| `people` | 2 | 2 | 2 | yêu cầu | V04-02, V04-03: model người và xe máy khớp bảng | Giữ |
| `gauges` | 5 | 5 | 6 | yêu cầu | V01-07 "số trên đồng hồ khớp giá trị trong lõi"; V01-10 | Giữ |
| `car-audio` | 1 | <1 | <1 | yêu cầu | V01-10: tiếng máy, lốp, gió | Giữ |
| `kit-threads` | 2 | 3 | mới | yêu cầu | V04-10 "một bài test đỏ với mã cũ": 16 việc cùng đòi bảng chỉ số chung của lưới lúc bảng còn đang dài ra; hỏng thì sập hoặc bảng sai | Mới (V04-10) |
| `first-run-threads` | 4 | 7 | mới | yêu cầu | V04-13 "một bài test đỏ với mã cũ": 6 luồng cùng chạy lần đầu 25 x 150 bản chép của hàm `wall` (house.gd); phép tính không kiểu thì sập (signal 11). Mã cũ sập 20 trên 20 lần | Mới (V04-13) |
| `gpu-logic` | 2 | 1 | 1 | yêu cầu | V01-16: luật chọn card, giới hạn FPS | Giữ |
| `gpu-relaunch` | 14 | 4 | 3 | yêu cầu | V01-16: mở lại game trên card rời, có đường lùi | Giữ |
| `gpu-cap` | 12 | 5 | 5 | yêu cầu | V01-16 "FPS không vượt tần số màn hình khi để mặc định" | Giữ |
| `plain-game` | 21 | 14 | 13 | yêu cầu | V01-16: game mở như người chơi mở, menu không vượt giới hạn FPS; log sạch (V02-09) | Giữ |
| `menu-trip` | 13 | 19 | 16 | yêu cầu | V03-07, mục 44: tiếp tục, hỏi lại, thoát giữa đường | Giữ |
| `menu-trip_back` | 13 | 39 | 51 | yêu cầu | V03-07 "thoát giữa đường, mở lại": tiến trình khác mở lại đúng chỗ, file hỏng | Giữ; dài vì mỗi ca file hỏng phải mở lại vỏ game |
| `menu-trip_roads` | 15 | 35 | 39 | yêu cầu | V03-05, V03-07: chuyến ở mạng khác, chuyến đã tính lại đường | Giữ |
| `menu-routes` | 10 | 19 | 16 | yêu cầu | V03-05, mục 12: màn hình chọn tuyến | Giữ |
| `menu-law` | 16 | | 26 | yêu cầu | V05-02: đổi ngày thì nội dung luật đổi, ngày giữ khi mở lại, tìm biển có dấu và không dấu, mọi nút. Dài vì mở vỏ game rồi bấm từng hành vi, từng biển | Mới |
| `menu-lessons` | 9 | 25 | mới | yêu cầu | V06-01: vào ra danh sách, kết quả lưu lại, không nút chết, tạm dừng, chuyến đang lưu còn nguyên | Dài vì đổi cảnh giữa sân và tuyến mặc định nhiều lần |
| `menu-buttons` | 6 | 19 | 17 | yêu cầu | V01-11 "không có nút bấm nào không hoạt động" | Giữ |
| `menu-controls` | 7 | 18 | 15 | yêu cầu | V02-05: gán lại phím, trùng phím, file hỏng; V06-04: vô lăng đã cân chỉnh không bấm hộ menu, rút thì dừng và báo | Giữ |
| `menu-layout` | 14 | 17 | 13 | yêu cầu | V01-11, mục 46: menu nằm trong màn hình ở mọi cỡ cửa sổ | Giữ |
| `menu-fps` | 14 | 16 | 13 | yêu cầu | V01-16: giới hạn FPS lúc lái, đổi cài đặt, mất focus | Giữ |
| `menu-write` | 1 | <1 | <1 | yêu cầu | V01-11 "tắt mở lại game vẫn giữ cài đặt", nửa đầu | Giữ |
| `menu-read` | 6 | 11 | 10 | yêu cầu | V01-11, nửa sau: tiến trình khác đọc lại | Giữ |
| `menu-offer` | 6 | 13 | 11 | yêu cầu | V01-14 "thấy báo có bản mới" | Giữ |
| `menu-quit` | 6 | 13 | 10 | yêu cầu | V01-11: nút Thoát kết thúc tiến trình | Giữ |
| `menu-safe` | 6 | 13 | 10 | yêu cầu | V01-16, mục 50: chế độ an toàn | Giữ |
| `menu-broken` | 1 | <1 | <1 | yêu cầu | Mục 50: file cài đặt hỏng | Giữ |
| `menu-damaged` | 18 | 17 | mới | yêu cầu | V09-03 "save hỏng không làm game sập", mục 50: cả năm file của người chơi hỏng theo năm kiểu (cụt, rác, rỗng, sai checksum, version lạ), kèm ca lành không được báo gì | Mới; quá 10 giây CPU vì mỗi kiểu phải mở vỏ game và vào cảnh lái thật |
| `menu-update` | 2 | <1 | <1 | yêu cầu | V01-14: hỏi, tải, kiểm, giải nén với máy chủ giả, các ca lỗi | Giữ |

## Test Rust

Một bài: `cargo test -p carsml-core --test <file> <bài>`. Các file chạy lần lượt, các bài trong một file chạy cùng lúc. Giây của từng bài là giây đồng hồ của riêng nó.
Bài tên `long::` là mô phỏng dài, tầng nhanh bỏ qua.

### `carsml_core`

Test trong `crates/core/src`, cạnh mã mà nó kiểm. Cả file: 5 giây thật, 22 giây CPU (ngày 2026-12-26).

Ở V04-08 cả file tốn 0,8 giây CPU. Phần thêm là của V04-04, V04-09: mỗi lỗi mà dải sâu tìm ra có một ca nhỏ dựng lại đúng chỗ ấy trên mạng thật, vài ca thử nhiều chỗ đứng. Ca nhỏ thay cho lượt 30 phút khi tìm lại lỗi cũ.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `gpu::tests::empty_or_software_only_list_stays` | <0,1 | yêu cầu | V01-16: không có card nào đáng chuyển thì đứng yên |
| `gpu::tests::hybrid_laptop_moves_to_the_discrete_card` | <0,1 | yêu cầu | V01-16: laptop hai card thì sang card rời |
| `gpu::tests::integrated_only_stays` | <0,1 | yêu cầu | V01-16: chỉ có card tích hợp thì đứng yên |
| `gpu::tests::names_match_across_apis` | <0,1 | yêu cầu | V01-16: tên card của DXGI và Vulkan khớp nhau |
| `gpu::tests::two_discrete_cards_take_the_strongest` | <0,1 | yêu cầu | V01-16: hai card rời thì lấy card mạnh hơn |
| `lights::tests::blinks_at_the_legal_rate` | <0,1 | yêu cầu | V02-03, mục 22: nhịp nháy xi nhan |
| `lights::tests::flash_lasts_only_while_held` | <0,1 | yêu cầu | V02-03: nháy pha chỉ khi giữ cần |
| `lights::tests::hazard_overrides_and_remembers_the_signal` | <0,1 | yêu cầu | V02-03: đèn khẩn cấp đè xi nhan, tắt thì trả lại |
| `lights::tests::headlamp_switch_goes_round` | <0,1 | yêu cầu | V02-03: công tắc đèn |
| `lights::tests::high_beam_needs_low_beam_and_drops_with_it` | <0,1 | yêu cầu | V02-03: đèn pha đi cùng đèn cốt |
| `lights::tests::pedals_and_gear_drive_their_lamps` | <0,1 | yêu cầu | V02-03: đèn phanh, đèn lùi |
| `lights::tests::small_or_opposite_steering_keeps_the_signal` | <0,1 | yêu cầu | V02-03: xi nhan không tự tắt khi chưa cua |
| `lights::tests::switching_off_mid_sweep_returns_to_rest` | <0,1 | yêu cầu | V02-03: gạt mưa về chỗ nghỉ |
| `lights::tests::turn_signal_cancels_after_the_corner` | <0,1 | yêu cầu | V02-03: xi nhan tự trả sau khi cua |
| `lights::tests::wiper_speeds_and_parking` | <0,1 | yêu cầu | V02-03: các mức gạt mưa |
| `road::check::tests::depth_of_touching_and_crossing_squares` | <0,1 | hạ tầng | Phép đo chồng mặt của bộ kiểm mạng đường |
| `road::curve::tests::joining_keeps_both_headings` | <0,1 | yêu cầu | V03-02, mục 16: đoạn nối giữ hướng hai đầu |
| `road::curve::tests::project_inverts_at` | <0,1 | yêu cầu | V03-02: chiếu điểm lên đường, nền của định vị và GPS |
| `road::curve::tests::rounded_corner_has_the_asked_radius_and_ends_on_target` | <0,1 | yêu cầu | V03-02: bán kính bó góc đúng dữ liệu |
| `road::lines::tests::finds_lines_of_nested_elements` | <0,1 | hạ tầng | Câu báo lỗi dữ liệu nêu đúng số dòng, mục 49 |
| `save::format::tests::any_change_is_noticed` | <0,1 | yêu cầu | V03-07, mục 44: đổi một byte là checksum báo hỏng |
| `save::format::tests::file_without_route_id_and_station_is_still_read` | <0,1 | yêu cầu | Mục 44: file cũ vẫn đọc được |
| `save::format::tests::newer_version_is_refused_and_unknown_fields_are_not` | <0,1 | yêu cầu | Mục 44: version mới hơn thì từ chối |
| `save::format::tests::round_trip_is_exact` | <0,1 | yêu cầu | V03-07: ghi rồi đọc trùng từng bit |
| `save::format::tests::state_that_json_cannot_hold_is_not_written` | <0,1 | yêu cầu | Mục 44: NaN, vô cực không ghi thành file hỏng |
| `save::format::tests::version_0_is_migrated` | <0,1 | yêu cầu | Mục 44: nâng version file lưu |
| `save::store::tests::a_damaged_file_never_replaces_the_backup` | <0,1 | yêu cầu | Mục 44: bản dự phòng không bị đè bằng file hỏng |
| `save::store::tests::a_road_that_is_gone_counts_as_broken` | <0,1 | yêu cầu | V03-07: tuyến không còn thì báo hỏng, không sập |
| `save::store::tests::background_save_reaches_the_disk` | <0,1 | yêu cầu | V03-07: lưu ở luồng phụ ghi xong thật |
| `save::store::tests::both_files_damaged_means_a_new_trip_and_nothing_deleted` | <0,1 | yêu cầu | Mục 44: hai file cùng hỏng thì chuyến mới, không xóa gì |
| `save::store::tests::broken_files_do_not_pile_up` | <0,1 | yêu cầu | Mục 44: file hỏng giữ lại không chất đống |
| `save::store::tests::damaged_file_falls_back_to_the_backup_and_is_kept` | <0,1 | yêu cầu | Mục 44: file hỏng thì dùng bản dự phòng |
| `save::store::tests::keeps_the_previous_save_as_backup` | <0,1 | yêu cầu | Mục 44: có bản dự phòng |
| `save::store::tests::old_version_on_disk_is_upgraded_by_the_next_save` | <0,1 | yêu cầu | Mục 44: nâng version file lưu |
| `save::store::tests::power_loss_while_writing_loses_nothing` | <0,1 | yêu cầu | Mục 44: mất điện giữa lúc ghi |
| `save::store::tests::update_script_only_uses_paths_inside_the_game_folder` | <0,1 | yêu cầu | Mục 44, V01-14: cập nhật không đụng chuyến đã lưu |
| `signals::tests::light_and_time_left_through_the_cycle` | <0,1 | yêu cầu | V03-04: đèn và số đếm qua cả chu kỳ |
| `signals::tests::offset_and_summed_frames_do_not_shift_the_change` | <0,1 | yêu cầu | V03-04: đèn không trôi theo khung hình |
| `signals::tests::time_left_is_the_time_until_the_light_changes` | <0,1 | yêu cầu | V03-04: số đếm đúng lúc đèn đổi |
| `traffic::body::tests::boxes_touch_only_where_they_really_overlap` | <0,1 | hạ tầng | Phép xét chồng hộp mà bộ kiểm và lõi dùng |
| `traffic::density::tests::nonsense_is_refused` | <0,1 | yêu cầu | Mục 49: file mật độ sai thì báo |
| `traffic::density::tests::the_shipped_levels_grow_from_empty_to_jammed` | <0,1 | yêu cầu | Mục 26: đủ sáu mức, mức sau đông hơn mức trước ở mọi loại đường |
| `traffic::follow::tests::a_car_that_stops_dead_ahead_is_never_hit` | <0,1 | yêu cầu | V04-01: giữ khoảng cách khi xe trước dừng khựng |
| `traffic::follow::tests::settles_behind_a_slower_car_without_touching_it` | <0,1 | yêu cầu | V04-01: giữ khoảng cách |
| `traffic::follow::tests::stops_exactly_where_asked_with_gentle_braking` | <0,1 | yêu cầu | V04-01: dừng trước vạch, phanh êm |
| `traffic::follow::tests::travel_time_matches_a_simulation` | <0,1 | yêu cầu | V04-01: thời gian dự tính dùng để nhường |
| `traffic::junction::tests::three_vehicles_waiting_in_a_circle_change_turns` | 0,1 | chắn lỗi cũ | V04-02: ô tô, xe máy và xe hướng khác chờ nhau thành vòng trong nút thì đổi lượt (V04-08 thêm: lỗi cấy cho thấy chưa bài bắt buộc nào giữ) |
| `traffic::junction::tests::a_holder_blocked_before_the_junction_gives_its_turn_back` | <0,1 | chắn lỗi cũ | V04-09, seed 20016: xe buýt qua vạch, giữ quyền mà bị xe máy chưa có quyền chắn, nút đứng mãi |
| `traffic::junction::tests::a_holder_that_must_move_over_first_gives_its_turn_back` | <0,1 | chắn lỗi cũ | V04-09, seed 20006: xe máy qua vạch, giữ lượt sớm nhất mà không còn chỗ để nép vào, nút đứng mãi |
| `traffic::junction::tests::a_bike_leaves_the_kept_room_open_across_the_whole_lane` | 0,2 | chắn lỗi cũ | V04-04, mức Ùn tắc seed 10: xe máy hướng chính lấp chỗ chừa cho ô tô phố ngang, làn phố ngang đứng 883 giây |
| `traffic::junction::tests::a_bike_waits_when_its_own_file_beyond_the_junction_is_full` | 0,2 | chắn lỗi cũ | V04-04, mức Ùn tắc seed 15: xe máy vào nút khi hàng của nó bên kia đã đầy, đứng chắn giữa nút, phố ngang đứng 282 giây |
| `traffic::junction::tests::a_van_and_a_bike_parting_side_by_side_do_not_wait_for_each_other` | 0,5 | chắn lỗi cũ | V04-04, dải sâu 83000: xe rẽ trái và xe máy rẽ phải từ cùng làn đứng ngang nhau, chờ nhau mãi |
| `traffic::junction::tests::a_bike_past_the_line_lets_the_player_by_before_turning_across` | 0,2 | chắn lỗi cũ | V04-04, dải sâu 83000 và `hnhp_guide`: xe máy đã qua vạch rẽ trái cắt ngang mũi người chơi |
| `traffic::junction::tests::a_bus_merges_ahead_of_bikes_that_stand_back_for_it` | 0,3 | chắn lỗi cũ | V04-04, dải sâu 83000: xe buýt ở cuối làn nhập và xe máy chừa chỗ cho nó chờ nhau, đại lộ kẹt |
| `traffic::junction::tests::a_bike_stops_for_a_tail_left_in_its_way` | 0,6 | chắn lỗi cũ | V04-04, dải sâu 97000: xe buýt vừa qua hết vùng cắt thì dừng, xe máy chạy vào đuôi nó |
| `traffic::junction::tests::a_car_slowing_for_its_left_turn_does_not_cut_across_the_player` | 1,0 | chắn lỗi cũ | V04-04, dải sâu 97000: xe rẽ trái ước thời gian quá ngắn, chắn ngang mũi người chơi |
| `traffic::junction::tests::a_driver_who_misses_the_turn_picks_another_way` | 4,5 | chắn lỗi cũ | V04-04, dải sâu 97000: xe lỡ chỗ rẽ chạy vòng quanh khối phố tới 25 phút |
| `traffic::junction::tests::a_bike_at_the_line_lets_a_turning_car_beside_it_finish` | 0,6 | chắn lỗi cũ | V04-04, `130 210 0 61024`: xe máy ở vạch được đi đúng lúc ô tô rẽ phải sát bên không còn dừng kịp; và `un_tac 119001`: ô tô ấy đứng yên thì không chờ nhau |
| `traffic::junction::tests::a_bike_does_not_clip_a_standing_player_when_turning_left` | 0,6 | chắn lỗi cũ | V04-04, dải sâu 119000 (`dong 119006`): xe máy rẽ trái quẹt góc xe người chơi đang đứng ở vạch |
| `traffic::junction::tests::a_turning_bus_does_not_hit_a_player_standing_past_the_line` | 0,4 | chắn lỗi cũ | V04-04, `thua 131009`: mũi xe buýt đang rẽ phải tông người chơi đứng quá vạch 3 m (`binh_thuong 131024`: 2,2 m, chạm khi đã hết đường rẽ); đứng đúng vạch thì xe buýt vẫn rẽ được |
| `traffic::junction::tests::a_bus_shut_out_for_a_whole_green_gets_room_kept_for_it` | <0,1 | chắn lỗi cũ | V04-04, mức Ùn tắc: xe nhỏ của hướng kia lấp hết chỗ trống bên kia nút, xe buýt lỡ mãi mọi pha xanh |
| `traffic::junction::tests::a_turning_bus_stops_clear_of_a_bike_outside_its_lane` | <0,1 | chắn lỗi cũ | V04-09, seed 20000: xe buýt rẽ trái đè lên xe máy còn kẹt ngoài dải làn trong nút |
| `traffic::junction::tests::a_vehicle_leaving_a_junction_keeps_its_grant_until_its_tail_is_out` | 0,2 | chắn lỗi cũ | V04-09, `un_tac 131005`: xe vừa sang làn ra bị thu quyền như thể đang xếp hàng ở nút sau, nút cũ mở ra khi đuôi nó còn trong đó, và thời gian đã chờ theo nó sang nút sau nên người đi bộ ở đó không bao giờ được bước xuống |
| `traffic::junction::tests::a_bike_that_moved_into_the_next_lane_asks_for_its_turn_again` | 0,2 | chắn lỗi cũ | V04-09, `130 210 0 171002`: xe máy dời sang làn bên mà giữ lượt của làn cũ, đi thẳng cắt đầu xe máy rẽ phải từ làn mới |
| `traffic::lanes::tests::sees_the_player_behind_a_car_that_is_leaving_the_lane` | <0,1 | chắn lỗi cũ | V04-04: ô tô sang làn mà không thấy người chơi khuất sau xe đang rời làn ấy |
| `traffic::scenario::margin::tests::a_car_that_only_slows_down_leaves_more_time_than_one_that_stops` | <0,1 | yêu cầu | Mục 41 "luôn có khoảng phản ứng": phép tính thời gian còn lại |
| `traffic::scenario::margin::tests::leeway_to_a_standing_thing_matches_the_formula` | <0,1 | yêu cầu | Như trên, so với công thức |
| `traffic::sight::tests::a_line_is_cut_where_it_crosses_the_box` | <0,1 | hạ tầng | Phép cắt tia nhìn với dãy nhà |
| `traffic::sight::tests::houses_hide_a_side_street_from_the_stop_line_but_not_from_the_junction` | <0,1 | yêu cầu | V04-04: chỗ nào coi là khuất sau nhà; so với nhà thật ở `drive-hnhp_scene` |
| `traffic::walkers::cross::tests::no_car_appears_right_before_someone_crossing` | 0,4 | chắn lỗi cũ | V04-04, mức Ùn tắc seed 14: xe thả vào giữa làn khuất ngay trước người đang qua đường, chạm người |
| `traffic::walkers::cross::tests::people_and_a_turning_car_take_turns` | 0,6 | chắn lỗi cũ | V04-03, seed 43003: phố ngang chỉ xanh 18 giây, đúng lúc đó ai cũng qua đại lộ, xe rẽ đứng quá 240 giây; nay thay phiên từng chu kỳ |
| `traffic::walkers::cross::tests::a_car_long_overdue_goes_before_people_in_any_turn` | 0,6 | chắn lỗi cũ | V04-04, mức Ùn tắc seed 10, 15: phiên của xe rơi đúng lúc bên kia nút đầy, phố ngang đứng quá 240 giây; và V04-09, `un_tac 21`: xe tới sau người thì không được đi trước, không thì người đứng mãi |
| `traffic::walkers::cross::tests::someone_held_up_at_the_kerb_asks_the_lights_again` | 0,5 | chắn lỗi cũ | V04-03, seed 43004: bị đám đông chắn ở mép bờ, tới lúc trống lối thì bước ra khi xe đang xanh |
| `traffic::walkers::cross::tests::someone_turned_back_at_the_kerb_every_time_goes_another_way` | <1 | chắn lỗi cũ | "Không kẹt": người bị chắn ở mép bờ mỗi lần được bước xuống từng đứng quá 240 giây, vì đồng hồ chờ về 0 mỗi lần trả lượt (seed sâu 61023) |
| `traffic::walkers::cross::tests::someone_pacing_before_a_blocked_crosswalk_turns_back` | 0,6 | chắn lỗi cũ | V04-04, dải sâu 105000: người nhích qua nhích lại giữa đường trước xe chắn hết vạch, xe chờ người, 240 giây |
| `traffic::walkers::cross::tests::people_waiting_at_the_kerb_do_not_keep_swapping_places` | 1,2 | chắn lỗi cũ | V04-09, `un_tac 131005`, `dong 131022`: hai người chờ ở một bờ đổi chỗ cho nhau mãi, đồng hồ chờ không chạy |
| `traffic::walkers::cross::tests::someone_who_turns_back_from_a_blocked_gap_walks_away_from_it` | 0,2 | chắn lỗi cũ | V04-09, `dong 151004`: hai người gặp nhau ở khe chỉ lọt một người, người quay lại chọn đúng phía vừa bị chặn, hai người và xe đang nhường đứng 240 giây |
| `traffic::walkers::cross::tests::a_bike_stops_for_someone_stuck_at_the_very_edge_of_the_kerb` | <0,1 | chắn lỗi cũ | V04-09, `130 210 250 83005`: người vừa lên bờ bị đám đông chặn sát mép, xe máy đi sát lề quẹt vào vai |
| `traffic::walkers::cross::tests::a_turning_bus_stops_for_someone_its_nose_would_sweep` | 0,3 | chắn lỗi cũ | V04-09, `130 210 250 151002`: mũi xe buýt đang rẽ quét qua người đứng sát bó vỉa |
| `traffic::walkers::cross::tests::someone_who_lands_beside_an_obstacle_still_gets_off_the_crossing` | 1 | chắn lỗi cũ | V04-04, `binh_thuong 131024`: lên bờ đúng chỗ có vật cản thì đứng mãi. Thử mọi ô như thế của tuyến đang chơi, với vật trên vỉa hè thật |
| `traffic::sim::tests::a_car_does_not_keep_an_older_grant_than_the_one_ahead` | 0,5 | chắn lỗi cũ | V04-01: chờ vòng tròn ở nút giao, DECISIONS "Ô tô, xe tải, xe buýt tự chạy" |
| `traffic::sim::tests::a_long_vehicle_swings_out_no_more_than_expected` | 0,1 | chắn lỗi cũ | V04-01: xe buýt vượt xe dừng giữa lúc đổi làn quẹt đuôi |
| `traffic::spawn::tests::random_numbers_follow_the_weights_and_the_seed` | <0,1 | yêu cầu | Mục 25: tỉ lệ loại xe; tất định theo seed |
| `traffic::spec::tests::nonsense_is_refused` | <0,1 | yêu cầu | Mục 49: file xe giao thông sai thì báo |
| `traffic::spec::tests::shipped_file_is_valid` | <0,1 | yêu cầu | V04-01: file đang dùng hợp lệ |
| `units::tests::converts_known_speeds` | <0,1 | yêu cầu | Mục 18: đơn vị SI, hiện km/h |
| `units::tests::round_trips_including_reverse` | <0,1 | yêu cầu | Mục 18: đơn vị |
| `update::archive::tests::dangerous_paths_reject_the_whole_archive` | <0,1 | yêu cầu | V01-14: gói có đường dẫn thoát ra ngoài |
| `update::archive::tests::extracts_package_content` | <0,1 | yêu cầu | V01-14: giải nén |
| `update::archive::tests::incomplete_or_broken_archive_is_reported` | <0,1 | yêu cầu | V01-14: gói thiếu, hỏng |
| `update::archive::tests::needs_free_space_before_writing` | <0,1 | yêu cầu | V01-14: thiếu chỗ đĩa |
| `update::archive::tests::symlinks_are_rejected` | <0,1 | yêu cầu | V01-14: gói có symlink |
| `update::checksum::tests::missing_or_malformed_line_is_no_checksum` | <0,1 | yêu cầu | V01-14: thiếu checksum thì không cài |
| `update::checksum::tests::reads_sha256sum_output` | <0,1 | yêu cầu | V01-14: đọc SHA256SUMS |
| `update::checksum::tests::verifies_file_content` | <0,1 | yêu cầu | V01-14: checksum sai thì từ chối |
| `update::install::tests::files_dropped_by_the_new_version_stay_known_to_the_uninstaller` | <0,1 | yêu cầu | V09-03 "gỡ sạch" sau khi tự cập nhật: file bản mới đã bỏ vẫn còn trong danh sách của bộ gỡ |
| `update::install::tests::foreign_folder_with_the_same_name_is_left_alone` | <0,1 | yêu cầu | V01-14: không xóa thư mục của người khác |
| `update::install::tests::interrupted_swap_keeps_the_old_files` | <0,1 | yêu cầu | V01-14: đứt giữa chừng vẫn còn bản cũ |
| `update::install::tests::last_run_is_reported_once_and_cleaned` | <0,1 | yêu cầu | V01-14: báo kết quả lần cập nhật trước |
| `update::install::tests::prepares_new_version_beside_the_game` | <0,1 | yêu cầu | V01-14: chuẩn bị bản mới |
| `update::install::tests::wrong_checksum_extracts_nothing` | <0,1 | yêu cầu | V01-14: checksum sai thì không giải nén |
| `update::release::tests::assets_must_exist_and_come_from_github` | <0,1 | yêu cầu | V01-14: nguồn tải |
| `update::release::tests::broken_answers_are_errors` | <0,1 | yêu cầu | V01-14: câu trả lời hỏng |
| `update::release::tests::drafts_and_prereleases_are_skipped` | <0,1 | yêu cầu | V01-14: bỏ bản nháp |
| `update::release::tests::newer_release_is_offered` | <0,1 | yêu cầu | V01-14 "mở bản cũ thì thấy báo có bản mới" |
| `update::release::tests::newest_of_a_list_wins` | <0,1 | yêu cầu | V01-14: chọn bản mới nhất |
| `update::release::tests::notes_become_short_plain_text` | <0,1 | yêu cầu | V01-14: ghi chú phát hành trong thẻ báo |
| `update::release::tests::versions_compare_as_numbers` | <0,1 | yêu cầu | V01-14: 0.10 mới hơn 0.9 |
| `update::source::tests::allows_only_github_over_https` | <0,1 | yêu cầu | V01-14: chỉ tải từ GitHub qua HTTPS |
| `update::source::tests::bad_source_is_reported` | <0,1 | yêu cầu | V01-14: file nguồn cập nhật sai |
| `update::source::tests::shipped_source_is_valid_and_points_to_github` | <0,1 | yêu cầu | V01-14: file đang dùng |
| `update::source::tests::test_origin_opens_one_local_port_only` | <0,1 | yêu cầu | V01-14: cửa cho máy chủ giả không mở rộng quá một cổng |
| `update::tests::full_disk_has_its_own_code` | <0,1 | yêu cầu | V01-14: đầy đĩa có câu báo riêng |
| `update::tests::progress_reports_fraction_and_cancel` | <0,1 | yêu cầu | V01-14: tiến độ, nút Hủy |
| `vehicle::body::tests::free_spin_keeps_energy` | <0,1 | yêu cầu | Mục 18: vật rắn |
| `vehicle::body::tests::lerp_meets_both_ends` | <0,1 | yêu cầu | V01-05: hình nội suy giữa hai nhịp |
| `vehicle::body::tests::yaw_turns_left` | <0,1 | yêu cầu | Mục 18: chiều quay |
| `vehicle::driveline::tests::converter_multiplies_torque_only_when_slipping` | <0,1 | yêu cầu | Mục 19: biến mô |
| `vehicle::driveline::tests::peak_power_matches_the_data_sheet` | <0,1 | yêu cầu | V02-06: công suất đúng số hãng |
| `vehicle::driveline::tests::selector_blocks_dangerous_moves` | <0,1 | yêu cầu | Mục 19: chặn chuyển số nguy hiểm |
| `vehicle::spec::tests::loads_shipped_vehicle` | <0,1 | yêu cầu | V01-05: file xe đang dùng hợp lệ |
| `vehicle::spec::tests::manual_version_is_the_same_car` | <0,1 | yêu cầu | V02-02: bản số sàn chỉ khác hộp số |
| `vehicle::spec::tests::rejects_bad_files` | <0,1 | yêu cầu | Mục 50: file xe sai thì báo |
| `vehicle::suspension::tests::damper_resists_both_ways_and_rebounds_firmer` | <0,1 | yêu cầu | V02-01, mục 18: giảm xóc |
| `vehicle::suspension::tests::force_rises_without_jumps_over_the_whole_travel` | <0,1 | yêu cầu | V02-01: hành trình treo |
| `vehicle::suspension::tests::holds_the_car_at_rest_height` | <0,1 | yêu cầu | V02-01: lò xo |
| `vehicle::tire::tests::braking_uses_up_cornering_grip` | <0,1 | yêu cầu | V02-01: lốp |
| `vehicle::tire::tests::combined_force_never_exceeds_grip` | <0,1 | yêu cầu | V02-01: lốp |
| `vehicle::tire::tests::grips_harder_along_than_across` | <0,1 | yêu cầu | V02-01: lốp |
| `vehicle::tire::tests::linear_at_small_slip` | <0,1 | yêu cầu | V02-01: lốp |

### `collision`

V01-05, V01-06, mục 18 "va chạm với vật thể". Cả file: 0,0 giây thật, 0,1 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `glancing_hit_slides_along_the_rail` | <0,1 | yêu cầu | Cà hộ lan thì trượt dọc theo |
| `head_on_crash_stops_and_bounces_at_any_speed` | <0,1 | yêu cầu | Đâm thẳng ở mọi tốc độ thì dừng |
| `never_climbs_on_top_of_the_rail` | <0,1 | yêu cầu | Không leo lên hộ lan |
| `steering_into_the_rail_never_gets_through` | <0,1 | yêu cầu | Không xuyên hộ lan |

### `driving`

V01-05 "tăng tốc, phanh, rẽ, lùi", V02-06, mục 18. Cả file: 0,1 giây thật, 0,5 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `abs_keeps_wheels_turning_and_steerable` | <0,1 | yêu cầu | Mục 18: ABS |
| `accelerates_like_the_reference_car` | <0,1 | yêu cầu | V02-06: 0-100 trong 6,8 ± 0,3 giây |
| `brakes_from_100_in_a_realistic_distance` | <0,1 | yêu cầu | V02-06: phanh 100-0 trong 35 ± 2 m |
| `burns_a_plausible_amount_of_fuel_and_stops_when_empty` | 0,1 | yêu cầu | Mục 37: nhiên liệu |
| `coasting_in_neutral_comes_to_a_complete_stop` | <0,1 | yêu cầu | Mục 18: thả trôi |
| `coasts_down_and_engine_braking_adds_drag` | 0,1 | yêu cầu | Mục 18: thả trôi, phanh động cơ |
| `does_not_hunt_between_gears` | 0,1 | yêu cầu | Mục 19: không lên xuống số liên tục |
| `falls_when_the_ground_ends_and_lands_again` | <0,1 | yêu cầu | Mục 18: mặt đường, tiếp xúc bánh |
| `follows_gentle_corner_but_slides_when_too_fast` | <0,1 | yêu cầu | Mục 18: vào cua nhanh thì mất bám |
| `reverses_and_steers_backwards` | <0,1 | yêu cầu | V01-05: lùi |
| `shifts_up_when_cruising_and_kicks_down` | <0,1 | yêu cầu | Mục 19: tăng số, giảm số, kickdown |
| `slope_pulls_the_car_and_brakes_hold_it` | <0,1 | yêu cầu | Mục 18: dốc; phanh tay, P giữ xe |
| `stays_straight_and_stable_at_high_speed` | <0,1 | yêu cầu | Mục 18: ổn định ở tốc độ cao |
| `steering_returns_to_center` | <0,1 | yêu cầu | Mục 18: trả lái |
| `survives_random_and_invalid_input` | 0,1 | yêu cầu | Mục 50: đầu vào bậy không làm hỏng mô phỏng |
| `turning_circle_matches_the_reference_car` | 0,1 | yêu cầu | Mục 18: bán kính quay đầu |

### `frame_rate`

V01-05 "kết quả giống nhau ở 30 và 120 FPS". Cả file: 0,1 giây thật, 0,1 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_very_long_frame_is_cut_short` | <0,1 | yêu cầu | Khung hình rất dài không làm xe nhảy |
| `render_pose_moves_smoothly_between_ticks` | <0,1 | yêu cầu | Hình vẽ mượt giữa hai nhịp |
| `same_result_at_any_frame_rate` | 0,1 | yêu cầu | Đúng câu **Xong khi** |

### `gearbox`

V02-02, V02-06, V02-07, mục 19. Cả file: 0,1 giây thật, 0,4 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `anti_stall_saves_a_dumped_clutch` | <0,1 | yêu cầu | Hỗ trợ chống chết máy |
| `auto_clutch_never_stalls` | <0,1 | yêu cầu | Hỗ trợ côn tự động |
| `auto_start_restarts_a_stalled_engine` | <0,1 | yêu cầu | Hỗ trợ tự nổ máy |
| `automatic_shifts_in_the_right_band` | <0,1 | yêu cầu | Tự động tăng số đúng dải vòng tua |
| `creeps_at_walking_speed` | <0,1 | yêu cầu | V02-06: bò 5-8 km/h ở D và R; đạp phanh thì đứng yên |
| `dangerous_selections_are_refused_while_moving` | <0,1 | yêu cầu | Bảo vệ hệ truyền động |
| `dumping_the_clutch_jerks_and_stalls` | <0,1 | yêu cầu | V02-02 "nhả côn nhanh thì chết máy" |
| `engine_brakes_harder_in_a_low_gear_of_the_automatic` | <0,1 | yêu cầu | Phanh động cơ |
| `first_gear_at_100_over_revs_and_skids` | <0,1 | yêu cầu | Vào số sai |
| `gears_grind_once_per_wrong_attempt` | <0,1 | yêu cầu | V02-07 "tiếng rít khi sang số sai": đúng một lần mỗi lần sai |
| `gears_need_the_clutch` | <0,1 | yêu cầu | Không đạp côn thì không vào số |
| `good_driver_reaches_100_about_as_fast_as_the_automatic` | <0,1 | yêu cầu | V02-06: xe số sàn cùng cỡ số đo |
| `good_start_moves_off` | <0,1 | yêu cầu | V02-02 "đề-pa đúng thì đi" |
| `hill_start_with_and_without_help` | <0,1 | yêu cầu | V02-07: đề-pa lên dốc |
| `ignition_goes_through_every_state` | <0,1 | yêu cầu | Nổ máy, tắt máy |
| `lower_gears_brake_harder` | <0,1 | yêu cầu | Phanh động cơ theo số |
| `manual_car_is_frame_rate_independent_and_survives_random_input` | 0,1 | yêu cầu | V01-05 cho xe số sàn |
| `manual_mode_of_the_automatic_holds_gears` | <0,1 | yêu cầu | Chế độ M |
| `rev_limiter_holds_the_engine` | <0,1 | yêu cầu | Giới hạn vòng tua |
| `reverse_is_blocked_while_rolling_forward` | <0,1 | yêu cầu | Bảo vệ hệ truyền động |
| `rolling_downhill_can_bump_start` | <0,1 | yêu cầu | Nổ máy bằng đà |
| `rolls_back_on_a_slope_unless_assisted` | <0,1 | yêu cầu | V02-07: tuột dốc khi không có hỗ trợ |
| `runs_dry_then_restarts_after_refuelling` | <0,1 | yêu cầu | Mục 37: hết xăng |
| `shifting_takes_time_and_drops_the_revs_smoothly` | <0,1 | yêu cầu | Thời gian sang số |
| `simple_gearbox_drives_like_an_automatic` | <0,1 | yêu cầu | Mức hỗ trợ đầy đủ |
| `slow_release_without_gas_creeps_away` | <0,1 | yêu cầu | Điểm bám côn |
| `stalled_car_stops_however_the_clutch_was_dumped` | 0,1 | chắn lỗi cũ | V02-06: xe chết máy rung bần bật thay vì dừng (commit "Solve the clutch with secant stiffness") |
| `stalls_when_braked_to_a_stop_in_gear_or_started_in_third` | <0,1 | yêu cầu | V02-02: chết máy |

### `law`

V05-02 "Đổi ngày trong game thì áp đúng bản luật của ngày đó", mục 29. Bảng thật và bảng nhỏ với văn bản bịa. Cả file: 0,1 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_day_before_the_table_has_no_answer` | <0,1 | yêu cầu | Ngày trước 01/01/2025: không có dữ liệu, không lấy bản khác |
| `a_new_document_applies_from_its_day_by_data_alone` | <0,1 | yêu cầu | Thêm văn bản chỉ bằng dữ liệu |
| `answers_depend_on_the_place_and_reject_unknown_words` | <0,1 | yêu cầu | Hỏi theo loại đường, loại xe; từ lạ thì báo |
| `bands_and_limits_must_not_clash` | <0,1 | yêu cầu | Công cụ kiểm: bậc chồng, hở, thiếu đầu; hai tốc độ mặc định xung đột |
| `dates_step_across_months_and_leap_years` | <0,1 | yêu cầu | Ngày trong bảng nối nhau qua tháng, năm nhuận |
| `distances_and_default_limits_follow_the_road` | <0,1 | yêu cầu | Khoảng cách theo tốc độ, tốc độ mặc định theo loại đường |
| `every_kind_of_bad_row_is_named` | <0,1 | yêu cầu | Công cụ kiểm: mỗi phép kiểm một ca âm, lỗi nêu `id` của dòng |
| `four_speeding_bands_at_their_edges` | <0,1 | yêu cầu | Bốn bậc vượt tốc độ ở biên 4, 5, 9, 10, 20, 21, 35, 36 km/h |
| `only_amended_points_change_with_the_decree` | <0,1 | yêu cầu | 14/08/2026 và 15/08/2026 chỉ khác ở điểm có `amendment` |
| `unverified_rows_never_carry_a_fine` | <0,1 | yêu cầu | Dòng chưa đối chiếu không kèm mức phạt |
| `versions_of_a_point_must_join` | <0,1 | yêu cầu | Công cụ kiểm: hai bản của một điểm chồng hoặc hở ngày |

### `lesson`

V06-01: bài tập là dữ liệu, mỗi mảnh điều kiện một ca nhỏ, mỗi bài một lượt đạt và một lượt trượt trên quỹ đạo dựng sẵn. Cả file: 0,0 giây thật.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_cone_counts_when_the_body_reaches_its_foot` | <0,1 | yêu cầu | Chạm cọc |
| `a_lesson_that_names_a_missing_stall_is_refused` | <0,1 | yêu cầu | Dữ liệu bài sai thì báo lỗi, không mở |
| `a_line_counts_by_the_body_and_says_which_side` | <0,1 | yêu cầu | Đè vạch, nói đúng phần xe |
| `clutch_control` | <0,1 | yêu cầu | Bài côn: đạt, trượt, tập lại |
| `direction_changes_ignore_a_small_rock_back` | <0,1 | yêu cầu | Số lần đổi tiến lùi |
| `every_lesson_file_opens_and_names_real_things` | <0,1 | yêu cầu | Mọi file bài mở được, chỉ tên vật có thật |
| `hill_start` | <0,1 | yêu cầu | Bài dốc: đạt, trượt, tập lại |
| `in_stall_needs_four_corners_a_straight_car_and_the_right_way_round` | <0,1 | yêu cầu | Xe nằm trong ô |
| `leaving_the_area_counts` | <0,1 | yêu cầu | Ra khỏi khu vực bài |
| `parallel_parking` | <0,1 | yêu cầu | Bài đỗ ngang: đạt, trượt, tập lại |
| `reversing_into_the_stall` | <0,1 | yêu cầu | Bài đỗ dọc: đạt, trượt, tập lại |
| `rollback_is_measured_from_the_furthest_point_and_not_in_reverse` | <0,1 | yêu cầu | Tụt dốc |
| `stalls_count_once_each` | <0,1 | yêu cầu | Chết máy |
| `still_and_parked_must_hold_together_long_enough` | <0,1 | yêu cầu | Đứng yên, về P hoặc kéo phanh tay đủ lâu |
| `the_course_must_be_done_in_order` | <0,1 | yêu cầu | Các chặng theo thứ tự |
| `time_runs_out` | <0,1 | yêu cầu | Hết giờ |
| `touching_a_parked_car_counts` | <0,1 | yêu cầu | Chạm xe đỗ |
| `turning_round_in_a_narrow_road` | <0,1 | yêu cầu | Bài quay đầu: đạt, trượt, tập lại |

### `road_errors`

V03-02, mục 49: sai dữ liệu thì báo đúng dòng và lý do, là điều kiện để "sửa file là đổi được đường". Cả file: 0,0 giây thật, 0,1 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `alignment_that_misses_its_node` | <0,1 | yêu cầu | Đường không tới nút |
| `grade_too_steep` | <0,1 | yêu cầu | Dốc quá mức |
| `kinked_join_and_curved_junction` | <0,1 | yêu cầu | Chỗ nối gãy |
| `lanes_that_do_not_connect` | <0,1 | yêu cầu | Làn không nối |
| `missing_node_is_an_open_segment` | <0,1 | yêu cầu | Đoạn hở |
| `overlapping_roads` | <0,1 | yêu cầu | Hai đường chồng nhau |
| `radius_too_small` | <0,1 | yêu cầu | Bán kính quá nhỏ |
| `routes_must_follow_the_lanes` | <0,1 | yêu cầu | Tuyến đi sai làn |
| `several_problems_at_once_in_line_order` | <0,1 | yêu cầu | Báo mọi lỗi một lần |
| `syntax_and_unknown_keys` | <0,1 | yêu cầu | Sai cú pháp, khóa lạ |
| `traffic_keys_in_the_wrong_place` | <0,1 | yêu cầu | V04-01: khóa giao thông đặt sai chỗ |

### `road_guidance`

V03-05 "rẽ sai thì GPS dẫn lại được đến đích", mục 33. Cả file: 0,4 giây thật, 0,6 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `choices_differ_and_reach_the_goal` | <0,1 | yêu cầu | Các đường khác tới đích |
| `dead_end_wrong_way_and_field` | <0,1 | yêu cầu | Ngõ cụt, ngược chiều, ngoài đường |
| `every_lane_gets_a_legal_route_or_a_clear_no` | 0,4 | yêu cầu | Từ mọi làn: có đường đúng luật hoặc nói không có |
| `following_the_route_counts_down_and_never_leaves` | 0,1 | yêu cầu | Đi đúng thì không báo lệch |
| `lane_binds_only_past_the_solid_line` | <0,1 | yêu cầu | Qua vạch liền thì làn quyết định hướng |
| `missed_exit_leads_to_the_next_one` | <0,1 | yêu cầu | Lỡ lối ra |
| `moves_of_the_route` | <0,1 | yêu cầu | Danh sách chỉ dẫn |
| `rerouting_time` | <0,1 | yêu cầu | Tìm lại đường đủ nhanh |
| `time_follows_the_speed_limits` | <0,1 | yêu cầu | Thời gian tới nơi |
| `turning_around_on_the_route_is_noticed` | <0,1 | yêu cầu | Quay đầu trên tuyến |
| `wrong_turn_at_the_crossroads` | <0,1 | yêu cầu | Rẽ sai ở ngã tư |

### `road_mesh`

V03-02 "sửa file dữ liệu là đổi được đường, không sửa code", mục 16. Cả file: 0,3 giây thật, 1,4 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_new_radius_moves_the_road` | 0,1 | yêu cầu | Đổi bán kính thì lưới đổi |
| `an_extra_lane_widens_the_road_and_the_lane_graph` | 0,1 | yêu cầu | Thêm làn thì lưới và đồ thị đổi |
| `bridges_leave_room_for_the_road_below` | 0,1 | yêu cầu | Tĩnh không cầu vượt |
| `collision_has_no_gap_on_the_seams` | 0,3 | yêu cầu | Không hở ở mối nối |
| `every_point_of_the_road_has_exactly_one_surface` | 0,2 | yêu cầu | Không chồng mặt, không thủng |
| `moving_a_junction_moves_its_arms` | <0,1 | yêu cầu | Dời nút thì các nhánh dời theo |
| `paint_lies_on_the_road` | 0,1 | yêu cầu | Vạch nằm trên mặt đường |
| `solid_cells_hold_every_triangle_once` | 0,2 | yêu cầu | V03-06: lưới va chạm chia ô đủ tam giác |
| `triangles_face_up_and_normals_are_unit` | 0,1 | yêu cầu | Mặt đường ngửa lên |

### `road_network`

V03-02, V03-05, mục 16. Cả file: 0,0 giây thật, 0,1 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `crossroads_connects_every_lane` | <0,1 | yêu cầu | Làn qua ngã tư |
| `junction_reports_its_kind` | <0,1 | yêu cầu | Loại nút |
| `locate_finds_segment_lane_and_speed` | <0,1 | yêu cầu | Định vị đoạn, làn, tốc độ |
| `locate_inside_a_junction_follows_the_turn` | <0,1 | yêu cầu | Định vị trong nút |
| `ramps_feed_the_auxiliary_lane` | <0,1 | yêu cầu | Nhập làn, tách làn |
| `route_line_is_smooth_and_lanes_follow_it` | <0,1 | yêu cầu | Đường gốc của tuyến mượt |
| `sample_expressway_keeps_its_shape` | <0,1 | yêu cầu | V01-06: cao tốc mẫu giữ nguyên hình khi chuyển sang dữ liệu |
| `shortest_route_and_recalculation` | <0,1 | yêu cầu | Tìm đường |
| `solid_line_before_the_stop_line` | <0,1 | yêu cầu | Vạch liền trước vạch dừng |
| `stop_lines_and_spots` | <0,1 | yêu cầu | Vạch dừng, chỗ đặt biển |

### `road_route`

V03-03 "lái được từ bãi đỗ đến lối ra", mục 14, 16. Cả file: 0,0 giây thật, 0,2 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_wrong_stall_or_two_starts_are_errors` | <0,1 | yêu cầu | Sai điểm xuất phát thì báo |
| `every_town_junction_is_lit_and_every_limit_has_a_sign` | <0,1 | yêu cầu | V03-04: nút trong phố có đèn, chỗ đổi tốc độ có biển |
| `overpass_clears_the_expressway_and_carries_no_slope` | <0,1 | yêu cầu | Cầu vượt |
| `route_card_is_complete` | <0,1 | yêu cầu | Mục 14: hồ sơ tuyến đủ trường |
| `route_has_every_part_of_the_trip` | <0,1 | yêu cầu | V03-03: đủ phố, đại lộ, ngoại thành, đường dẫn, cao tốc |
| `route_turns_where_the_trip_says` | <0,1 | yêu cầu | Rẽ đúng chỗ đã tả |
| `trip_starts_in_a_stall_facing_the_gate` | <0,1 | yêu cầu | Xuất phát trong ô đỗ |

### `save`

V03-07 "mở lại đúng vị trí và trạng thái xe", mục 44. Cả file: 0,2 giây thật, 0,4 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_car_that_does_not_fit_is_refused_and_left_alone` | <0,1 | yêu cầu | File của xe khác thì từ chối |
| `automatic_continues_exactly` | <0,1 | yêu cầu | Xe số tự động chạy tiếp trùng từng bit |
| `automatic_continues_exactly_from_any_moment` | 0,2 | yêu cầu | Lưu ở bất kỳ lúc nào |
| `golden_file_of_version_1_still_loads` | <0,1 | yêu cầu | File của bản đã phát hành vẫn mở được |
| `hand_brake_and_fuel_are_kept` | <0,1 | yêu cầu | Phanh tay, xăng |
| `lights_continue_as_they_were` | <0,1 | yêu cầu | Đèn |
| `manual_continues_exactly_with_the_clutch_half_way` | 0,1 | yêu cầu | Xe số sàn, côn đang nửa chừng |
| `manual_with_every_aid_continues_exactly` | <0,1 | yêu cầu | Xe số sàn đủ hỗ trợ |
| `saving_is_quick` | <0,1 | yêu cầu | Lưu không làm khựng |
| `stalled_engine_stays_stalled` | <0,1 | yêu cầu | Máy đang chết thì vẫn chết |

### `signs`

V03-04 "biển và đèn đúng vị trí", mục 28. Cả file: 0,2 giây thật, 0,3 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_reserved_place_without_a_code_is_fine` | <0,1 | chắn lỗi cũ | V03-04: chỗ chừa sẵn chưa có mã làm hỏng cả file (commit "Accept sign places without a code") |
| `crossing_ways_are_never_open_together` | 0,1 | yêu cầu | Hai hướng cắt nhau không cùng xanh |
| `every_road_file_passes` | <0,1 | yêu cầu | Mọi mạng đường đang có đều hợp lệ |
| `library_has_every_required_sign` | <0,1 | yêu cầu | Mục 28: đủ biển; V05-06: bốn mã mới đọc được, IE.474 không ở mũi tách |
| `library_problems_are_reported` | <0,1 | yêu cầu | Thư viện sai thì báo |
| `signal_data_problems` | <0,1 | yêu cầu | Đèn khai sai thì báo |
| `signalled_arm_without_stop_line` | <0,1 | yêu cầu | Nhánh có đèn phải có vạch dừng |
| `speed_sign_must_match_the_limit` | <0,1 | yêu cầu | Biển tốc độ khớp giới hạn thật; V05-06: R.306 khớp `min_kmh` |
| `unknown_codes` | <0,1 | yêu cầu | Mã lạ thì báo |

### `suspension`

V02-01 "test mục 18 phần treo và lốp đạt". Cả file: 0,2 giây thật, 0,5 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `brakes_from_50_and_longer_on_wet_road` | <0,1 | yêu cầu | Trượt trên đường ướt |
| `brakes_on_slopes` | <0,1 | yêu cầu | Phanh trên đường dốc |
| `changes_lane_at_120_without_spinning` | <0,1 | yêu cầu | Ổn định ở tốc độ cao |
| `climbs_steep_hills_until_the_front_tires_slip` | 0,1 | yêu cầu | Khả năng leo dốc |
| `cornering_leans_on_the_outer_wheels_until_the_tires_let_go` | <0,1 | yêu cầu | Chuyển tải khi vào cua |
| `drops_half_a_meter_and_settles` | <0,1 | yêu cầu | Treo tắt dao động |
| `goes_straight_with_hands_off` | <0,1 | yêu cầu | Ổn định khi đi thẳng |
| `hard_braking_dives_and_loads_the_front_axle` | <0,1 | yêu cầu | Phanh gấp dồn tải về trước |
| `rolls_over_a_curb_and_a_dip_smoothly` | <0,1 | yêu cầu | Hành trình treo |
| `stands_still_without_shaking` | <0,1 | yêu cầu | Đứng yên không rung |
| `starts_level_with_a_slope` | <0,1 | yêu cầu | Đặt xe trên dốc |
| `top_speed_is_near_the_reference_car` | 0,1 | yêu cầu | Tốc độ tối đa so với hãng |
| `tumbles_off_a_ledge_without_blowing_up` | <0,1 | yêu cầu | Mục 50: rơi khỏi gờ không ra số vô nghĩa |
| `violent_steering_at_120_does_not_roll_the_car` | <0,1 | yêu cầu | Không lật |
| `wet_corner_slides_earlier` | 0,2 | yêu cầu | Đường ướt trượt sớm hơn |

### `trace`

Bảng diễn biến để chỉnh thông số xe, chạy tay (`--ignored`), không chấm đạt hay hỏng. Cả file: 0,0 giây thật, 0,0 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `creeping` | - | hạ tầng | Bò |
| `full_braking` | - | hạ tầng | Phanh |
| `full_throttle` | - | hạ tầng | Tăng tốc |
| `to_top_speed` | - | hạ tầng | Tốc độ tối đa |

### `traffic`

V04-01, mục 25: mỗi ca một điều. Cả file: 2,3 giây thật, 8,6 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_crash_between_two_ticks_is_still_a_crash` | 0,3 | chắn lỗi cũ | V04-05: người chơi 60 km/h đâm vào đuôi xe đang chạy rồi bật ra giữa hai nhịp giao thông thì cú chạm không được ghi, xe kia chạy tiếp |
| `a_car_hit_by_the_player_stops_then_goes_on` | 0,2 | yêu cầu | Bị húc thì dừng rồi đi tiếp |
| `a_left_turn_waits_for_oncoming_traffic` | 0,4 | yêu cầu | Rẽ trái nhường xe đi thẳng |
| `a_left_turn_waits_for_the_player_coming_the_other_way` | 0,5 | yêu cầu | Rẽ trái nhường người chơi đi thẳng (V04-08 thêm: lỗi cấy cho thấy chưa bài nào giữ) |
| `does_not_enter_a_junction_it_cannot_leave` | 0,4 | yêu cầu | Đèn xanh mà bên kia nút hết chỗ thì đứng sau vạch, mục 25 Congestion handling (V04-08 thêm: lỗi cấy cho thấy chưa bài nào giữ) |
| `brakes_when_the_player_cuts_in` | 1,0 | yêu cầu | Bị cắt mặt thì phanh, không đâm |
| `does_not_cut_off_a_car_coming_up_in_the_next_lane` | 0,4 | yêu cầu | Đổi làn không cắt đầu |
| `filling_the_road_leaves_room_around_the_player` | 1,1 | yêu cầu | Mục 25: không sinh xe trước đầu xe người chơi |
| `follows_a_slower_car_at_a_safe_distance` | 0,2 | yêu cầu | Giữ khoảng cách |
| `goes_round_a_player_standing_in_one_of_two_lanes` | 0,5 | yêu cầu | Tránh vật cản |
| `merges_from_the_ramp_without_making_the_expressway_brake_hard` | 0,2 | yêu cầu | Nhập làn |
| `overtakes_and_returns_to_the_outer_lane` | 0,4 | yêu cầu | Vượt rồi về làn ngoài |
| `stops_behind_a_player_standing_in_the_only_lane` | 0,2 | yêu cầu | Dừng sau vật cản |
| `the_checker_sees_a_car_running_a_red_light` | 0,7 | hạ tầng | Ca âm: bộ kiểm thấy xe vượt đỏ |
| `the_checker_sees_a_locked_junction` | 0,6 | hạ tầng | Ca âm: bộ kiểm thấy nút bị khóa, xe kẹt |
| `the_checker_sees_two_cars_in_the_same_place` | 0,2 | hạ tầng | Ca âm: bộ kiểm thấy hai xe chồng nhau |
| `the_same_seed_gives_the_same_traffic_to_the_last_bit` | 2,5 | yêu cầu | Tất định theo seed: lỗi nào cũng chạy lại được |
| `waits_at_the_red_light_just_behind_the_line` | 0,4 | yêu cầu | Dừng đèn đỏ |

### `traffic_bikes`

V04-02 "xe máy đi chung với ô tô không xuyên nhau". Cả file: 3,7 giây thật, 11,4 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_car_that_waited_long_keeps_its_turn_behind_a_car_driving_away` | 0,3 | chắn lỗi cũ | Seed 9113: hai xe đầu làn tranh lượt mỗi nhịp, cả làn đứng mãi (commit 7c8fa6a) |
| `a_bus_does_not_start_passing_a_bike_just_before_a_bend` | 0,2 | chắn lỗi cũ | V04-09, `thu_nut_giao 80 120 0 119002`: xe buýt vượt xe máy đang chạy ngay trước khúc cong, ngang hàng thì mũi xe văng vào nó |
| `a_long_bus_does_not_swing_into_a_bike_beside_it` | 0,2 | chắn lỗi cũ | V04-09, seed 30000: xe buýt đi ngang hàng với xe máy, tới khúc cong thì mũi xe văng vào xe máy |
| `a_car_turning_right_lets_the_motorbike_beside_it_go_first` | 0,3 | yêu cầu | Ô tô rẽ phải nhường xe máy bên cạnh |
| `bunches_up_at_the_red_light_then_leaves_before_the_cars` | 0,3 | yêu cầu | Xe máy dồn lên vạch, đi trước |
| `does_not_turn_left_across_a_player_riding_beside_it` | 0,3 | chắn lỗi cũ | V04-03: xe máy đi bên phải người chơi rồi rẽ trái cắt đầu xe họ, gặp khi lái hết tuyến |
| `does_not_slip_in_on_the_right_of_a_car_about_to_turn_right` | 0,6 | yêu cầu | Không chui vào bên phải xe sắp rẽ phải |
| `filters_up_to_the_line_between_standing_cars_but_not_through_a_tight_gap` | 1,1 | yêu cầu | Luồn giữa xe đứng, khe hẹp thì thôi |
| `keeps_station_beside_a_moving_car_without_either_braking` | 0,3 | yêu cầu | Đi song song không phanh vô cớ |
| `notices_the_player_clipping_the_tail_of_a_passing_motorbike` | 0,6 | chắn lỗi cũ | V04-02: xe máy đi 0,5 m mỗi nhịp mà dài 1,9 m, húc trúng đuôi từng không được báo |
| `passes_a_crawling_car_only_where_the_lane_leaves_room` | 0,6 | yêu cầu | Vượt khi đủ chỗ |
| `records_a_motorbike_in_the_blind_spot_once` | 0,8 | yêu cầu | Báo xe máy trong điểm mù |
| `slows_behind_a_player_hugging_the_kerb` | 0,3 | yêu cầu | Người chơi đi sát lề |
| `the_checker_sees_a_lane_change_without_a_signal` | 1,1 | hạ tầng | Ca âm: bộ kiểm thấy đổi làn không xi nhan |
| `the_checker_sees_narrow_boxes_touching` | 1,1 | hạ tầng | Ca âm: bộ kiểm thấy xe máy chạm ô tô |
| `does_not_drift_into_a_player_beside_it` | 0,2 | chắn lỗi cũ | V04-04: xe máy muốn rẽ trái không thấy người chơi chạy ngang hàng ở giữa làn bên nên lấn vào |
| `the_same_seed_gives_the_same_motorbikes_to_the_last_bit` | 3,7 | yêu cầu | Tất định theo seed |
| `turns_left_from_the_kerb_by_drifting_across_in_time` | 0,3 | yêu cầu | Rẽ trái từ sát lề |

### `traffic_cost`

Phép đo của V04-04, không phải bài kiểm: `COST="mới" cargo test --locked -p carsml-core --test traffic_cost -- --ignored --nocapture`.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `cost_of_a_tick` | - | hạ tầng | Thời gian mỗi nhịp với 200, 1000, 3000 xe trên lưới phố sinh tự động |

### `traffic_flow`

V04-04: xe vào ra ở chỗ khuất, ba vùng cập nhật, các mức mật độ. Cả file: khoảng 2,8 giây thật, 9 giây CPU. Ngân sách 35: 9 tới 14 giây CPU lúc máy rảnh, 16 lúc tải 50, lấy gấp đôi số lúc bận
(V04-12; trước đó file này chưa có dòng nên ăn ngân sách mặc định 10 giây).

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_level_fills_each_region_as_its_table_says` | 0,9 | yêu cầu | Mục 26: mỗi mức cho đúng số xe của bảng ở từng loại đường và khu |
| `everyone_starts_slow_enough_to_stop_behind_the_one_ahead` | 1,2 | chắn lỗi cũ | V04-04, dải sâu 83000: xe xếp sẵn chạy quá nhanh sau xe phải dừng ở vạch, đè nhau ở giây 1,5 |
| `a_watched_dead_end_keeps_its_cars_until_the_player_leaves` | 0,1 | yêu cầu | Đứng ở ngã tư nhìn cuối phố ngang: xe chờ, không biến mất trước mắt |
| `changing_the_level_adds_and_removes_only_out_of_sight` | 3,0 | yêu cầu | Đổi mức mười lần khi đang chạy: không xe nào hiện ra hay biến mất ở chỗ thấy được, số xe về đúng mức mới |
| `changing_zones_moves_nothing` | 2,3 | yêu cầu | Đổi vùng cập nhật không làm xe nhảy chỗ, nhảy tốc độ, chồng nhau hay vượt đỏ |
| `the_same_drive_gives_the_same_traffic_to_the_last_bit` | 1,6 | yêu cầu | Tất định theo seed và đường đi của người chơi, kể cả khi đổi mức |
| `a_saved_moment_goes_on_to_the_last_bit` | 1,5 | yêu cầu | V04-05, Việc 1: ảnh chụp cả dòng xe nạp vào chỗ khác thì chạy tiếp đúng từng bit |

### `traffic_long`

v0.4 "chạy 30 phút không kẹt vĩnh viễn, không xuyên nhau", V04-01, V04-02. Mỗi lượt xét mọi nhịp: xe chồng nhau, vượt đỏ, nhảy chỗ, quay đầu, quá tốc độ, đổi làn không xi nhan, kẹt. Cả file: 54,9 giây thật, 93 giây CPU (V04-12; ngân sách 190).

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `deep` | - | hạ tầng | Tầng sâu, chạy tay: `scripts/test-deep.sh traffic`. Mật độ ngoài mức game và nhiều seed nằm ở đây |
| `long::junctions` | 6,8 | yêu cầu | 30 phút ở mạng thử có pha rẽ trái riêng, 30 ô tô và 45 xe máy. Dài vì ticket đòi 30 phút |
| `long::no_lights` | 5,1 | yêu cầu | 30 phút ở mạng thử không có đèn, 35 ô tô và 50 xe máy |
| `long::player_parked_elsewhere_on_the_route` | 6,1 | yêu cầu | Mục 25 tránh vật cản: người chơi dừng bừa, 10 chỗ, mật độ game |
| `long::player_parked_in_the_test_junctions` | 5,1 | yêu cầu | Như trên, 20 chỗ ở mạng thử có đèn |
| `long::player_parked_on_the_route` | 6,1 | yêu cầu | Như trên, 10 chỗ khác trên tuyến đang chơi |
| `long::player_parked_where_no_lights_are` | 4,1 | yêu cầu | Như trên, 20 chỗ ở mạng thử không đèn |
| `long::playing_route_at_the_usual_level` | 53 | yêu cầu | V04-04: 30 phút ở mức Bình thường, có 150 người đi bộ (V04-03 "tránh xe, không đi xuyên vật") và người chơi giả lái dọc tuyến để xe thật sự vào, ra và đổi vùng; không xe nào hiện ra hay biến mất ở chỗ thấy được. Thay cho hai lượt 90 ô tô, 130 xe máy, lượt 15 phút "gấp rưỡi" cũ và lượt có người đi bộ của V04-03. Lượt Giờ cao điểm (102 giây) chuyển sang tầng sâu (V04-12), nơi mức ấy có 10 seed mỗi dải |
| `one_run` | - | hạ tầng | Tầng sâu: chạy lại đúng một lượt, `scripts/test-deep.sh one` |
| `paths_join_without_a_step` | 0,6 | yêu cầu | Mục 25 "không đổi làn tức thời": đường chạy nối liền nhau |
| `stuck_is_longer_than_three_light_cycles` | <0,1 | hạ tầng | Giữ định nghĩa "kẹt vĩnh viễn" đúng khi đổi chu kỳ đèn |

### `traffic_scenarios`

V04-05, tình huống bất ngờ. Người lái máy trong `traffic_common/scenes.rs` chạy bằng tốc độ giới hạn và chậm 1 giây mới phanh.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `every_case_is_dangerous_and_can_be_handled` | 3 | yêu cầu | Xong khi: mỗi cách diễn ra, người lái cẩn thận thoát được, không phản ứng thì va chạm. Một seed; 20 seed ở tầng sâu |
| `each_of_the_four_comes_by_itself` | 12 | yêu cầu | Xong khi: cả bốn tự xảy ra khi chơi. Lái đi lái lại một đoạn tới khi có, không ép |
| `comes_by_itself_and_not_too_often` | 5 | yêu cầu | Việc 5: cách nhau ít nhất hai phút, không hai cái cùng lúc, tắt được |
| `a_scenario_repeats_and_survives_saving_halfway` | 3 | yêu cầu | Xong khi: tái hiện bằng seed; Việc 1: lưu giữa tình huống rồi chạy tiếp như cũ |
| `can_be_handled_after_a_hard_start_from_a_standstill` | 3 | chắn lỗi cũ | Việc 3, 5: gọi bằng `--scenario`, người chơi đề-pa mạnh: mọi cách đều diễn ra và tránh được; trước khi phép tính "còn kịp" xét gia tốc thì `cat_dau` trong game không tránh được |
| `refuses_what_the_player_could_not_avoid` | 0,3 | yêu cầu | Việc 3: không thể tránh thì không bắt đầu |
| `cars_go_round_a_broken_down_car` | 4 | yêu cầu | Việc 2: xe sau đổi làn vòng qua xe hỏng, không kẹt mãi |
| `waits_for_what_the_player_does` | 0,3 | yêu cầu | Việc 1: điều kiện theo việc người chơi làm |
| `four_scenarios_with_two_places_each` | <0,1 | yêu cầu | Việc 2: mỗi tình huống ít nhất hai chỗ |
| `the_brake_in_the_sum_is_one_the_real_car_has` | <0,1 | yêu cầu | Việc 3: mức phanh dùng để tính không lạc quan hơn xe trong game |
| `actors_brake_within_their_grip` | <0,1 | yêu cầu | Việc 2: xe diễn phanh trong giới hạn của nó |
| `bad_data_is_refused` | <0,1 | yêu cầu | Mục 49; thời tiết ghi vào thì báo chưa có |
| `deep_twenty_seeds_each` | - | hạ tầng | Tầng sâu: `scripts/test-deep.sh scenarios` |

### `traffic_walkers`

V04-03 "người sang đường tránh xe, không đi xuyên vật"; mục 25, 27. Mỗi ca một điều, trên mạng không có xe nào ngoài xe bài thử đặt. Cả file: 3,8 giây thật. Ngân sách 50: 12 tới 14 giây CPU lúc máy rảnh, 24
lúc tải 48, lấy gấp đôi số lúc bận (V04-12).

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `a_touch_is_recorded_and_the_person_goes_back_to_the_kerb` | <1 | yêu cầu | Mục 27: chạm người thì ghi đúng một sự kiện, người đứng lại rồi về bờ, không kết luận lỗi |
| `a_crowded_corner_does_not_spill_onto_the_road` | 2 | chắn lỗi cũ | Góc phố quá đông: người vừa qua tới bờ lách qua lách lại, chân từng thò xuống lòng đường lúc xe xanh |
| `a_knot_on_the_kerb_comes_undone` | <1 | chắn lỗi cũ | "Không kẹt": bốn người lên bờ sát nhau ở chỗ hẹp cạnh cột từng khóa nhau hơn 240 giây (seed sâu 43022) |
| `someone_cut_off_by_a_standing_player_does_not_wait_forever` | <1 | chắn lỗi cũ | "Không kẹt": xe người chơi dừng sát trước mặt người đang qua đường mà nhường, hai bên từng đợi nhau hơn 300 giây; người phải vòng qua đầu xe, hay quay về bờ khi xe chắn hết vạch |
| `cars_ignore_someone_standing_on_the_sidewalk` | <1 | yêu cầu | Xe không phanh vì người đứng trên vỉa hè |
| `cars_stop_for_someone_waiting_where_no_lights_are` | <1 | yêu cầu | Vạch không đèn: xe nhường người chờ |
| `nobody_appears_or_vanishes_near_the_player` | <1 | yêu cầu | Không ai hiện ra, biến mất trong 60 m quanh người chơi |
| `nobody_steps_out_in_front_of_a_rushing_player` | <1 | yêu cầu | Người chờ cho xe người chơi đang lao tới đi qua |
| `nobody_walks_into_a_player_on_the_sidewalk` | <1 | chắn lỗi cũ | Xe người chơi ra khỏi bãi băng qua vỉa hè: người từng bước vào sườn xe; xe đỗ đó thì đi vòng |
| `people_step_aside_for_each_other_and_for_posts` | <1 | yêu cầu | Hai người ngược chiều, và cột chắn giữa vỉa hè |
| `same_seed_same_people` | 1 | yêu cầu | Tất định theo seed |
| `the_checker_catches_every_fault` | 1 | hạ tầng | Ca âm: bộ kiểm `Crowd` bắt được cả tám loại lỗi |
| `the_playing_route_has_people` | <1 | yêu cầu | File mạng đường có khai số người, và chỉ ở khu có vỉa hè |
| `turning_cars_yield_to_people_on_the_side_road` | <1 | yêu cầu | Xe rẽ nhường người đang qua nhánh nó rẽ vào |
| `waits_for_the_light_then_crosses` | <1 | yêu cầu | Đợi đèn rồi mới qua |
| `walks_round_a_player_standing_on_the_crosswalk` | <1 | yêu cầu | Người chơi đè lên một phần vạch thì đi vòng |

### `carsml_godot`

Test trong `crates/godot`: V04-06 "sáng đèn phanh lúc phanh, nháy xi nhan trước khi đổi làn". Cả file: 0,0 giây thật, 0,0 giây CPU.

| Bài | Giây | Loại | Bảo vệ |
|---|---|---|---|
| `traffic_lamps::tests::a_broken_down_car_blinks_both_sides_together` | <0,1 | yêu cầu | V04-05: xe hỏng nháy cả hai xi nhan cùng lúc |
| `traffic_lamps::tests::brake_lamp_lights_at_once_and_goes_out_after_the_hold` | <0,1 | yêu cầu | Đèn phanh sáng ngay |
| `traffic_lamps::tests::changing_sides_and_leaving_cars` | <0,1 | yêu cầu | Xi nhan đổi bên, xe rời mạng |
| `traffic_lamps::tests::dabbing_the_pedal_in_a_queue_does_not_flicker` | <0,1 | yêu cầu | Nhích trong hàng chờ không nhấp nháy |
| `traffic_lamps::tests::lifting_off_the_throttle_is_not_braking` | <0,1 | yêu cầu | Nhả ga không phải phanh |
| `traffic_lamps::tests::signals_blink_at_the_shared_rate_on_the_right_side` | <0,1 | yêu cầu | Xi nhan đúng bên, đúng nhịp |
| `traffic_lamps::tests::standing_keeps_the_brake_lamp_on_from_the_first_tick` | <0,1 | yêu cầu | Đứng yên thì đèn phanh sáng |

## Bản Windows, đóng gói, cập nhật, script

Các bước này nằm ngoài bảng `scripts/tests/godot.txt`, chạy trong container docker nên chỉ có giây đồng hồ. Thời gian lấy từ hai lần chạy
`build-all.sh`.

| Bước | Giây thật | Loại | Bảo vệ | Quyết định |
|---|---|---|---|---|
| `cargo fmt`, `clippy` | <1 | hạ tầng | Mã sạch | Giữ |
| Chỉ `frame_limit.gd` gán `Engine.max_fps` | 0 | chắn lỗi cũ | V01-16: có hai nơi cùng gán thì giới hạn FPS sai | Giữ |
| `draw_atlas.py --check` | 1 | yêu cầu | V04-07 chữ trên biển đủ dấu, không chạm mép ô; ảnh khớp mã | Giữ |
| So `docs/tests.md` với các bài | 1 | hạ tầng | V04-08: bài nào cũng phải ghi nó bảo vệ yêu cầu nào | Mới |
| `test-clean-worktrees.sh` | 2 | yêu cầu | V02-10: chỉ dọn worktree đã gộp, không đụng `.scratch/` | Giữ, toàn ca âm |
| `test-shoot.sh` | 3 | yêu cầu | V02-09 "hai script trả mã lỗi đúng khi thiếu kết quả" | Giữ, toàn ca âm |
| `test-runner.sh` | 4 | hạ tầng | V04-08: bài hỏng, treo, im lặng, có cảnh báo lạ đều bị bộ chạy test báo | Mới |
| `build-windows.sh` | 13 | yêu cầu | V01-01 "bản Windows xuất ra được" | Giữ |
| `test-windows.sh`: smoke, `route`, `gpu-logic`, `gpu-relaunch`, menu `write` `read` `buttons` `broken` `safe` `fps`, game mở thường | 39 | yêu cầu | V01-01 "mở được bằng Wine", V01-11, V01-16. Lặp lại vài bài Linux là cố ý: DLL và Wine là bản khác | Giữ |
| `test-update.sh`: cập nhật đúng; checksum sai; gói có đường dẫn thoát; đầy đĩa; JSON hỏng; mất mạng; quay lui; bản cài bằng bộ cài tự cập nhật rồi gỡ | 140 | yêu cầu | V01-14 đúng câu **Xong khi**, kèm "tắt mạng thì game vẫn vào được"; V09-03 "gỡ sạch" | Giữ, không bỏ ca âm nào |
| `test-update.sh --released <ZIP>...` | chạy tay | yêu cầu | V09-03: bản đã phát hành đọc được `SHA256SUMS` có thêm dòng của bộ cài và cập nhật được | Ngoài `build-all.sh` vì cần ZIP tải từ GitHub |
| `test-installer.sh`: cài lặng vào thư mục có dấu cách và chữ Việt, so với ZIP, smoke test, cài đè, gỡ giữ và xóa dữ liệu; file riêng còn nguyên; các ca từ chối; dữ liệu máy dựng | 46 | yêu cầu | V09-03 "Cài và gỡ sạch" | Mới, toàn bộ bằng Wine |
| Rà mọi log của lần chạy | 0 | yêu cầu | V02-09 "không còn cảnh báo trong log" | Giữ |
| `test-package.sh`: ZIP, checksum, version, model, đường dẫn máy dựng, lái hết tuyến, bộ cài, tự cập nhật, cập nhật rồi gỡ; ca âm | chạy lúc phát hành | yêu cầu | V01-12, V01-14, V02-12, V09-03 | Giữ, ngoài `build-all.sh` vì cần `game/models/` |
| `test-update-live.sh` | chạy sau phát hành | yêu cầu | V01-14 qua HTTPS thật | Giữ, ngoài `build-all.sh` vì cần mạng và một bản đã phát hành |
| `test-deep.sh traffic` | 6 phút | hạ tầng | Dò ca hiếm của luật chạy | Tầng sâu, chạy tay |
| `test-open-leave.sh` | 200 lượt khoảng 9 phút, chạy tay | yêu cầu | V04-10, V04-13: mở và rời cảnh lái 200 lượt trong lúc luồng phụ đang dựng, không sập, log sạch | Chạy khi sửa `world/stream.gd` hay mã chạy ở luồng phụ |
| `benchmark.sh`, `shoot-menus.sh`, `tools/shoot.sh`, `record_car_audio.sh` | chạy tay, cần GPU | yêu cầu | Số đo FPS và ảnh mà ticket đòi (V01-03, V01-04, V01-15, V03-01, V03-06, V04-06) | Giữ, chạy tay |

## Đã gộp, rút hoặc chuyển tầng ở V04-08

Mỗi điều kiện của bài cũ đang nằm ở đâu. Lỗi cấy để chứng minh: `.scratch/V04-08/report.md` lúc làm ticket, tóm tắt trong [DECISIONS](../DECISIONS.md).

| Bài cũ | Loại | Giờ nằm ở |
|---|---|---|
| `traffic_long`: 33 lượt 30 phút, 11 mật độ, ba seed | vượt yêu cầu | Ticket đòi 30 phút không va chạm, không kẹt; không đòi mật độ ngoài game hay chạy riêng ô tô. Còn 4 lượt 30 phút và 1 lượt 15 phút; mọi mật độ cũ vẫn ở `deep` |
| `traffic_long`: xe đứng quá 60 giây (`Event::Stuck`) là hỏng | vượt yêu cầu | Ticket đòi "không kẹt vĩnh viễn". Hỏng khi đứng 240 giây; đứng quá 60 giây thì in "đáng xem" |
| `traffic a_player_parked_anywhere_is_never_hit`: 6 lượt 20 phút, tới 150 ô tô | vượt yêu cầu | `traffic_long`, bốn bài `long::player_parked_*`, mật độ game, vẫn 20 chỗ dừng mỗi mạng |
| `driving creeps_from_standstill_and_brake_holds_it` | trùng | `gearbox creeps_at_walking_speed`: cùng 5-8 km/h ở D, thêm R; thêm câu "đạp phanh thì đứng yên" |
| `gearbox kickdown_drops_several_gears` | trùng | `driving shifts_up_when_cruising_and_kicks_down`: từ số 7 trở lên xuống số 4 trở xuống, trên 3500 vòng/phút |
| `drive-hnhp_hit` | gộp | Cuối `drive-hnhp_queue`, nguyên mọi điều kiện |
| `drive-hnhp_posts` | gộp, mật độ vượt yêu cầu | Cuối `drive-hnhp_scene`: vẫn quét mọi loại xe qua mọi đường rẽ, vẫn có ca âm; dòng xe 90 và 130 thay cho 150 và 120, 10 phút thay cho 20 |
| `drive-stream_levels` | gộp | Cuối `drive-stream_rebuild`, nguyên mọi điều kiện |
| `drive-stream_trip` | trùng | `drive-hnhp_trip`, phần cao tốc: tìm thấy chuyến, đúng chỗ, bốn bánh chạm đất, chỉ có đoạn quanh xe |

## Từ ticket tới bài test

Mỗi dòng **Xong khi** của ticket đã xong, và bài kiểm nó. "Chưa có test" là kiểm bằng ảnh, bằng tay hoặc do chủ dự án.

| Ticket | Xong khi | Bài kiểm |
|---|---|---|
| V00-01, V00-02 | Bản mới trên `main`; công cụ chạy được | Chưa có test cho tài liệu; `check-environment.sh` kiểm công cụ |
| V00-03 | Ảnh chụp 4 góc và số đo FPS | Chưa có test: ảnh và số đo làm một lần |
| V01-01 | Hàm Rust chạy trong Godot; bản Windows mở được bằng Wine | `smoke-linux`; `build-windows.sh`, `test-windows.sh` |
| V01-02 | Một lệnh build và test từ clone mới | `build-all.sh` chạy ở clone mới, không có `game/models/`: làm tay trước khi báo xong |
| V01-03 | Ảnh cận cảnh xe không móp, thủng | Chưa có test: xem ảnh `tools/shoot.sh close` |
| V01-04 | Từ 60 FPS với ba gương; hình trong gương đúng | `benchmark.sh` chạy tay (cần GPU). Hình trong gương: chưa có test, xem ảnh |
| V01-05 | Tăng tốc, phanh, rẽ, lùi; giống nhau ở 30 và 120 FPS | `driving`, `frame_rate`, `collision` |
| V01-06 | Đi từ đầu đến cuối không rơi, không vướng vật vô hình | `drive-route`, `drive-crash` |
| V01-07 | Số trên đồng hồ khớp lõi | `gauges` |
| V01-08 | Mọi phím hoạt động và có trong bảng hướng dẫn | `drive-controls`, `drive-keys` |
| V01-09 | Đổi góc không giật, camera ngoài không xuyên vật | `drive-camera` |
| V01-10 | Nghe đúng khi nổ máy, tăng tốc, phanh gấp; nguồn ghi trong `CREDITS.md` | `car-audio`, `gauges`; bản thu đo bằng `record_car_audio.sh`. Nghe bằng tai và `CREDITS.md`: chưa có test |
| V01-11 | Giữ cài đặt; không nút nào chết | `menu-write` rồi `menu-read`; `menu-buttons` |
| V01-12 | Tải ZIP, giải nén, mở được game | `test-package.sh` |
| V01-13, V02-11, V03-08 | Chủ dự án chơi thử | Không phải việc của test |
| V01-14 | Thấy bản mới, cập nhật xong đúng version; tắt mạng vẫn vào được | `menu-offer`, `menu-update`, `test-update.sh`, `test-update-live.sh` |
| V01-15 | Ảnh đầu, đuôi xe không còn dáng của hãng | Chưa có test: xem ảnh |
| V01-16 | Đúng tên card rời; FPS không vượt tần số màn hình | `gpu-logic`, `gpu-relaunch`, `gpu-cap`, `menu-fps`, `plain-game`. Task Manager trên laptop thật: chủ dự án xem |
| V02-01 | Test mục 18 phần treo và lốp | `suspension`, `drive-brake` |
| V02-02 | Đề-pa đúng thì đi, nhả côn nhanh thì chết máy | `gearbox good_start_moves_off`, `dumping_the_clutch_jerks_and_stalls`; `drive-manual_keys`, `drive-manual` |
| V02-03 | Đèn chiếu sáng thật và báo đúng trên táp-lô | `drive-lights` |
| V02-04 | Đổi đúng góc nhìn và giữ sau khi mở lại | `drive-camera`; `menu-write` rồi `menu-read` |
| V02-05 | Lái hết đoạn mẫu bằng tay cầm | `drive-gamepad`, `drive-gamepad_parts`, `menu-controls`. Tay cầm thật: chưa có test |
| V02-06 | 0-100, phanh 100-0, bò 5-8 km/h | `driving accelerates_like_the_reference_car`, `brakes_from_100_in_a_realistic_distance`; `gearbox creeps_at_walking_speed` |
| V02-07 | Tiếng vào số, nghiến số; cần số đúng ô; đề-pa lên dốc | `drive-shifter`, `drive-hill`, `gearbox gears_grind_once_per_wrong_attempt` |
| V02-08 | Lái hết tuyến ở camera sau xe, không nằm trong vật cản; đọc được tốc độ và số | `drive-chase`, `drive-chase_blocks` |
| V02-09 | Log không còn cảnh báo; script trả mã lỗi đúng; F3 không che logo | Bước rà log của `build-all.sh`, `test-shoot.sh`; `drive-stream_quit`. Ảnh F3: chưa có test |
| V02-10 | `clean-worktrees.sh` chỉ dọn chỗ đã gộp | `test-clean-worktrees.sh` |
| V02-12 | Gói không có đường dẫn máy dựng | `test-package.sh`, có ca âm |
| V03-01 | Ảnh cùng không khí `concept-01.png` | Chưa có test cho không khí; `drive-town`, `drive-town_drive` kiểm phố dựng đúng |
| V03-02 | Sửa file dữ liệu là đổi được đường | `road_mesh a_new_radius_moves_the_road`, `moving_a_junction_moves_its_arms`, `an_extra_lane_widens_the_road_and_the_lane_graph`; `road_errors`; `drive-net_*` |
| V03-03 | Lái từ bãi đỗ đến lối ra | `drive-hnhp_drive`, `drive-hnhp_scene`, `drive-hnhp_seams`, `road_route` |
| V03-04 | Biển và đèn đúng vị trí, nhìn rõ từ ghế lái | `drive-hnhp_signs`, `drive-signs`, `signs` |
| V03-05 | Rẽ sai thì GPS dẫn lại được đến đích | `drive-hnhp_guide`, `drive-guide_wrong_turn`, `drive-guide_missed_exit`, `road_guidance` |
| V03-06 | Đi hết tuyến không khựng khi tải; có số đo FPS từng mức | `drive-stream_fast`, `drive-stream_lanes`, `drive-stream_rebuild`. FPS: `benchmark.sh` chạy tay |
| V03-07 | Thoát giữa đường, mở lại đúng vị trí và trạng thái xe | `drive-trip`, `drive-hnhp_trip`, `drive-net_trip`, `menu-trip` rồi `menu-trip_back`, `save` |
| V04-01 | 30 phút không va chạm hoặc kẹt | `traffic_long long::*`; trong cảnh thật: `drive-hnhp_traffic`, `drive-hnhp_queue` |
| V04-02 | Xe máy và ô tô không xuyên nhau | `traffic_long long::*`, `traffic_bikes`; `drive-hnhp_traffic` |
| V04-03 | Người sang đường tránh xe, không đi xuyên vật | `traffic_long long::playing_route_at_the_usual_level`, `traffic_walkers`; trong cảnh thật: `drive-hnhp_traffic`, `drive-hnhp_queue`, `drive-hnhp_scene`; ảnh: `tools/shoot.sh traffic` |
| V04-04 | Không thấy xe hiện ra, biến mất trước mặt; có số đo FPS từng mức | `traffic_flow`, `traffic_long long::playing_route_at_the_usual_level`, `drive-hnhp_traffic`, `drive-hnhp_queue`, `drive-hnhp_scene`, `menu-*`. FPS: `benchmark.sh --density` chạy tay |
| V04-05 | Mỗi tình huống gọi ra được và có cách xử lý an toàn | `traffic_scenarios`, `drive-hnhp_scenarios`; tự xảy ra trong chuyến thường: `drive-hnhp_traffic`; bật trong lượt 30 phút: `traffic_long`; chạy tay: `scripts/test-deep.sh scenarios`; ảnh: `tools/shoot.sh scenario` |
| V04-06 | Ảnh thấy đèn phanh, xi nhan, đèn tối | `drive-hnhp_lamps`, `carsml_godot`; ảnh: `tools/shoot.sh traffic` |
| V04-11 | HUD lúc lái: thẻ phím, giới hạn, cảnh báo, phím bật tắt | `drive-hnhp_hud`, `drive-controls`, `drive-gamepad_parts`; ảnh: `tools/shoot.sh hud` |
| V04-07 | Đâm từng loại cột, cây đều dừng; biển đủ dấu; ba chỗ trống có biển | `drive-poles`, `drive-poles_ct`; `draw_atlas.py --check`; `drive-hnhp_signs` |
| V05-02 | Đổi ngày trong game thì áp đúng bản luật của ngày đó | `law`, `menu-law`; `menu-write` rồi `menu-read` (giữ ngày khi tắt mở game) |
| V05-06 | Bốn biển có trong thư viện và đứng đúng chỗ; IE.474 theo Điều 47.25; đọc được từ ghế lái | `signs`; `drive-hnhp_signs`; `draw_atlas.py --check`; ảnh: `tools/shoot.sh signs` |
| V09-03 | Cài và gỡ sạch; save hỏng không làm game sập | `test-installer.sh`, `test-update.sh` (ca `installed`), `test-package.sh`; `menu-damaged`, `menu-broken`, `menu-trip_back`. Windows thật: chưa có test |
| V06-04 | Kiểm tra bằng thiết bị giả lập | `drive-wheel`, `drive-wheel_parts`, `menu-controls`, `menu-layout`. Thiết bị thật: chưa có test |
| V04-08 | Bảng này, ba tầng, không mất lớp bảo vệ | `test-runner.sh`, bước so `docs/tests.md` |
| V04-10 | Test đỏ với mã cũ; mở và rời cảnh lái 200 lượt không sập | `kit-threads`; 200 lượt chạy tay: `scripts/test-open-leave.sh` |
| V04-13 | Test đỏ với mã cũ; `menu-routes` 100 lượt liền, mở và rời cảnh lái 200 lượt liền không sập | `first-run-threads`; chạy tay: `menu-routes` lặp 100 lần, `scripts/test-open-leave.sh` |
| V06-01 | Năm bài đều đạt được, trượt được, tập lại được | `drive-lessons`, `lesson`; menu: `menu-lessons`; ảnh: `tools/shoot.sh lessons`, `scripts/shoot-menus.sh` |
