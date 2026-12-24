# Giao thông, biển báo và luật

Tách từ bản gốc, giữ số mục cũ. Khi khác với [MASTER_PROMPT.md](../MASTER_PROMPT.md) thì theo master prompt.

## 25. HỆ THỐNG GIAO THÔNG AI

Tạo hệ thống giao thông đặc trưng Việt Nam.

Các loại phương tiện:

- Xe máy số.
- Xe tay ga.
- Xe máy điện.
- Xe đạp.
- Xe đạp điện khi phù hợp.
- Ô tô con.
- Sedan.
- SUV.
- MPV.
- Taxi.
- Xe buýt.
- Xe khách.
- Xe tải nhỏ.
- Xe tải lớn.
- Container.
- Xe cứu thương.
- Xe cứu hỏa.
- Xe ưu tiên phù hợp.
- Xe công trình.

Từng loại phương tiện có:

- Kích thước.
- Tốc độ mục tiêu.
- Khả năng tăng tốc.
- Khả năng phanh.
- Bán kính quay.
- Phạm vi quan sát.
- Thời gian phản ứng.
- Khoảng cách bám xe.
- Hành vi chuyển làn.
- Loại đường được phép đi.

AI hỗ trợ:

- Lane following.
- Car following.
- Lane changing.
- Overtaking.
- Merging.
- Yielding.
- Intersection negotiation.
- Roundabout navigation.
- Traffic light compliance.
- Speed limit compliance.
- Obstacle avoidance.
- Emergency braking.
- Route planning.
- Congestion handling.
- Deadlock detection.

Có thể sử dụng các mô hình như IDM, MOBIL hoặc giải pháp phù hợp.

Đảm bảo AI:

- Không xuyên xe.
- Không quay đầu bất thường.
- Không đổi làn tức thời.
- Không spawn ngay trước đầu xe người chơi.
- Không phanh vô lý liên tục.
- Không mắc kẹt vĩnh viễn ở nút giao.
- Không biến mất trước mắt người chơi.
- Không đi xuyên dải phân cách.
- Không đi sai cao độ ở cầu vượt.
- Không đi vào loại đường bị cấm ngoài tình huống có chủ đích.

Mô phỏng đặc trưng giao thông Việt Nam:

- Xe máy đi sát lề.
- Xe máy xuất hiện từ ngõ nhỏ.
- Xe máy đi bên cạnh ô tô.
- Xe máy nằm trong điểm mù.
- Xe buýt tấp vào trạm.
- Xe taxi dừng đón khách.
- Xe tải đi chậm khi lên dốc.
- Xe con chuyển làn.
- Xe phía trước phanh bất ngờ.
- Người đi bộ qua đường.
- Phương tiện rẽ vào nhà dân.

Tạo nhiều mức hành vi:

- Cẩn thận.
- Bình thường.
- Thiếu kiên nhẫn.
- Ít kinh nghiệm.
- Hành vi bất ngờ có kiểm soát.

Không cố tình tạo tình huống bất khả kháng chỉ để phạt người chơi.

## 26. MẬT ĐỘ GIAO THÔNG

Cho phép chọn:

- Đường vắng.
- Thưa.
- Bình thường.
- Đông.
- Giờ cao điểm.
- Ùn tắc.

Mật độ phụ thuộc vào:

- Thời gian trong ngày.
- Loại đường.
- Khu vực.
- Thời tiết.
- Kịch bản.
- Graphics settings.

Tối ưu AI theo khoảng cách:

Vùng gần:

- Physics đầy đủ khi cần.
- Steering.
- Braking.
- Collision.
- Lane behavior.
- Decision making.

Vùng trung bình:

- Simplified vehicle movement.
- Reduced update frequency.
- Simplified physics.

Vùng xa:

- Lightweight traffic state.
- Route graph simulation.
- Không cần full physics.

Đảm bảo chuyển đổi giữa các mức không gây hiện tượng teleport.

## 27. HỆ THỐNG NGƯỜI ĐI BỘ

Mô phỏng:

- Đi trên vỉa hè.
- Chờ tại vạch qua đường.
- Qua đường theo tín hiệu.
- Đi qua đường ở khu vực được phép.
- Người xuất hiện từ sau vật cản trong bài tập.
- Người đi bộ tại trường học.
- Người đi bộ tại chợ.
- Người đi bộ tại bến xe.

Có nhiều tốc độ đi bộ.

Có animation phù hợp.

Không cần hiệu ứng thương tích đồ họa.

Nếu xảy ra va chạm nghiêm trọng:

- Ghi nhận sự kiện.
- Tạm dừng bài tập khi phù hợp.
- Hiển thị replay.
- Phân tích nguyên nhân.
- Cho người chơi tập lại.

Không tự động kết luận lỗi pháp lý của người chơi khi thiếu dữ kiện.

## 28. BIỂN BÁO GIAO THÔNG VIỆT NAM

Xây dựng thư viện biển báo giao thông Việt Nam theo quy chuẩn chính thức còn hiệu lực.

Bắt đầu nghiên cứu từ:

QCVN 41:2024/BGTVT

Thông tư 51/2024/TT-BGTVT

Kiểm tra các văn bản sửa đổi, bổ sung hoặc thay thế tại ngày phát triển.

Sử dụng nguồn chính thức.

Các nhóm biển:

- Biển báo cấm.
- Biển hiệu lệnh.
- Biển cảnh báo nguy hiểm.
- Biển chỉ dẫn.
- Biển phụ.
- Biển chỉ dẫn trên đường cao tốc.
- Biển báo tạm thời.
- Hệ thống vạch kẻ đường.
- Hệ thống đèn tín hiệu.
- Cọc tiêu.
- Rào chắn.
- Dấu hiệu báo đường.

Mỗi biển cần có:

- Standard code.
- Vietnamese name.
- Category.
- Shape.
- Colors.
- Symbol.
- Dimensions.
- Placement rules.
- Orientation.
- Effective direction.
- Effective area.
- Lane applicability.
- Vehicle applicability.
- Time applicability.
- Supplementary sign support.
- Legal reference.
- Version.
- Validation status.

Tạo pipeline sinh biển từ dữ liệu vector hoặc SVG đã kiểm chứng.

Không sử dụng AI image generation để tạo nội dung biển báo cần độ chính xác pháp lý.

Đảm bảo:

- Đúng hình dạng.
- Đúng tỉ lệ.
- Đúng ký hiệu.
- Đúng màu viền.
- Đúng hướng.
- Đúng nội dung.
- Đúng phạm vi hiệu lực.
- Có khả năng phản quang vào ban đêm.
- Đọc được ở các mức đồ họa.

Tạo thư viện tra cứu biển báo trong menu.

Người chơi có thể:

- Tìm theo mã biển.
- Tìm theo tên.
- Xem hình ảnh.
- Xem ý nghĩa.
- Xem phạm vi áp dụng.
- Xem tình huống minh họa.
- Làm bài tập nhận diện.

Theo dõi biển nào đã hoàn thành, đã đối chiếu và còn thiếu.

Không tuyên bố đã hỗ trợ toàn bộ quy chuẩn nếu chưa hoàn thiện thư viện.

## 29. HỆ THỐNG LUẬT GIAO THÔNG VIỆT NAM

Xây dựng một Traffic Rule Engine độc lập.

Không hardcode luật trực tiếp vào player controller hoặc UI.

Nghiên cứu văn bản pháp luật chính thức.

Các nguồn khởi đầu:

- Luật Trật tự, an toàn giao thông đường bộ 36/2024/QH15.
- Văn bản hợp nhất 55/VBHN-VPQH.
- QCVN 41:2024/BGTVT.
- Thông tư 38/2024/TT-BGTVT.
- Nghị định 168/2024/NĐ-CP.
- Nghị định 238/2026/NĐ-CP.
- Các văn bản sửa đổi, bổ sung và thay thế liên quan.

Kiểm tra hiệu lực thực tế của từng quy định trước khi đưa vào game.

Nguồn tra cứu ưu tiên:

https://vanban.chinhphu.vn/

https://chinhphu.vn/

https://congbao.chinhphu.vn/

https://vbpl.vn/

https://moc.gov.vn/

https://tieuchuan.vsqi.gov.vn/

Không lấy mức phạt từ trí nhớ.

Không tự suy diễn mức phạt.

Không lấy bài đăng mạng xã hội làm nguồn chính.

Mỗi rule có:

- Rule ID.
- Legal document.
- Article.
- Clause.
- Point.
- Effective from.
- Effective until.
- Vehicle category.
- Road category.
- Location context.
- Trigger conditions.
- Exceptions.
- Required evidence.
- Fine minimum.
- Fine maximum.
- License point deduction.
- Additional consequences.
- Vietnamese description.
- Source URL.
- Last verification date.
- Verification status.

Tạo cấu trúc dữ liệu có phiên bản.

Ví dụ:

```text
data/laws/vietnam/
├── manifest.json
├── speed_limits.json
├── highway_rules.json
├── intersection_rules.json
├── parking_rules.json
├── overtaking_rules.json
├── lane_rules.json
├── vehicle_rules.json
├── penalties.json
├── exceptions.json
└── sources.json
```

Đây là cấu trúc tham khảo, có thể lựa chọn định dạng phù hợp hơn.

Xây dựng công cụ validate dữ liệu.

Kiểm tra:

- Rule trùng ID.
- Rule không có nguồn.
- Khoảng mức phạt không hợp lệ.
- Ngày hiệu lực sai.
- Quy định hết hiệu lực.
- Điều kiện xung đột.
- Ngưỡng tốc độ chồng nhau.
- Thiếu ngoại lệ.
- Sai loại phương tiện.

Các quy định chưa được xác minh không được dùng để áp dụng mức phạt chính thức trong game.

Có thể dùng làm lời nhắc kỹ năng khi ghi rõ tính chất.

## 30. CÁC HÀNH VI CẦN PHÁT HIỆN

Xây dựng hệ thống phát hiện hành vi từ dữ liệu simulation thực tế.

Bao gồm:

- Chạy quá tốc độ.
- Không đáp ứng tốc độ tối thiểu khi quy định áp dụng.
- Vượt đèn đỏ.
- Không chấp hành tín hiệu giao thông.
- Đi sai làn.
- Đi sai phần đường.
- Đè hoặc cắt vạch trái quy định.
- Không tuân thủ biển báo.
- Đi ngược chiều.
- Đi vào đường cấm.
- Đi vào làn cấm.
- Chuyển làn không đúng quy định.
- Chuyển làn không xi nhan.
- Rẽ không xi nhan.
- Không nhường đường khi có nghĩa vụ.
- Không nhường người đi bộ khi có nghĩa vụ.
- Không nhường xe ưu tiên khi có nghĩa vụ.
- Vượt xe sai quy định.
- Dừng xe sai quy định.
- Đỗ xe sai quy định.
- Quay đầu sai quy định.
- Lùi xe sai quy định.
- Không thắt dây an toàn.
- Không sử dụng đèn theo quy định.
- Sử dụng đèn pha không phù hợp.
- Sử dụng còi trái quy định.
- Không giữ khoảng cách an toàn khi đủ dữ kiện.
- Đi vào làn dừng khẩn cấp trái quy định.
- Dừng trên cao tốc trái quy định.
- Quay đầu trên cao tốc.
- Lùi trên cao tốc.
- Nhập làn không đúng quy định.
- Rời cao tốc không đúng quy định.
- Vi phạm quy định trong hầm đường bộ.

Phân biệt rõ:

- Hành vi vi phạm pháp luật đã xác minh.
- Lỗi kỹ năng.
- Tình huống nguy hiểm.
- Va chạm.
- Hành vi cần xem xét thêm.

Điểm kỹ năng không được tự động quy đổi thành tiền phạt.

Mỗi vi phạm cần có đủ dữ liệu chứng minh.

Ví dụ với đèn giao thông:

- Xác định đúng hướng đi.
- Xác định đèn điều khiển làn xe.
- Xác định vạch dừng.
- Xác định thời điểm xe vượt vạch.
- Xác định trạng thái đèn tại thời điểm đó.
- Kiểm tra đèn mũi tên.
- Kiểm tra ngoại lệ.
- Kiểm tra hiệu lệnh điều khiển giao thông khi có.
- Ghi lại dữ liệu.

Không phạt người chơi chỉ vì xe đang nằm trong giao lộ khi đèn chuyển đỏ.

Mỗi lỗi liên tục phải có cơ chế chống ghi nhận lặp lại theo frame.

## 31. CAMERA PHẠT NGUỘI

Tạo hệ thống camera giao thông mô phỏng.

Các loại camera:

- Camera tốc độ.
- Camera đèn tín hiệu.
- Camera làn đường.
- Camera giám sát nút giao.
- Camera giám sát cao tốc.
- Camera tại khu vực trạm thu phí.
- Camera quan sát đa làn.

Mỗi camera có:

- Camera ID.
- Location.
- Rotation.
- Field of view.
- Detection area.
- Monitored lanes.
- Monitored directions.
- Supported violations.
- Visibility conditions.
- Detection configuration.

Camera chỉ ghi nhận hành vi trong khu vực quan sát và phạm vi được mô phỏng.

Không tự động cho mọi camera khả năng phát hiện mọi loại lỗi.

Khi phát hiện sự kiện:

1. Lưu thời gian.
2. Lưu vị trí.
3. Lưu tên tuyến.
4. Lưu loại phương tiện.
5. Lưu biển số mô phỏng.
6. Lưu loại vi phạm.
7. Lưu tốc độ tại thời điểm đó.
8. Lưu giới hạn tốc độ khi liên quan.
9. Lưu trạng thái đèn khi liên quan.
10. Lưu dữ liệu biển báo liên quan.
11. Lưu ảnh bằng chứng hoặc replay.
12. Lưu căn cứ pháp lý.
13. Lưu khung tiền phạt.
14. Lưu thông tin trừ điểm nếu áp dụng.

Chế độ Tutorial:

Có thể cảnh báo ngay sau hành vi.

Chế độ Realistic:

Không hiện thông báo phạt ngay giữa màn hình.

Sau chuyến đi hoặc sau một khoảng thời gian trong game, người chơi nhận thông báo phạt nguội.

Tạo màn hình:

"Tra cứu phạt nguội"

Bao gồm:

- Danh sách thông báo.
- Ngày giờ.
- Địa điểm.
- Biển số mô phỏng.
- Phương tiện.
- Hành vi.
- Trạng thái.
- Mức phạt mô phỏng.
- Điểm bị trừ nếu áp dụng.
- Hình ảnh.
- Replay.
- Căn cứ.
- Giải thích lỗi.
- Hướng xử lý đúng.
- Nút tập lại.

Không kết nối cơ sở dữ liệu công dân thật.

Không tra cứu biển số thật.

Không thu tiền thật.

Tất cả phải được ghi rõ là dữ liệu mô phỏng trong game.

## 32. CẢNH SÁT GIAO THÔNG MÔ PHỎNG

Tạo các tình huống xử lý vi phạm tại chỗ.

Ví dụ:

- Chốt kiểm tra mô phỏng.
- Xe tuần tra mô phỏng.
- Hiệu lệnh dừng xe.
- Điều tiết giao thông.
- Tình huống nhường đường.
- Phát hiện hành vi có đủ chứng cứ.

Khi được yêu cầu dừng xe trong game:

- Người chơi nhận tín hiệu rõ ràng.
- Có khu vực tấp vào an toàn.
- Người chơi giảm tốc.
- Bật xi nhan phù hợp.
- Dừng tại vị trí cho phép.
- Hiển thị kết quả kiểm tra.
- Hiển thị lỗi nếu có.
- Hiển thị thông tin quy định liên quan.

Xử lý dưới hình thức mô phỏng giáo dục.

Không tạo cơ chế hối lộ.

Không tạo gameplay hướng dẫn trốn tránh kiểm tra.

Không ghi nhận trùng một hành vi giữa xử lý tại chỗ và hệ thống phạt nguội.

## 41. TÌNH HUỐNG GIAO THÔNG BẤT NGỜ

Tạo Scenario Engine cho phép xây dựng tình huống.

Các tình huống mẫu:

- Xe máy từ ngõ đi ra.
- Xe phía trước phanh gấp.
- Xe tải che khuất tầm nhìn.
- Người đi bộ xuất hiện sau xe đỗ.
- Xe buýt rời trạm.
- Taxi dừng đột ngột.
- Xe trong điểm mù.
- Xe chuyển làn thiếu an toàn.
- Xe phía trước rẽ bất ngờ.
- Vật cản trên đường.
- Đường trơn do mưa.
- Đường đang thi công.
- Đường bị thu hẹp.
- Xe chết máy giữa đường.
- Xe cứu thương phía sau.
- Xe tải leo dốc chậm.
- Khúc cua khuất.
- Mưa lớn khi đang ở cao tốc.
- Sương mù trên đèo.
- Lối ra cao tốc sắp tới khi đang ở làn trong.

Tình huống có trigger dựa trên:

- Position.
- Speed.
- Time.
- Player action.
- Traffic state.
- Weather.
- Random seed.

Tình huống huấn luyện phải có khoảng thời gian phản ứng hợp lý.

Có thể tái hiện chính xác bằng seed và snapshot trạng thái.
