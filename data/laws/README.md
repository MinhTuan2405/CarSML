# `data/laws/`: quy định giao thông đã đối chiếu

Bảng quy định mà game dùng để nhận ra vi phạm của người chơi và tính mức phạt (mục 29, 30 của
[đặc tả](../../tickets/master-prompt/spec/03-giao-thong-luat.md)). Ticket V05-01 lập bảng; V05-02 đọc bảng, V05-03 phát hiện hành vi.

Đây là dữ liệu của một trò chơi mô phỏng, **không phải tư vấn pháp luật**. Mỗi dòng trích một câu ngắn nguyên văn và chỉ tới văn bản gốc; toàn văn
và file tải về không nằm trong repo (bản phát hành chép cả `data/` ra cạnh exe).

Phạm vi lần này: **xe ô tô con của người chơi**, lần đối chiếu **2026-12-25**. Xe máy, xe tải, xe khách chưa có.

## File trong `vietnam/`

| File | Nội dung |
|---|---|
| `manifest.json` | Danh sách file, số dòng đã và chưa đối chiếu |
| `sources.json` | Từng văn bản: số hiệu, ngày ban hành, hiệu lực, quan hệ sửa đổi, đã đọc phần nào, URL, giờ tải (UTC), cỡ file, SHA-256. Kèm các lần tìm văn bản sửa đổi (`amendment_checks`) và nguồn không vào được (`not_reachable`) |
| `penalties.json` | Mức phạt và điểm giấy phép lái xe bị trừ của người điều khiển ô tô: Điều 6 Nghị định 168/2024/NĐ-CP, đã tính Nghị định 238/2026/NĐ-CP |
| `traffic_rules.json` | Quy tắc trong Luật 36/2024/QH15 mà các mức phạt dựa vào (đèn tín hiệu, chuyển làn, chuyển hướng, dừng đỗ, cao tốc, đèn...) |
| `speed_limits.json` | Tốc độ tối đa mặc định theo loại đường và tốc độ trên cao tốc: Thông tư 38/2024/TT-BGTVT |
| `following_distance.json` | Khoảng cách an toàn theo tốc độ: Điều 11 Thông tư 38/2024/TT-BGTVT |
| `application_rules.json` | Áp dụng nghị định nào theo ngày nào, nhiều hành vi một lần, trừ điểm và phục hồi điểm |
| `game_numbers.json` | Từng con số đang dùng trong game so với luật, và kết luận (`verdict`) |

Biển báo đối chiếu ở [`data/signs/`](../signs/README.md); `sources.json` ở đây ghi nguồn của QCVN 41:2024/BGTVT cho cả hai nơi.

## Một dòng quy định

Các file quy định có dạng `{"format": "carsml-law-rules", "version": 1, "rules": [...]}`. Khóa viết bằng tiếng Anh, giá trị bằng tiếng Việt.

| Trường | Ý nghĩa (tên ở mục 29 của đặc tả) |
|---|---|
| `id` | Rule ID, không đổi sau khi đã đặt. `ND168-D6-K5-G` là Nghị định 168, Điều 6, khoản 5, điểm g. Đuôi `@2026-08-15` là bản của cùng điểm đó từ ngày ấy |
| `behaviour` | Nhóm hành vi (`qua_toc_do`, `den_tin_hieu`, `chuyen_lan`...), để V05-03 tìm mọi dòng của một hành vi |
| `document`, `article`, `clause`, `point` | Văn bản (`id` trong `sources.json`), điều, khoản, điểm |
| `effective_from`, `effective_to` | Hiệu lực từ, đến (gồm cả hai ngày); `null` ở `effective_to` là còn hiệu lực |
| `vehicle`, `road`, `context` | Loại xe, loại đường, bối cảnh |
| `trigger`, `exceptions` | Điều kiện kích hoạt, ngoại lệ. Tóm tắt theo lời văn bản; câu gốc ở `quote` |
| `evidence` | Bằng chứng cần. **Do dự án suy ra** từ cấu thành của điều khoản để biết phải ghi lại gì; không phải lời văn bản |
| `fine_min_vnd`, `fine_max_vnd` | Mức phạt thấp nhất, cao nhất (đồng); `null` khi dòng không phải mức phạt |
| `points` | Điểm giấy phép lái xe bị trừ; `0` là khoản 16 Điều 6 không liệt kê điểm đó. `points_ref` chỉ chỗ quy định |
| `extra` | Hậu quả thêm (tước giấy phép lái xe...) |
| `description` | Mô tả tiếng Việt, một câu |
| `quote` | Câu trích nguyên văn, chỉ gộp khoảng trắng do ngắt dòng. Trích từ bảng thì các ô nối nhau, có `note` giải thích |
| `fine_quote` | Câu đầu của khoản, nơi ghi mức tiền |
| `url` | File gốc ở nguồn chính thức |
| `checked_on`, `status`, `unverified` | Ngày đối chiếu, trạng thái, lý do chưa đối chiếu |
| `params` | Số đã tách sẵn cho máy đọc (bậc vượt tốc độ, khoảng cách theo tốc độ, tốc độ tối đa...). `carriageway` ở dòng tốc độ mặc định: `duong_doi` là đường đôi hoặc đường một chiều có từ hai làn xe cơ giới, `duong_hai_chieu` là đường hai chiều hoặc đường một chiều có một làn; đúng hai nhóm mà câu trích của dòng đó nêu |
| `amendment` | Có ở dòng bị văn bản sau sửa: văn bản sửa, điều khoản, câu sửa nguyên văn, tác động |
| `consolidated` | Có ở dòng của Luật 36/2024: câu trích còn nguyên trong Văn bản hợp nhất 55/VBHN-VPQH |

### Đọc trạng thái

- `da_doi_chieu`: đã đọc **đúng điều khoản đó** trong toàn văn tải từ nguồn chính thức; dòng có `url` và `quote`.
- `chua_doi_chieu`: chưa đọc, hoặc đã tìm mà không thấy quy định; lý do ở `unverified`. Theo mục 29 của đặc tả, dòng như vậy
  **không được dùng để áp mức phạt chính thức** trong game.

Một dòng `da_doi_chieu` chỉ nói câu trích và các số là đúng với văn bản vào ngày `checked_on`. Nó không nói `trigger`, `evidence` hay cách game
phát hiện hành vi là cách hiểu đúng của cơ quan xử phạt.

### Đọc và kiểm bằng máy

`crates/core/src/law/` đọc `manifest.json` rồi các file ghi trong đó, và từ chối cả bảng khi có một dòng sai; lỗi nêu file và `id`. Chạy kiểm: `cargo test -p carsml-core --test law`.
Bị báo: trùng ID; thiếu nguồn hoặc URL không có trong `sources.json`; khoảng tiền sai; ngày sai, sớm hơn ngày hiệu lực của văn bản hoặc sau khi văn bản hết hiệu lực; hai bản của một điểm chồng hay hở ngày;
bậc tốc độ chồng hay hở; hai tốc độ mặc định xung đột; loại xe, loại đường lạ; dòng đã đối chiếu mà thiếu câu trích, mức phạt thiếu ngoại lệ; số dòng khác `manifest.json`. Loại xe, loại đường mới thì thêm vào `VEHICLES`, `ROADS` ở `law/data.rs`.

### Chọn dòng theo ngày

Lấy dòng có `effective_from` <= ngày vi phạm <= `effective_to`. Ngày nào tính là ngày vi phạm thì theo `ND168-D54` và `ND238-D21` trong
`application_rules.json`: hành vi đã kết thúc thì theo nghị định có hiệu lực lúc thực hiện.

Nghị định 238/2026/NĐ-CP sửa Nghị định 168/2024/NĐ-CP bằng cách thêm, bỏ cụm từ, và **không có văn bản hợp nhất chính thức** của hai nghị định. Vì
vậy điểm bị sửa có hai dòng: dòng đến 2026-08-14 và dòng từ 2026-08-15. Cả hai giữ `quote` của bản gốc; dòng sau thêm `amendment` với câu sửa
nguyên văn. Không tự ghép lời văn mới rồi gọi là trích dẫn.

## Văn bản đã đọc

| Văn bản | Ban hành | Hiệu lực | Quan hệ | Đã đọc |
|---|---|---|---|---|
| Luật Trật tự, an toàn giao thông đường bộ **36/2024/QH15** | 27/06/2024 | 01/01/2025 | Thay Luật Giao thông đường bộ 23/2008/QH12. Bị Luật 118/2025/QH15 sửa từ 01/07/2026 | Các điều về quy tắc giao thông dùng ở đây, Điều 58, 88 |
| Luật **118/2025/QH15** sửa 10 luật về an ninh, trật tự | 10/12/2025 | 01/07/2026 | Điều 7 sửa Luật 36/2024. Không đổi câu nào được trích ở đây | Điều 7, Điều 11 |
| Văn bản hợp nhất **55/VBHN-VPQH** | 23/03/2026 | theo luật gốc | Hợp nhất Luật 36/2024 và Luật 118/2025 | So từng điều với Luật gốc |
| Nghị định **168/2024/NĐ-CP** (xử phạt, trừ điểm) | 26/12/2024 | 01/01/2025 | Bị Nghị định 238/2026 sửa (không thay) | Điều 4, 5, 6, 7 khoản 1 và 2, 50, 51, 53, 54 |
| Nghị định **238/2026/NĐ-CP** sửa Nghị định 168/2024 | 26/06/2026 | 15/08/2026 | Sửa lời văn bốn điểm của Điều 6 có trong bảng và điểm đ khoản 1 Điều 50; **không đổi mức tiền hay điểm trừ** của dòng nào ở đây | Điều 2, 17, 19, 20, 21 |
| Thông tư **38/2024/TT-BGTVT** (tốc độ, khoảng cách) | 15/11/2024 | 01/01/2025 | Thay Thông tư 31/2019/TT-BGTVT. Chưa thấy văn bản sửa | Điều 3 đến 12 |
| **QCVN 41:2024/BGTVT** (Thông tư 51/2024/TT-BGTVT) | 15/11/2024 | 01/01/2025 | Thay QCVN 41:2019/BGTVT. Chưa thấy văn bản sửa | Phần về biển trong game; Phụ lục G (vạch) chưa đọc |
| Nghị định **336/2025/NĐ-CP** (xử phạt trong hoạt động đường bộ) | 22/12/2025 | 01/03/2026 | Không sửa Nghị định 168/2024 | Điều 25, 26, 27 |
| Luật Đường bộ **35/2024/QH15** | 27/06/2024 | 01/01/2025 | | Chỉ điều về hiệu lực |

Số Công báo, URL và SHA-256 của từng file ở `sources.json`.

Nguồn không vào được từ máy dựng ngày 2026-12-25: `vbpl.vn` (trang chạy bằng JavaScript, không đọc được bằng máy), `moc.gov.vn`,
`tieuchuan.vsqi.gov.vn` (không kết nối được), ô tìm kiếm của `vanban.chinhphu.vn`. Việc tìm văn bản sửa đổi vì thế dựa vào tìm kiếm của Công báo và
lời của chính các văn bản.

## Thêm hoặc cập nhật một văn bản

1. Tìm văn bản ở nguồn chính thức (Công báo `congbao.chinhphu.vn`, Cổng thông tin điện tử Chính phủ `vanban.chinhphu.vn`, cổng của bộ ban
   hành). Trang tổng hợp, báo chí chỉ dùng để biết số hiệu.
2. Tải file về một thư mục trong `.scratch/` (không đưa vào git), tính SHA-256, ghi vào `sources.json`: số hiệu, ngày ban hành, ngày hiệu lực
   **đọc từ điều về hiệu lực trong văn bản**, URL, giờ tải, quan hệ với văn bản cũ (`sua_doi`, `thay_the`, `hop_nhat`).
3. Đọc điều về hiệu lực và điều chuyển tiếp trước, rồi mới tới các điều cần dùng.
4. Mỗi mức phạt, mỗi con số một dòng. `quote` chép từ văn bản, không gõ theo trí nhớ. Chưa đọc tới thì để `chua_doi_chieu` và ghi lý do.
5. Văn bản mới **sửa** một điểm đã có: đặt `effective_to` cho dòng cũ là ngày trước ngày hiệu lực mới, thêm dòng mới với `id` có đuôi `@ngày` và
   trường `amendment`. Văn bản mới **thay** văn bản cũ: đặt `effective_to` cho mọi dòng cũ và `effective_to` của văn bản trong `sources.json`;
   không xóa dòng cũ, vì chuyến đi đã lưu vẫn cần mức phạt của ngày đó.
6. Sửa `checked_on`, số dòng trong `manifest.json`, bảng "Văn bản đã đọc" ở trên, và xem lại `game_numbers.json`.

Các file JSON do [`tools/laws/`](../../tools/laws/README.md) dựng: script cắt câu trích thẳng từ văn bản đã tải và so lại từng câu. Sửa bảng thì sửa cả script cho khớp.

## Chưa có trong bảng

- Ý nghĩa từng loại vạch kẻ đường (QCVN 41:2024 Phụ lục G): phải đọc trước khi phát hiện "đè vạch".
- Sai số của thiết bị đo tốc độ: không thấy trong các văn bản đã đọc.
- Thủ tục xử phạt qua thiết bị kỹ thuật (Điều 47 Nghị định 168/2024, đã bị Nghị định 238/2026 sửa): chưa đọc.
- Khoản 1a và điểm m khoản 3 Điều 6 (trẻ em trên ô tô), khoản 12 đến 14 (lạng lách, đánh võng), các điểm về chở người, chở hàng, xe kéo.
- Xe mô tô, xe gắn máy (Điều 7) và các loại xe khác.
