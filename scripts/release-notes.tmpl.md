## CarSML v@VERSION@: phố có xe, xe máy và người đi bộ

**Chơi được**
- Ô tô, xe bán tải, xe tải van và xe buýt do máy lái chạy trên cả tuyến: giữ làn, giữ khoảng cách, đổi làn có xi nhan, dừng đèn đỏ, sáng đèn phanh.
- Xe máy kiểu Việt Nam: đi sát lề, luồn lên vạch dừng, không lên cao tốc. Người đi bộ đi trên vỉa hè và qua đường ở vạch.
- Sáu mức mật độ giao thông, từ Đường vắng tới Ùn tắc, chọn ở màn hình chọn tuyến hoặc trong Cài đặt.
- Bốn tình huống bất ngờ: xe trước phanh gấp, xe cắt đầu, người băng ngang từ sau xe đỗ, xe hỏng giữa làn. Sau mỗi lần có một câu nhắc chuyện vừa xảy ra.
  Chưa chấm điểm, chưa phạt. Tắt được trong Cài đặt.
- HUD mới: thẻ phím tự mờ, biển giới hạn tốc độ của đoạn đang đi, cảnh báo như vượt giới hạn hay còn kéo phanh tay. Phím Tab bật, tắt HUD.
- "Luật và biển báo": tra quy định cho ô tô con theo ngày, xem thư viện biển báo.
- "Học lái": năm bài trong sân tập: đỗ dọc (lùi vào chuồng), đỗ ngang, côn (khởi hành và dừng không chết máy), dốc (dừng và khởi hành ngang dốc),
  quay đầu trong đường hẹp.
- Vô lăng, bàn đạp, cần số USB có màn hình cân chỉnh. Mới thử bằng thiết bị giả, **chưa thử thiết bị thật**.
- Bộ cài `CarSML-v@VERSION@-Setup.exe` bên cạnh file ZIP. Gỡ cài đặt vẫn giữ chuyến đi và cài đặt, trừ khi bạn chọn xóa.
- Xe va được vào cột đèn, cột biển báo và cây ven đường.
- Chuyến đi đang lưu nay giữ cả dòng xe. Chuyến lưu từ bản 0.3.0 vẫn mở được, xe xung quanh được xếp lại.

**Đã sửa từ bản trước**
- Game có thể tắt đột ngột (hiếm) lúc dựng cảnh, do một lỗi của Godot khi nhiều luồng cùng chạy một đoạn mã lần đầu.
- Chữ hoa hai dấu trên biển báo bị cụt đầu dấu.
- File cài đặt hay chuyến đi bị hỏng: game nay báo cho bạn, dùng bản dự phòng hoặc mặc định và giữ lại file hỏng.
- Biển lối ra trên cao tốc đặt lại đúng chỗ theo quy chuẩn.

**Chưa có**
- Phát hiện vi phạm và phạt nguội. Bảng luật mới để tra cứu.
- Ban đêm, mưa và mặt đường ướt.
- Giọng đọc của GPS.
- Bản đồ thật: đường vẫn là tự dựng, đừng dùng để tìm đường.
- Mới có 4 trong 20 tình huống bất ngờ dự kiến.
- 15 trong 50 biển báo và 4 trong 117 dòng quy định chưa đối chiếu đủ với văn bản gốc. Đây không phải tư vấn pháp luật.
- Chưa thử trên máy Windows thật, bộ cài cũng vậy: bản này mới được thử bằng Wine.
- Tay cầm và vô lăng chưa thử với thiết bị thật.
- File exe và bộ cài chưa ký số.
- Ở mật độ cao hơn các mức của game, mô phỏng dài còn hiếm khi có xe hay người đứng kẹt (2 trên 485 lượt 30 phút ở lần thử gần nhất). Ở các mức của game
  lần thử đó không gặp.
- Mức Ùn tắc ở đồ họa Cao có quãng phố xuống dưới 60 FPS trên RTX 3090. FPS trên card yếu hơn khi đường đông chưa đo.

**Cách chạy**
1. Cài đặt: tải `CarSML-v@VERSION@-Setup.exe` rồi chạy. Không cần cài: tải file ZIP, giải nén ra thư mục ghi được, mở `CarSML/CarSML.exe`.
2. Máy không vẽ được thì chạy `CarSML-an-toan.bat`.

**Cảnh báo SmartScreen:** exe và bộ cài chưa ký số, Windows có thể chặn lần đầu. Nếu bạn tải đúng từ trang này, bấm "More info" rồi "Run anyway".
Đối chiếu file tải về với `SHA256SUMS`.

**Số đo FPS**

@FPS@

Commit: @COMMIT@. Ngày đóng gói: @DATE@.
