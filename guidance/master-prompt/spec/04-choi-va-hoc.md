# Chế độ chơi, bài tập và lưu game

Tách từ bản gốc, giữ số mục cũ. Khi khác với [MASTER_PROMPT.md](../MASTER_PROMPT.md) thì theo master prompt.

## 39. CHẾ ĐỘ CHƠI

MODE 1 - HỌC LÁI XE

Dành cho người mới.

Có:

- Hướng dẫn từng bước.
- Hiển thị phím.
- Chỉ dẫn thao tác.
- Giải thích lỗi.
- Nhắc xi nhan.
- Nhắc quan sát.
- Nhắc tốc độ.
- Nhắc phanh.
- Hướng dẫn căn xe.

MODE 2 - LÁI XE TỰ DO

Không giới hạn nhiệm vụ.

Cho phép tự chọn:

- Xe.
- Map.
- Tuyến.
- Thời gian.
- Thời tiết.
- Giao thông.
- Điểm xuất phát.
- Điểm đến.
- Hỗ trợ lái.

MODE 3 - REALISTIC DRIVING

- Không HUD hỗ trợ khi người chơi chọn.
- Không hiển thị lỗi tức thời.
- Không tự phanh.
- Không tự đánh lái.
- Có phạt nguội.
- Có tình huống giao thông.
- Chỉ sử dụng thiết bị trong xe.
- Có thể khóa góc nhìn cabin.

MODE 4 - INTERCITY JOURNEY

- Lái xe liên tỉnh.
- Nhiều tuyến.
- Đường dài.
- Nhiên liệu.
- Trạm nghỉ.
- Trạm thu phí.
- Thay đổi thời tiết.
- Lưu và tiếp tục chuyến đi.

MODE 5 - DRIVING TEST

- Bài kiểm tra có điều kiện.
- Không gợi ý.
- Tính điểm.
- Ghi nhận lỗi.
- Phân tích cuối bài.
- Có thể thi lại.

MODE 6 - SCENARIO TRAINING

- Các tình huống độc lập.
- Có thể chọn tình huống.
- Có thể đặt lại.
- Có thể thay đổi độ khó.
- Có thể xem replay.
- Có hướng dẫn xử lý.

MODE 7 - PARKING SIMULATOR

- Luyện đỗ xe.
- Luyện lùi xe.
- Luyện ghép xe.
- Luyện quan sát gương.
- Luyện căn khoảng cách.

## 40. HỆ THỐNG BÀI TẬP

Xây dựng sân tập với các bài cơ bản:

- Làm quen vị trí lái.
- Chỉnh ghế.
- Chỉnh gương.
- Thắt dây an toàn.
- Khởi động xe.
- Làm quen chân ga.
- Làm quen chân phanh.
- Làm quen chân côn.
- Bắt đầu di chuyển.
- Dừng xe.
- Đi thẳng.
- Giữ làn.
- Đánh lái.
- Trả lái.
- Rẽ trái.
- Rẽ phải.
- Quay đầu.
- Căn lề.
- Căn đầu xe.
- Căn đuôi xe.
- Tiến vào chuồng.
- Lùi vào chuồng.
- Ghép xe ngang.
- Đỗ xe song song.
- Đỗ xe vuông góc.
- Đi đường hẹp.
- Qua đường chữ S.
- Qua đường vuông góc.
- Đề-pa ngang dốc.
- Dừng trên dốc.
- Xuống dốc.
- Phanh khẩn cấp.

Bài tập giao thông:

- Qua ngã tư có đèn.
- Qua ngã tư không đèn.
- Qua vòng xuyến.
- Nhường đường.
- Chuyển làn.
- Vượt xe.
- Quan sát điểm mù.
- Nhường người đi bộ.
- Qua khu dân cư.
- Qua trường học.
- Qua đường sắt khi có mô hình phù hợp.
- Gặp xe ưu tiên.
- Qua khu vực thi công.
- Lái xe trong mưa.
- Lái xe ban đêm.
- Lái xe sương mù.
- Lái xe trong hầm.
- Lái xe đường đèo.

Bài tập cao tốc:

- Đi vào đường dẫn.
- Tăng tốc trên làn nhập.
- Quan sát gương.
- Chọn khoảng trống.
- Nhập làn.
- Giữ tốc độ.
- Giữ khoảng cách.
- Chuyển làn.
- Vượt xe tải.
- Xử lý xe phía trước phanh.
- Nhận biết lối ra.
- Đi vào làn giảm tốc.
- Rời cao tốc.
- Xử lý bỏ lỡ lối ra.
- Xử lý sự cố xe mô phỏng.

Mỗi bài có:

- Lesson ID.
- Title.
- Description.
- Learning objective.
- Vehicle configuration.
- Spawn location.
- Initial conditions.
- Weather.
- Traffic.
- Success conditions.
- Failure conditions.
- Scoring.
- Tutorial guidance.
- Replay support.
- Restart checkpoint.

Không tuyên bố bài thi tương đương kỳ sát hạch chính thức nếu chưa đối chiếu tiêu chuẩn và được xác nhận.

## 42. HỆ THỐNG CHẤM ĐIỂM TÀI XẾ

Tạo hồ sơ tài xế.

Thông tin:

- Tên hiển thị.
- Avatar tùy chọn.
- Tổng kilomet.
- Tổng giờ lái.
- Số chuyến.
- Tuyến đã hoàn thành.
- Xe đã sử dụng.
- Bài tập đã hoàn thành.
- Lịch sử vi phạm.
- Lịch sử va chạm.
- Kỹ năng còn yếu.
- Điểm trung bình.
- Thành tích.

Điểm kỹ năng có thể tính trên thang 100.

Các nhóm đánh giá:

- Tuân thủ giao thông.
- Quan sát.
- Giữ làn.
- Kiểm soát tốc độ.
- Khoảng cách.
- Phanh.
- Chuyển làn.
- Xử lý tình huống.
- Đỗ xe.
- Độ êm khi lái.
- Tiết kiệm nhiên liệu khi bật.

Tách biệt:

- Điểm kỹ năng trong game.
- Điểm giấy phép lái xe mô phỏng.
- Tiền phạt mô phỏng.

Không sử dụng một hệ thống điểm duy nhất cho cả ba.

Sau chuyến đi hiển thị:

- Điểm xuất phát.
- Điểm đến.
- Quãng đường.
- Thời gian.
- Tốc độ trung bình.
- Tốc độ cao nhất.
- Nhiên liệu tiêu thụ.
- Số lần phanh gấp.
- Số lần chuyển làn.
- Số lần vi phạm.
- Số lần va chạm.
- Tổng điểm.
- Các lỗi cần cải thiện.
- Bài tập đề xuất.

Không suy luận người chơi không quan sát gương chỉ từ việc camera không quay nếu người chơi có thể quan sát gương trong FOV.

## 43. REPLAY VÀ PHÂN TÍCH LỖI

Xây dựng hệ thống replay nhẹ.

Không ghi toàn bộ video màn hình liên tục nếu không cần thiết.

Ưu tiên lưu:

- Simulation tick.
- Player input.
- Vehicle transform.
- Vehicle velocity.
- Wheel state.
- Vehicle controls.
- Traffic transforms.
- Traffic lights.
- Weather.
- Relevant events.
- Camera state.
- Snapshot định kỳ.
- Random seeds.

Tạo ring buffer.

Khi có vi phạm hoặc tình huống:

- Lưu tối thiểu 10 giây trước sự kiện.
- Lưu tối thiểu 5 giây sau sự kiện.
- Lưu các đối tượng liên quan.
- Lưu dữ liệu rules engine.

Chế độ xem lại:

- Play.
- Pause.
- Seek.
- 0.25x.
- 0.5x.
- 1x.
- 2x.
- Camera người lái.
- Camera bên ngoài.
- Camera từ trên cao.
- Camera giao thông.
- Camera tự do.

Cho phép overlay:

- Tốc độ.
- Giới hạn tốc độ.
- Trạng thái đèn.
- Vị trí xe.
- Vạch dừng.
- Hướng chuyển động.
- Vùng điểm mù.
- Khoảng cách.
- Vùng phát hiện.
- Thời điểm vi phạm.

Có nút:

"Tập lại tình huống này"

Khôi phục checkpoint trước tình huống.

Không cộng trùng lỗi khi người chơi xem replay hoặc luyện lại từ checkpoint.

## 44. HỆ THỐNG LƯU GAME

Lưu dữ liệu Windows trong:

%LOCALAPPDATA%/CarSML/

Cấu trúc tham khảo:

```text
CarSML/
├── profiles/
├── saves/
├── settings/
├── replays/
├── screenshots/
├── logs/
├── cache/
└── reports/
```

Lưu:

- Hồ sơ.
- Cấu hình đồ họa.
- Cấu hình phím.
- Cấu hình vô lăng.
- Vị trí ghế.
- Vị trí gương.
- Xe đang chọn.
- Chuyến đi hiện tại.
- Checkpoint.
- Nhiên liệu.
- Thời gian.
- Tiến độ.
- Phạt nguội.
- Lịch sử.
- Replay.

Triển khai:

- Atomic save.
- Backup.
- Save versioning.
- Migration.
- Corruption detection.
- Recovery.
- Autosave.

Không ghi save trực tiếp vào thư mục Program Files.

Không mất tiến độ khi cập nhật game.

Cho phép người chơi:

- Tạo nhiều hồ sơ.
- Đổi hồ sơ.
- Xóa hồ sơ sau khi xác nhận.
- Xóa replay.
- Reset settings.
- Reset progress sau khi xác nhận.

Giới hạn dung lượng cache và replay.

Không để game tự tăng dung lượng không kiểm soát.
