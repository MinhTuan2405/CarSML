# Bản đồ, đường và môi trường

Tách từ bản gốc, giữ số mục cũ. Khi khác với [MASTER_PROMPT.md](../MASTER_PROMPT.md) thì theo master prompt.

## 13. HỆ THỐNG BẢN ĐỒ VIỆT NAM

Xây dựng hệ thống bản đồ dựa trên dữ liệu địa lý thực tế có quyền sử dụng.

Ưu tiên nghiên cứu:

- OpenStreetMap.
- Open elevation data.
- Public GIS datasets.
- Dữ liệu địa hình có giấy phép phù hợp.
- Dữ liệu do project tự xây dựng.
- Asset môi trường nguyên bản.

Tạo pipeline xử lý:

1. Import dữ liệu địa lý.
2. Chuẩn hóa tọa độ.
3. Xác định loại đường.
4. Xác định số làn.
5. Xác định hướng di chuyển.
6. Xây dựng lane graph.
7. Xây dựng road spline.
8. Sinh mesh đường.
9. Sinh collider.
10. Sinh vạch kẻ đường.
11. Sinh nút giao.
12. Sinh biển báo.
13. Sinh địa hình.
14. Sinh công trình.
15. Sinh vegetation.
16. Sinh hệ thống AI navigation.
17. Chia chunk.
18. Tối ưu asset.
19. Validate.
20. Export map pack.

Không tự ý tải hàng loạt dữ liệu bản đồ thương mại hoặc sử dụng dữ liệu không có quyền phân phối.

Duy trì thông tin nguồn và nghĩa vụ ghi công.

Kiểm tra nghĩa vụ của giấy phép ODbL khi sử dụng OpenStreetMap.

Hệ thống map phải cho phép chỉnh sửa thủ công.

Dữ liệu OpenStreetMap có thể thiếu hoặc sai:

- Số làn.
- Biển báo.
- Giới hạn tốc độ.
- Vạch đường.
- Đèn tín hiệu.
- Công trình mới.
- Hướng rẽ.
- Độ cao cầu.
- Phân luồng giao thông.

Không coi dữ liệu tự động nhập vào là chính xác tuyệt đối.

Hỗ trợ hai loại tuyến:

1. Tuyến mô phỏng rút gọn.
2. Tuyến mô phỏng theo tỉ lệ thực.

Hiển thị rõ loại tuyến trong menu.

Ưu tiên triển khai tuyến rút gọn có chất lượng cao trước.

Khi rút gọn bản đồ, giữ đúng tỉ lệ vật lý của:

- Chiều rộng làn.
- Khoảng cách vạch.
- Bán kính cua.
- Chiều rộng đường.
- Độ dốc.
- Tầm nhìn.
- Khoảng cách xử lý tình huống.
- Khoảng cách phanh.
- Độ dài làn nhập và thoát.

Không thu nhỏ đường khiến xe phải xử lý phi thực tế.

## 14. DANH SÁCH TUYẾN ĐƯỜNG

Giai đoạn đầu triển khai:

TUYẾN 01

Hà Nội - Hải Phòng

Bao gồm:

- Đường đô thị.
- Đường vành đai phù hợp.
- Đường dẫn cao tốc.
- Nút giao.
- Cao tốc Hà Nội - Hải Phòng.
- Làn tăng tốc.
- Làn giảm tốc.
- Trạm thu phí.
- Trạm dừng nghỉ khi phù hợp.
- Đường vào thành phố.
- Điểm kết thúc và bãi đỗ xe.

Có lựa chọn tuyến quốc lộ thay thế.

TUYẾN 02

Đà Nẵng - Huế

Bao gồm:

- Đường thành phố.
- Đường ven biển phù hợp.
- Quốc lộ.
- Đèo Hải Vân.
- Hầm Hải Vân.
- Đường đèo dốc.
- Khúc cua nguy hiểm.
- Cảnh quan núi và biển.

Cho phép lựa chọn qua đèo hoặc qua hầm khi phù hợp với loại xe và quy định thực tế.

Các tuyến mở rộng sau khi hoàn thành hai tuyến đầu:

- Hà Nội - Ninh Bình.
- Hà Nội - Hạ Long.
- Hà Nội - Lào Cai.
- Hà Nội - Thái Nguyên.
- Hà Nội - Bắc Ninh.
- Hà Nội - Nội Bài.
- Hà Nội - Vinh.
- Đà Nẵng - Quảng Ngãi.
- TP.HCM - Vũng Tàu.
- TP.HCM - Đà Lạt.
- TP.HCM - Cần Thơ.
- TP.HCM - Long Thành.
- TP.HCM - Phan Thiết.
- Nha Trang - Đà Lạt.

Không triển khai hàng loạt tuyến sơ sài.

Hoàn thiện tuyến đầu tiên đủ để chơi thực tế trước khi mở rộng.

Mỗi tuyến phải có:

- Route ID.
- Route name.
- Start location.
- End location.
- Route geometry.
- Supported directions.
- Distance.
- Estimated travel time.
- Road type.
- Difficulty.
- Weather support.
- Traffic configuration.
- Map version.
- Data source.
- Validation status.

## 15. PHONG CẢNH VIỆT NAM

Môi trường phải có đặc trưng Việt Nam.

Không tạo bản đồ mang phong cách đường phố Mỹ hoặc châu Âu rồi chỉ thay đổi ngôn ngữ biển báo.

Môi trường đô thị:

- Nhà ống.
- Nhà mặt phố.
- Cửa hàng nhỏ.
- Quán ăn.
- Quán cà phê.
- Tiệm sửa xe.
- Cửa hàng tạp hóa.
- Hiệu thuốc.
- Chợ.
- Biển hiệu tiếng Việt.
- Vỉa hè.
- Xe máy đỗ.
- Cột điện.
- Dây điện.
- Cây ven đường.
- Ngõ nhỏ.
- Chung cư.
- Tòa nhà văn phòng.
- Xe buýt.
- Nhà chờ xe buýt.

Môi trường ngoại thành:

- Nhà dân.
- Nhà xưởng.
- Khu công nghiệp.
- Đồng ruộng.
- Cây chuối.
- Cây tre.
- Kênh mương.
- Ao hồ.
- Đường bê tông.
- Cầu nhỏ.
- Quán nước ven đường.
- Cửa hàng vật liệu xây dựng.

Môi trường cao tốc:

- Dải phân cách.
- Hộ lan.
- Cọc tiêu.
- Biển chỉ dẫn.
- Cầu vượt.
- Hệ thống thoát nước.
- Camera giao thông.
- Trạm thu phí.
- Trạm dừng nghỉ.
- Làn khẩn cấp.
- Rào chắn.
- Cột kilomet.
- Đèn đường tại khu vực phù hợp.

Môi trường miền núi:

- Vách đá.
- Đèo dốc.
- Taluy.
- Cây rừng.
- Suối.
- Sương mù.
- Hộ lan.
- Khúc cua khuất.
- Biển cảnh báo.
- Xe tải leo dốc.

Môi trường miền Trung:

- Đồi núi.
- Bờ biển.
- Cát.
- Cây ven biển.
- Cửa hầm.
- Đường đèo.
- Vùng dân cư đặc trưng.

Tạo hệ thống procedural placement có kiểm soát.

Tránh việc lặp lại cùng một ngôi nhà liên tục.

Sử dụng nhiều biến thể:

- Hình dạng.
- Màu sắc.
- Kích thước.
- Vật liệu.
- Độ cũ.
- Biển hiệu.
- Cửa sổ.
- Mái nhà.

Đảm bảo sự đa dạng nhưng tối ưu draw call.

## 16. HỆ THỐNG ĐƯỜNG

Hỗ trợ:

- Đường một chiều.
- Đường hai chiều.
- Đường nhiều làn.
- Đường có dải phân cách.
- Đường không có dải phân cách.
- Đường dành riêng cho một số phương tiện.
- Đường hỗn hợp.
- Quốc lộ.
- Cao tốc.
- Đường làng.
- Đường đô thị.
- Đường đèo.
- Đường hầm.
- Cầu.
- Cầu vượt.
- Nút giao khác mức.
- Vòng xuyến.
- Ngã ba.
- Ngã tư.
- Ngã năm.
- Đường gom.
- Đường dẫn.
- Làn nhập.
- Làn thoát.
- Làn khẩn cấp.
- Làn rẽ.
- Điểm quay đầu.
- Đường đang thi công.

Mỗi Road Segment cần có:

- ID.
- Geometry.
- Lane count.
- Lane width.
- Lane direction.
- Surface material.
- Speed rules.
- Vehicle restrictions.
- Lane markings.
- Connection graph.
- Elevation.
- Banking.
- Road condition.
- Traffic density.
- Sign references.
- Junction references.

Mô phỏng các bề mặt:

- Nhựa đường mới.
- Nhựa đường cũ.
- Bê tông.
- Đường ướt.
- Đường gồ ghề.
- Đường sỏi khi phù hợp.
- Ổ gà.
- Gờ giảm tốc.
- Nắp cống.
- Vạch rung.

Từng loại mặt đường có ảnh hưởng phù hợp đến:

- Độ bám.
- Âm thanh.
- Độ rung.
- Quãng đường phanh.
- Phản hồi vô lăng.
- Hệ thống treo.

## 33. HỆ THỐNG GPS VÀ ĐIỀU HƯỚNG

Tạo GPS tích hợp trong màn hình trung tâm của xe.

Không bắt buộc sử dụng minimap lớn phủ lên kính chắn gió.

GPS hỗ trợ:

- Bản đồ 2D.
- Vị trí hiện tại.
- Hướng xe.
- Tuyến đường.
- Điểm đến.
- Khoảng cách còn lại.
- Thời gian dự kiến.
- Hướng rẽ tiếp theo.
- Khoảng cách đến nút giao.
- Hướng dẫn làn.
- Lối ra cao tốc.
- Trạm thu phí.
- Trạm xăng.
- Trạm dừng nghỉ.
- Điểm dừng trung gian.
- Giới hạn tốc độ đã xác minh khi bật hỗ trợ.

Sử dụng graph routing như A*, Dijkstra hoặc thuật toán thích hợp.

Nếu người chơi đi sai đường:

- Không teleport.
- Không tự kết thúc game.
- Tính lại tuyến đường.
- Hướng dẫn cách quay lại hợp pháp.
- Cập nhật khoảng cách.
- Cập nhật thời gian đến.

Nếu người chơi bỏ lỡ lối ra cao tốc, GPS phải điều hướng đến lối ra phù hợp tiếp theo.

Không hướng dẫn lùi xe hoặc quay đầu trái quy định.

Cho phép:

- Tắt GPS.
- Chỉ hiển thị bản đồ.
- Chỉ dẫn bằng âm thanh khi có asset được phép.
- Thay đổi zoom.
- Đổi hướng bản đồ.
- Xem tổng quan tuyến.

## 34. THỜI GIAN VÀ THỜI TIẾT

Tạo hệ thống ngày đêm động.

Khung giờ:

- Rạng sáng.
- Bình minh.
- Buổi sáng.
- Buổi trưa.
- Buổi chiều.
- Hoàng hôn.
- Buổi tối.
- Đêm khuya.

Cho phép chọn giờ bắt đầu.

Cho phép chỉnh tốc độ thời gian trong game.

Ánh sáng môi trường thay đổi theo thời gian.

Mặt trời và bóng đổ thay đổi hợp lý theo vị trí địa lý khi dữ liệu hỗ trợ.

Thời tiết:

- Trời nắng.
- Nhiều mây.
- Âm u.
- Mưa nhỏ.
- Mưa vừa.
- Mưa lớn.
- Sương mù.
- Sương mù vùng núi.
- Thời tiết chuyển tiếp.

Ảnh hưởng của thời tiết:

- Tầm nhìn.
- Độ bám đường.
- Quãng đường phanh.
- Màu sắc mặt đường.
- Phản chiếu.
- Ánh sáng.
- Âm thanh.
- Hành vi AI.
- Tốc độ AI.
- Khoảng cách an toàn.

Hiệu ứng kính chắn gió:

- Giọt mưa.
- Vệt nước.
- Gạt mưa.
- Vùng kính được lau.
- Nước bắn từ xe phía trước.
- Kính mờ khi triển khai được mô hình phù hợp.

Hệ thống gạt mưa:

- Off.
- Intermittent.
- Low.
- High.
- Washer.

Khi trời mưa, gạt mưa phải thực sự ảnh hưởng đến khả năng quan sát.

Không chỉ phát animation trang trí.

## 38. TRẠM THU PHÍ VÀ TRẠM DỪNG NGHỈ

Tạo hệ thống trạm thu phí phù hợp với tuyến.

Mô phỏng:

- Biển chỉ dẫn từ xa.
- Khu vực giảm tốc.
- Làn thu phí.
- Làn ETC.
- Barrier.
- Đèn báo làn.
- Xe xếp hàng.
- Tình trạng tài khoản mô phỏng.
- Lịch sử giao dịch mô phỏng.

Không sử dụng tài khoản ETC thật.

Không sử dụng tiền thật.

Tại trạm dừng nghỉ:

- Khu vực vào.
- Khu vực đỗ xe.
- Bãi đỗ.
- Trạm xăng khi phù hợp.
- Khu vực nghỉ.
- Lối ra.
- Làn nhập lại cao tốc.

Cho phép người chơi lưu checkpoint khi dừng xe an toàn.
