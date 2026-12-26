CarSML @VERSION@: mô phỏng lái ô tô ở Việt Nam, bản chơi thử

CÀI BẰNG BỘ CÀI (CarSML-v@VERSION@-Setup.exe)
Chạy file Setup, chọn thư mục rồi bấm Tiến. Cài cho riêng tài khoản Windows của bạn, ổ nào cũng được, không cần quyền
quản trị. Bộ cài chưa được ký số: xem mục 3 bên dưới về SmartScreen. Chạy bộ cài của bản mới hơn thì nó nâng cấp tại chỗ.
Gỡ: Windows, Cài đặt, Ứng dụng (Apps), CarSML, Gỡ cài đặt; hoặc chạy CarSML-go-cai-dat.exe trong thư mục game.
Bộ gỡ chỉ xóa file của game, file khác bạn để trong thư mục đó còn nguyên. Chuyến đi và cài đặt được giữ, trừ khi bạn
đánh dấu ô xóa.

CHẠY TỪ ZIP, KHÔNG CÀI
1. Giải nén cả file ZIP ra một thư mục bạn ghi được (ví dụ Desktop hoặc D:\Games). Không chạy ngay trong ZIP,
   không đặt trong Program Files (game sẽ không tự cập nhật được).
2. Mở thư mục CarSML, chạy CarSML.exe. Không cần cài đặt.
3. Bản này chưa ký số nên Windows có thể hiện "Windows protected your PC" (SmartScreen).
   Chỉ khi bạn tải file từ trang phát hành chính thức của CarSML: bấm "More info" rồi "Run anyway".

Cần Windows 10 hoặc 11, 64 bit, card đồ họa có driver mới.

PHÍM
@KEYS@
Đi: giữ W, xe tự vào số D. Lùi: dừng hẳn rồi giữ S thêm nửa giây.
Trong game nhấn F1 để xem lại bảng phím. Đổi phím: Cài đặt, nút "Điều khiển, gán phím".
Tay cầm kiểu Xbox: chưa thử với thiết bị thật. Cần trái lái, RT ga, LT phanh, cần phải nhìn quanh, Start tạm dừng;
trong menu dùng D-pad, A để chọn, B để quay lại.

CHƠI
Bấm "Bắt đầu lái" ở menu, xem tuyến trên bản đồ rồi bấm "Bắt đầu hành trình". Đi theo vạch xanh trên màn hình GPS giữa táp-lô;
đi sai thì đợi vài giây, GPS tìm đường khác. Các phím GPS nằm ở cuối bảng phím bên trên.
Chuyến đi tự lưu, kể cả khi thoát giữa đường: lần sau bấm "Tiếp tục chuyến đi".
Đường đông hay vắng: Cài đặt, "Mật độ xe", sáu mức từ Đường vắng tới Ùn tắc.
Tình huống bất ngờ (phanh gấp, cắt đầu, người băng ngang, xe hỏng) tự xảy ra khi lái; tắt ở Cài đặt.
Học lái: nút "Học lái" ở menu, năm bài trong sân tập.
Tra quy định theo ngày và xem biển báo: nút "Luật và biển báo" ở menu.
Bật, tắt HUD: phím Tab (đổi được trong màn hình Điều khiển).
Máy chạy chậm: Cài đặt, "Chất lượng hình ảnh", chọn Vừa hoặc Thấp. Đổi được ngay khi đang lái.

KHI CÓ TRỤC TRẶC
- Không vẽ được hình hoặc game tắt ngay: chạy CarSML-an-toan.bat.
- Xem game đang chạy trên card nào và bao nhiêu FPS: nhấn F3.
- Đưa mọi cài đặt về mặc định: chạy CarSML.exe --reset-settings (chuyến đi, phím đã gán và tư thế ghế giữ nguyên).
- Mở trong cửa sổ, không toàn màn hình: chạy CarSML.exe --windowed
- Tắt tiếng cho lần chạy đó: chạy CarSML.exe --no-audio
  Game treo vì thiết bị âm thanh thì thử CarSML.exe --audio-driver Dummy
- Menu báo "File hỏng, ...": file đó bị hỏng, game đã dùng bản dự phòng hoặc mặc định và vẫn chơi được. File
  hỏng còn trong %APPDATA%\CarSML (chuyến đi: thư mục saves), trong tên có chữ "broken"; gửi kèm khi báo lỗi.
- Không muốn game tự chuyển sang card rời: chạy CarSML.exe --keep-gpu
- Log để gửi khi báo lỗi: gõ %APPDATA%\CarSML\logs vào thanh địa chỉ của File Explorer. Ở đó có log của năm lần chạy
  gần nhất.

CẬP NHẬT
Khi có mạng, game kiểm tra bản mới trên GitHub; bấm Cập nhật trong menu thì game tải về và tự mở lại.
Cài đặt được giữ. File bạn tự sửa trong thư mục data sẽ bị thay.

GIẤY PHÉP
Nguồn model, ảnh, phông và âm thanh: xem CREDITS.md.
Giấy phép của Godot Engine, gdext và các thư viện: xem LICENSES-THIRD-PARTY.txt.
