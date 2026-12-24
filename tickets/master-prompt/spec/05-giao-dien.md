# Giao diện và cài đặt

Tách từ bản gốc, giữ số mục cũ. Khi khác với [MASTER_PROMPT.md](../MASTER_PROMPT.md) thì theo master prompt.

## 09. GRAPHICS SETTINGS

Tạo menu cài đặt đồ họa đầy đủ.

Display:

- Windowed.
- Borderless fullscreen.
- Fullscreen.
- Display resolution.
- Refresh rate.
- VSync.
- FPS limit.
- Render scale.
- Dynamic resolution.

FPS limit:

- 30.
- 45.
- 60.
- 75.
- 90.
- 120.
- 144.
- Unlimited.

Graphics quality:

- Texture quality.
- Anisotropic filtering.
- Shadow quality.
- Shadow distance.
- Ambient occlusion.
- Anti-aliasing.
- Reflection quality.
- Mirror quality.
- Mirror resolution.
- Mirror update rate.
- Water quality.
- Vegetation density.
- Grass density.
- Building detail.
- Road detail.
- Vehicle detail.
- Draw distance.
- Weather quality.
- Rain effects.
- Fog quality.
- Particle quality.
- Post-processing.
- Bloom.
- Motion blur.
- Depth of field.
- Camera shake.
- Traffic density.
- Pedestrian density.

Tạo từng mức preset thực sự thay đổi renderer và mức sử dụng tài nguyên.

Không chỉ thay đổi giá trị hiển thị trên giao diện.

Very Low:

- Ưu tiên 720p.
- Giảm số lượng shadow caster.
- Giảm khoảng cách bóng.
- Giảm chi tiết vegetation.
- Giảm texture resolution.
- Giảm chi tiết nội thất không cần thiết.
- Giảm mirror resolution.
- Giảm mirror update rate.
- Tắt hiệu ứng hậu kỳ nặng.
- Giảm mật độ phương tiện nền.
- Sử dụng LOD mạnh hơn.

Không được tắt hoàn toàn:

- Gương chiếu hậu cần thiết.
- Biển báo giao thông.
- Đèn giao thông.
- Vạch kẻ đường.
- Đồng hồ tốc độ.
- Người đi bộ trong tình huống.
- Các phương tiện ảnh hưởng trực tiếp đến bài tập.

Chất lượng thấp vẫn phải đảm bảo khả năng tập lái.

## 11. HỆ THỐNG MENU CHÍNH

Tên game hiển thị:

CarSML

Phong cách giao diện:

- Hiện đại.
- Chuyên nghiệp.
- Dễ đọc.
- Gọn gàng.
- Dark theme.
- Màu xanh than.
- Màu xám đậm.
- Chữ trắng.
- Accent vàng cam.
- Animation chuyển màn hình nhẹ.
- Không sử dụng quá nhiều hiệu ứng neon.
- Không thiết kế theo phong cách game mobile.

Sử dụng font UI có đầy đủ ký tự tiếng Việt và giấy phép phù hợp.

Main menu bao gồm:

- Tiếp tục
- Chuyến đi mới
- Lái xe tự do
- Học lái xe
- Sân tập
- Thi thử
- Chọn tuyến đường
- Gara
- Hồ sơ tài xế
- Lịch sử chuyến đi
- Phạt nguội
- Tra cứu biển báo
- Cài đặt
- Hướng dẫn
- Thoát

Nền menu có thể là môi trường 3D trong game.

Ví dụ một chiếc sedan đang đỗ tại trạm dừng nghỉ trên cao tốc Việt Nam.

Camera chuyển động nhẹ.

Ánh sáng thay đổi theo thời gian.

Menu phải sử dụng ít tài nguyên khi người chơi không thao tác.

Giảm FPS của background menu nếu phù hợp.

## 12. MÀN HÌNH CHỌN TUYẾN ĐƯỜNG

Thiết kế màn hình chọn tuyến theo phong cách bản đồ GPS hiện đại.

Bên trái:

- Điểm xuất phát.
- Điểm đến.
- Danh sách tuyến có sẵn.
- Tỉnh hoặc thành phố.
- Loại đường.
- Độ khó.
- Khoảng cách.
- Thời gian dự kiến.
- Số trạm thu phí.
- Số điểm dừng nghỉ.
- Điều kiện giao thông.
- Thời tiết.
- Khung giờ.

Bên phải:

- Bản đồ tương tác.
- Zoom in.
- Zoom out.
- Pan.
- Đường đi được highlight.
- Vị trí xuất phát.
- Vị trí đích.
- Điểm dừng.
- Các tuyến thay thế.
- Tên địa danh.

Tùy chọn:

- Ưu tiên cao tốc.
- Tránh cao tốc.
- Tránh đường thu phí.
- Ưu tiên quốc lộ.
- Ưu tiên đường ngắn.
- Ưu tiên đường dễ.
- Lái một chiều.
- Lái khứ hồi.
- Tự chọn điểm xuất phát.
- Tự chọn điểm kết thúc.

Nút bắt đầu:

"Bắt đầu hành trình"

Mọi tuyến hiển thị ở trạng thái có thể chơi phải có map và gameplay thực tế.

Tuyến chưa hoàn thiện phải ghi rõ trạng thái.

## 45. HUD TRONG GAME

Thiết kế HUD tối giản.

Chế độ người mới có thể hiển thị:

- Tốc độ hiện tại.
- Giới hạn tốc độ.
- Số đang sử dụng.
- Xi nhan.
- Đèn.
- Trạng thái dây an toàn.
- Phanh tay.
- GPS.
- Khoảng cách đến điểm tiếp theo.
- Hướng dẫn bài tập.
- Cảnh báo kỹ năng.

Chế độ Realistic:

- Ưu tiên táp-lô thật.
- GPS trong cabin.
- Không hiện đồng hồ tốc độ nổi nếu người chơi tắt.
- Không hiển thị mũi tên lớn giữa đường.
- Không hiển thị thông báo vi phạm liên tục.
- Không có giao diện che khuất tầm nhìn.

Cho phép tùy chỉnh:

- HUD scale.
- HUD opacity.
- HUD position khi phù hợp.
- Tắt từng thành phần.
- Bật tắt toàn bộ HUD.

## 46. GIAO DIỆN CÁC MÀN HÌNH

Xây dựng đầy đủ:

01. Splash screen.
02. Loading screen.
03. First-time setup.
04. Hardware detection.
05. Profile selection.
06. Main menu.
07. New journey.
08. Route selection.
09. Map selection.
10. Vehicle selection.
11. Garage.
12. Vehicle information.
13. Interior preview.
14. Weather selection.
15. Time selection.
16. Traffic selection.
17. Driving assistance.
18. Driving gameplay.
19. Pause menu.
20. In-game GPS.
21. Full map.
22. Driving lessons.
23. Practice yard.
24. Scenario selection.
25. Driving test.
26. Parking training.
27. Traffic sign library.
28. Traffic law reference.
29. Violation history.
30. Speed camera review.
31. Replay viewer.
32. Journey summary.
33. Driver profile.
34. Statistics.
35. Graphics settings.
36. Audio settings.
37. Controls.
38. Steering wheel calibration.
39. Accessibility.
40. Credits.
41. Exit confirmation.

Giao diện phải responsive với:

- 1280x720.
- 1366x768.
- 1600x900.
- 1920x1080.
- 1920x1200.
- 2560x1440.
- 3440x1440.
- 3840x2160.

Kiểm tra:

- Không tràn chữ.
- Không mất dấu tiếng Việt.
- Không chồng nút.
- Không cắt giao diện.
- Không có nút không hoạt động.
- Có trạng thái hover.
- Có trạng thái focus.
- Có trạng thái disabled.
- Có phản hồi khi nhấn.
- Có hỗ trợ bàn phím.
- Có nút quay lại.
- Có xác nhận khi thực hiện hành động xóa.

## 47. THIẾT KẾ HÌNH ẢNH CHỦ ĐẠO

Tên thương hiệu duy nhất:

CarSML

Tạo:

- Logo nguyên bản.
- Application icon.
- Windows executable icon.
- Installer icon.
- Splash artwork.
- Main menu design.
- Loading artwork.
- UI icon set.

Ảnh chuẩn về bố cục, màu và không khí: [concept-01.png](../concept-01.png).

Tên cũ "Việt Lộ" trong ảnh thay bằng CarSML.

Bốn màn hình quan trọng nhất:

Màn hình thứ nhất:

Chọn tuyến đường.

Danh sách tuyến ở bên trái.

Bản đồ ở bên phải.

Đường đi highlight màu vàng cam.

Có nút tiếp tục rõ ràng.

Màn hình thứ hai:

Gara xe.

Xe 3D kích thước lớn ở giữa.

Môi trường gara có ánh sáng tự nhiên.

Dải thumbnail xe ở phía dưới.

Nút chọn xe ở phía phải.

Màn hình thứ ba:

Gameplay cockpit.

Tầm nhìn người lái.

Vô lăng và táp-lô chân thực.

Gương hoạt động.

Phía trước là đường cao tốc Việt Nam hoặc đường phố Việt Nam.

Màn hình GPS nằm trong xe.

Màn hình thứ tư:

Phạt nguội.

Khu vực xem lại sự kiện lớn.

Bảng thông tin hành vi ở bên phải.

Thanh thời gian replay phía dưới.

Có nút xem lại và tập lại.

Không sao chép giao diện của game khác.
