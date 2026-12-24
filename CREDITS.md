# Nguồn asset đang dùng trong mẫu

Model tải từ kho Objaverse (bản gốc trên Sketchfab), đã chỉnh sửa như ghi ở cuối trang. File model không nằm trong git;
dựng lại bằng `tools/build_models.sh`.

- [Volvo S90 Recharge (Free)](https://sketchfab.com/3d-models/volvo-s90-recharge-free-9462b07c10244fd4a28d86846dc9e3a9) của lazercar, CC BY 4.0
- [Generic passenger car pack](https://sketchfab.com/3d-models/generic-passenger-car-pack-20f9af9b8a404d5cb022ac6fe87f21f5) của Comrade1280, CC BY 4.0
- [Generic civil service vehicles pack](https://sketchfab.com/3d-models/generic-civil-service-vehicles-pack-8ff2a13f30914932a70c7950cfa58465) của Comrade1280, CC BY 4.0
- Ảnh bề mặt clean_asphalt, aerial_grass_rock và trời kloofendal_48d_partly_cloudy_puresky: Poly Haven, CC0
- Phông Be Vietnam Pro (`game/tex/font.ttf`): Copyright 2021 The Be Vietnam Pro Project Authors, nguồn https://github.com/bettergui/BeVietnamPro,
  giấy phép SIL OFL 1.1 (https://scripts.sil.org/OFL); nguyên văn trong `LICENSES-THIRD-PARTY.txt` của bản phát hành.
- Ảnh bề mặt nhà, vỉa hè, vỏ cây của khu phố (`game/world/town/tex/surfaces-*.webp`): ghép và chỉnh màu từ white_plaster_02, worn_mossy_plasterwall,
  concrete_layers_02, long_white_tiles, corrugated_iron_02, roof_09, square_concrete_pavers, concrete_floor_worn_001, japanese_hackberry_bark, terrazzo_tiles,
  brick_wall_006 của Poly Haven, CC0; cửa cuốn, cửa chớp, bạt, kệ hàng, đá bó vỉa tự vẽ trong `tools/town/make_surfaces.py`
- Biển hiệu, biển tên phố, số nhà, tờ rơi, cờ (`game/world/town/tex/signs.webp`): tự vẽ bằng `tools/town/make_signs.py`; tên cửa hàng, tên phố, số điện thoại
  đều đặt ra. Chữ vẽ bằng các phông SIL OFL 1.1 của Google Fonts (Lobster, Anton, Pacifico, Bungee, Patrick Hand, Paytone One, Be Vietnam Pro, Saira Condensed,
  Sigmar One, Chonburi, Yeseva One, Alfa Slab One, Coiny); game chỉ có ảnh chữ, không kèm file phông nào trong số này
- Biển báo (`game/world/signs/tex/atlas.png`): tự vẽ bằng mã trong `tools/signs/draw_atlas.py`, theo mô tả và kích thước của QCVN 41:2024/BGTVT; không chép file hình nào.
  Chữ vẽ bằng Be Vietnam Pro. Cột, giá long môn, đèn tín hiệu: tự dựng bằng mã trong `game/world/signs/`
- Nhà, cột điện, cây, xe máy, đồ đạc của khu phố: tự dựng bằng mã trong `game/world/town/`; cụm lá (`leaves.webp`) tự dựng bằng `tools/town/bake_leaves.py`
- Người đi bộ và người đi xe máy (`game/models/nguoi_*.glb`, `lai_*.glb`): dựng bằng MPFB 2.0.18 trong Blender từ các gói asset chính thức của
  [MakeHuman Community](https://static.makehumancommunity.org/assets/assetpacks.html), mọi món đang dùng đều CC0. Lưới người, da, mắt, lông mày, bộ xương, tóc và đồ còn lại: MakeHuman team;
  áo polo: Namuhekam; quần ống rộng, quần vải, giày búp bê, giày vải: MRT (toigo); mũ vải: AEthelraed_Unraed. Tên từng món của từng người ở `sources` trong `data/people/models.json`;
  script dựng từ chối món không phải CC0. MPFB là phần mềm GPL, chỉ dùng làm công cụ, không có trong game
- Dáng đi, đứng, ngồi xe, mũ bảo hiểm, nón lá, khẩu trang, ba lô, hoa trên áo: tự dựng bằng mã trong `tools/people/`
- Xe máy có người lái (`game/models/xe_*.glb`): tự dựng bằng mã trong `tools/people/bikes.py`, không theo mẫu của hãng nào, không logo
- Âm thanh xe trong `game/audio/`: tự tổng hợp (generated locally), xem bảng dưới

## Âm thanh

Mọi file do `tools/synth_car_audio.py` tính ra từ sóng sin và nhiễu ngẫu nhiên, không dùng bản thu, thư viện mẫu hay game nào
khác. Không có giấy phép của bên thứ ba phải tuân theo.

| File | Nội dung | Nguồn |
|---|---|---|
| `engine_on_*.wav` (6 file, 840-6300 rpm) | Máy bốn xi lanh khi đạp ga | generated locally |
| `engine_off_*.wav` (6 file, 840-6300 rpm) | Máy khi nhả ga | generated locally |
| `starter.wav` | Củ đề | generated locally |
| `tire_roll.wav` | Lốp lăn trên nhựa | generated locally |
| `tire_squeal.wav` | Lốp rít khi trượt | generated locally |
| `wind.wav` | Gió | generated locally |
| `signal_tick.wav`, `signal_tock.wav` | Rơ-le xi nhan lúc đèn sáng, lúc đèn tắt | generated locally |
| `horn.wav` | Còi hai giọng | generated locally |
| `wiper.wav` | Một lượt gạt mưa | generated locally |

## Phần đã chỉnh sửa

Xe người chơi, từ "Volvo S90 Recharge (Free)" của lazercar (`tools/prep_player_sedan.py`):

- Thay dáng đầu xe (`tools/restyle_sedan.py`): cản trước, lưới tản nhiệt, đèn trước, hốc gió, đèn gầm, môi gió là hình tự dựng.
- Thay dáng đuôi xe: mặt sau nắp cốp, đèn sau, phần hông dưới đèn, cản sau, tấm khuếch tán là hình tự dựng; bỏ ống xả.
- Thay nan và mặt giữa của mâm; giữ vành ngoài gốc.
- Gỡ logo và chữ hiệu ở đầu xe, đuôi xe, mâm, vô lăng; dựng lại mặt da giữa vô lăng ở chỗ gỡ logo.
- Xóa chữ, logo, cờ trong ảnh bề mặt: ghế trước, loa cửa, táp-lô,
  cần số, cùm phanh, hông lốp, đồng hồ, màn hình giữa.
- Làm phẳng ảnh pháp tuyến bị nhiễu ở trần và trụ A.
- Giảm lưới ở phần khuất hoặc nhìn từ xa (gầm, phanh, sàn, ghế sau, cửa sau, mâm, lốp). Phần vỏ xe còn lại, cửa trước,
  táp-lô, vô lăng, ghế trước, trần và trụ, gương giữ lưới gốc.
- Đổi kích thước về dài 4,96 m, đặt gốc giữa xe trên mặt đất, gộp thành các node Body, Outside, Wheel*, Steering, Screen,
  RearMirror, Speedo, Glass* (mặt kính ba gương).
- Làm thêm bản rút gọn (`player_sedan_lod.glb`) để vẽ trong gương và đổ bóng.

Xe giao thông, từ hai bộ của Comrade1280 (`tools/prep_traffic.py`): tách từng xe thành file riêng, đặt lại gốc và hướng.
