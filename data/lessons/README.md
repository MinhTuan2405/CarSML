# `data/lessons/`: bài tập lái

Mỗi bài một file `<id>.json`. Lõi đọc và xét bằng `crates/core/src/lesson/`, game đưa vào màn hình **Học lái** (`game/lessons/`).
Thêm bài là thêm file, không sửa code, miễn là chỉ dùng các điều kiện dưới đây.

**Mọi ngưỡng (độ lệch, số giây, số cm tụt dốc, số lần đổi chiều) và kích thước sân là số `[ước]`**, chọn theo cỡ xe trong game để tập được.
Đây không phải thang điểm hay sa hình của kỳ sát hạch, và chưa đối chiếu với văn bản nào.

## Các trường

| Trường | Nghĩa |
|---|---|
| `format`, `version` | `"carsml-lesson"`, `1` |
| `id`, `order` | mã bài (trùng tên file; kết quả lưu theo mã này) và thứ tự trong danh sách |
| `title`, `description`, `objective` | tên, mô tả, mục tiêu |
| `road`, `route` | file trong `data/roads/` và mã tuyến mà bài diễn ra; file đường phải có khóa `yard` |
| `vehicle` | `gearbox`: `auto` hoặc `manual`; `aids`: hỗ trợ được bật trong bài (`auto_clutch`, `auto_start`, `anti_stall`, `hill_start`, `simple_gearbox`), không ghi là tắt. Cài đặt của người chơi không đổi |
| `spawn` | chỗ xe lúc vào bài: `at` [x, z] là giữa thân xe, `heading_deg` 0 là bắc (-z), dương là quay phải |
| `restart` | chỗ xe khi tập lại, không ghi là `spawn` |
| `initial` | điều kiện đầu: `engine` là `running` hoặc `off` |
| `target` | ô được tô khung làm đích; bài có `course` thì khung nhảy theo chặng dừng đang phải làm |
| `course` | các chặng theo thứ tự: `{"gate": mã cổng}` hoặc `{"stop": {"area": mã ô, "seconds": s}}` |
| `success` | đạt khi **mọi** điều cùng đúng |
| `failure` | trượt khi **một** điều xảy ra |
| `steps` | các bước hướng dẫn: `text`, và `until` (mọi điều đúng thì sang bước sau). `{throttle}`, `{gear_r}`... trong câu được thay bằng tên phím đang gán |

## Điều kiện dùng trong `success` và `until`

| `type` | Đúng khi |
|---|---|
| `in_stall` `stall`, `angle_deg` | bốn góc thân xe trong ô, đầu xe lệch hướng ô không quá `angle_deg` |
| `still` `seconds` | đứng yên liền chừng đó giây |
| `parked` | ở P, giữ phanh tay, hoặc phanh đỗ đang giữ |
| `engine_running` | máy đang nổ |
| `gear` `is` | `reverse`, `neutral`, `forward` |
| `course` `legs` | xong `legs` chặng đầu; không ghi là hết |
| `near` `at`, `radius` | giữa thân xe cách điểm không quá `radius` m |

## Điều kiện dùng trong `failure`

| `type` | Trượt khi |
|---|---|
| `touch_cone` | thân xe chạm đế cọc |
| `touch_line` `lines` | thân xe đè một trong các vạch |
| `hit` | chạm xe đang đỗ |
| `rollback` `cm` | trôi ngược quá mức đó khi không ở số lùi |
| `stalls` `most` | chết máy nhiều hơn chừng đó lần |
| `time` `seconds` | quá giờ |
| `direction_changes` `most` | đổi giữa tiến và lùi nhiều hơn chừng đó lần |
| `outside` `area` | giữa thân xe ra khỏi khung [x nhỏ, z nhỏ, x lớn, z lớn] |
| `parked_badly` `stall`, `angle_deg`, `seconds` | đã đỗ quanh ô mà một góc còn ngoài ô, hoặc còn chéo |
| `wrong_order` | tới chặng sau khi chưa xong chặng trước |

"Thân xe" là hình chữ nhật dài x rộng trong `data/vehicles/`, không tính gương.
