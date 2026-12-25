# Dữ liệu mạng đường

Mỗi file là một mạng đường: nút, đoạn, mặt cắt, bãi đỗ và các tuyến đi. Mặt đường, vạch, bó vỉa, hộ lan, nút giao, va chạm, đồ thị làn và chỉ đường đều sinh từ
đây; sửa file là đổi được đường, không sửa code. Bộ đọc và kiểm là `crates/core/src/road/`.

| File | Nội dung |
|---|---|
| `ha_noi_hai_phong_01.json` | Tuyến đang chơi: bãi đỗ, phố, đại lộ, ngoại thành, đường dẫn, cao tốc, lối ra, bãi đỗ cuối; 6,8 km. Hình học tự dựng theo đặc trưng hành lang, không phải bản sao đường có thật |
| `san_tap.json` | Sân tập lái, mở từ mục Học lái: chuồng, ô ghép xe song song, làn tập côn, dốc 9 %, đường hẹp quay đầu. Kích thước `[ước]` theo cỡ xe trong game, không phải sa hình sát hạch |
| `cao_toc_mau.json` | Đoạn cao tốc mẫu 4 km của v0.1; mở bằng `--road cao_toc_mau`, nhiều test còn dùng |
| `thu_nut_giao.json` | Mạng thử: ngã tư, ngã ba, nhập, tách, đường dẫn, bãi đỗ. Dùng cho test, và làm ví dụ cho mọi khóa ở dưới |

Xem sau khi sửa: `godot --path game -- --road-view <tên file>` (R đọc lại, L tắt mở chú thích, F về toàn cảnh). Lỗi dữ liệu hiện ngay trên màn hình, kèm số dòng.
Kiểm bằng lệnh: `cargo test -p carsml-core --test road_network --test road_mesh --test road_route`.

## Quy ước

- Mét, độ, km/h. Trục như Godot: `x` sang đông, `z` xuống nam, `y` lên cao. `at` luôn là `[x, z]`.
- **Lý trình** `s` tính từ nút `from` của đoạn. Hướng 0 độ là -z (bắc), dương là quay phải.
- **Số làn**: dương chạy từ `from` tới `to` và nằm bên phải; âm là chiều ngược lại. 1 là làn sát tim đường.
- Khóa lạ là lỗi, để gõ sai tên khóa thì biết ngay. Ghi chú tự do đặt ở `ghi_chu`.

## Khóa ở gốc

| Khóa | Ý nghĩa |
|---|---|
| `format`, `version` | Luôn là `"carsml-roads"` và `1`. Đổi định dạng thì tăng `version` |
| `name`, `ghi_chu` | Tên, ghi chú (danh sách chuỗi) |
| `field_level` | Cao độ mặt đất quanh đường, mặc định -1.5 |
| `grip` | Độ bám so với nhựa khô, mặc định 1 |
| `sections`, `nodes`, `segments`, `parkings`, `yard`, `routes` | Xem dưới |

## `sections`: mặt cắt ngang

`{"tên": {...}}`, nhiều đoạn dùng chung một mặt cắt.

| Khóa | Ý nghĩa |
|---|---|
| `class` | `street` (phố), `ramp` (đường dẫn), `expressway` (cao tốc). Quyết định kiểu vạch và các ngưỡng kiểm |
| `surface` | `asphalt` (mặc định) hoặc `concrete` |
| `speed_kmh`, `min_kmh` | Giới hạn tốc độ, tốc độ tối thiểu |
| `median` | `{"kind": "barrier" hoặc "kerb", "half_width": m}`; không ghi là không có dải phân cách |
| `right`, `left` | Từng bên đường. Không ghi `left` thì giống `right`. Đường một chiều: `left` có `"lanes": 0` |
| `markings` | `center`: `none`, `yellow_dashed`, `yellow_solid`, `yellow_double`; `lanes`, `edge`: `none`, `dashed`, `solid`. Không ghi thì theo `class` |
| `verge` | `false` để bỏ mái taluy, khi cảnh hai bên tự có nền |

Một bên đường, từ tim ra mép: dải phân cách, `inner` (dải an toàn), `lanes` x `lane_width`, `shoulder` (lề, làn khẩn cấp), `strip` (tới mép ngoài), rồi `border`
(`guardrail`, `kerb`, `town`, `none`) và `sidewalk` (vỉa hè, chỉ khi `border` là `kerb` hoặc `town`).

`town`: bó vỉa và vỉa hè do cảnh khu phố dựng (`game/world/route_scenery.gd`); lõi chỉ chừa chỗ. Chỗ có bãi đỗ thì dùng `kerb`, vì lõi biết hạ bó vỉa ở cổng.

## `nodes`: nút

| Khóa | Ý nghĩa |
|---|---|
| `id`, `at`, `y` | Tên, vị trí, cao độ (mặc định 0). Đoạn nối vào nút đi theo khi dời `at` |
| `junction` | `{"corner_radius": 8, "crosswalks": true, "links": [...], "signals": {...}}`. Nút có từ ba đoạn trở lên tự là nút giao; ghi khóa này để chỉnh, hoặc để hai đoạn gặp nhau gãy góc |
| `ramps` | `{"id đường dẫn": làn}`: đường dẫn nhập vào, hoặc tách ra từ, làn đó của cao tốc |
| `traffic` | `{"flow": 0.6}`, chỉ ở đầu cụt: lượng xe do máy lái vào và ra ở đây so với các đầu khác, từ 0 (không có) tới 100; không ghi là 1. Xe chỉ vào và rời mạng ở các đầu cụt |

Nút có hai đoạn thẳng hàng là chỗ nối liền: mặt cắt hai bên khác nhau thì vuốt dần (`taper`), làn dư mất dần trong đoạn có nhiều làn hơn.

**Nhập, tách**: hai đoạn cao tốc gặp nhau ở nút, một đoạn có thêm làn phụ, và `ramps` nói đường dẫn nối vào làn nào. Vị trí cuối của đường dẫn tự tính theo làn đó.
Chỗ nhập thì làn phụ nằm ở đoạn sau nút; chỗ tách thì ở đoạn trước nút.

Liên kết làn trong nút giao tự sinh: làn trong rẽ trái hoặc đi thẳng, làn ngoài rẽ phải hoặc đi thẳng. Muốn khác thì ghi `links`, thay toàn bộ:
`[{"from": ["pho_nam", 1], "to": ["pho_tay", -1]}, ...]`.

**Đèn tín hiệu**: `"signals": {"offset": 0, "yellow": 3, "all_red": 2, "phases": [{"green": 22, "arms": ["pho_nam", "pho_vong"], "turns": ["left"]}]}`. Các pha chạy
lần lượt: xanh, vàng, rồi mọi hướng đỏ `all_red` giây. `arms` là các đoạn vào nút được đi; `turns` (`straight`, `left`, `right`, `u_turn`) là pha riêng cho hướng rẽ đó, khi
ấy các pha không ghi `turns` thôi cho rẽ hướng đó. Xe rẽ trái chung pha với xe đối diện thì phải nhường, nên không tính là xung đột. Nút không ghi `signals` thì không có
cột đèn. Lõi báo lỗi khi hai làn cắt nhau cùng xanh, xanh dưới 15 giây, vàng ngoài 3-6 giây, hay có nhánh không bao giờ xanh.

**Đường ưu tiên**: nút không đèn ghi `"priority": ["đoạn", "đoạn"]` trong `junction`: xe từ các đoạn khác phải nhường. Không ghi thì nhường xe đến từ bên phải. Rẽ trái
luôn nhường xe đi ngược chiều. Nút có đèn mà ghi khóa này là lỗi.

**Xe do máy lái**: `"traffic": {"density": true}` ở gốc file là mạng có xe theo mức mật độ mà người chơi chọn: số xe trên mỗi km làn theo loại đường và khu, tỉ lệ các
loại xe ở `data/traffic/density.toml`; kích thước xe và cách lái ở `data/traffic/vehicles.toml`. Xe máy không lên đường dẫn và cao tốc. Mạng không ghi thì dùng danh sách
`traffic` của tuyến: xếp đúng các xe đó lúc mở cảnh.

**Người đi bộ**: `"people": {"trung_tam": 70, "dan_cu": 55, "ven_do": 25}` trong `traffic` là số người giữ trên vỉa hè của từng `zone` `[ước]`; không ghi là không có ai.
Chỉ khu có vỉa hè (`trung_tam`, `dan_cu`, `ven_do`) mới nhận. Cây, cột, xe đỗ mà họ phải tránh nằm ở `data/people/sidewalk_<mã file>.json`: đổi đoạn đường trong phố thì ghi lại
file đó bằng `godot --headless --path game -s res://dev/traffic_sidewalk.gd`, không thì `hnhp_scene` báo FAIL.

## `segments`: đoạn

| Khóa | Ý nghĩa |
|---|---|
| `id`, `name`, `from`, `to`, `section` | Tên, nút đầu, nút cuối, mặt cắt |
| `zone` | Cảnh hai bên: `trung_tam`, `dan_cu`, `ven_do` (dãy nhà phố), `ngoai_thanh` (nhà lẻ, ruộng, chuối, tre), `dong_trong` (mặc định: đồng, cây) |
| `bridges` | `[{"s": [đầu, cuối], "piers": [s, ...]}]`: khoảng đi trên cầu, có dầm, mố và trụ, không có taluy. Dầm dày 1,1 m |
| `points` | Các đỉnh của đường gãy khúc: `{"at": [x, z], "radius": R, "spiral": L}`, vuốt tròn bằng bán kính R, đường cong chuyển tiếp dài L. Không ghi là đường thẳng |
| `alignment` | Cách ghi thay cho `points`: `{"origin": {"s", "at", "heading_deg"}, "initial_radius", "parts": [[dài, bán kính cuối], ...]}`. Bán kính dương là cong phải, 0 là thẳng. Nút hai đầu không cần `at` |
| `profile` | `[[s, cao độ], ...]`, thêm số thứ ba là độ dốc %. Hai đầu lấy cao độ của nút |
| `speed_kmh`, `speeds` | Đổi giới hạn cho cả đoạn; `[[s, km/h], ...]` đổi từ lý trình s trở đi |
| `taper` | Chiều dài vuốt khi mặt cắt đổi |
| `lead` | Chỉ cho đường dẫn: `{"length", "radius", "spiral"}`, phần chạy sát cao tốc trước khi nhập hoặc sau khi tách |
| `slots` | Chỗ dành cho biển, đèn, camera: `{"id", "kind", "s", "side": "right"/"left"/"median", "offset"}`. `kind`: `sign`, `speed`, `signal`, `camera`; chỗ `sign` chưa ghi `signs` là chỗ để dành, game không dựng gì; chỗ có biển thì ghi thêm `signs`, `direction`, `size`, `mount`, xem [data/signs](../signs/README.md) |

Vạch dừng, vạch người đi bộ, chỗ cột đèn ở mỗi vạch dừng của nút có `signals`, và biển P.127 cho cả hai chiều ở mỗi lần đổi giới hạn tự sinh (trừ khi đã khai biển tốc
độ trong vòng 20 m); đọc bằng `CarSmlRoads.stop_lines()` và `spots()`.

## `parkings`: bãi đỗ

`{"id", "name", "segment", "side", "s": [đầu, cuối], "gate": [đầu, cuối], "depth": 12, "stall": [rộng, dài]}`. Bãi nằm sát mép ngoài của đoạn, cổng nằm trong bãi.

## `yard`: vật của sân tập

Chỉ mạng dùng cho bài tập lái (`data/lessons/`) mới có. Mọi chỗ là `[x, z]`, `heading_deg` 0 là bắc (-z), dương là quay phải; cao độ lấy theo mặt đường.
Vạch vẽ sẵn vào lưới đường; cọc, xe đỗ, hàng rào, nhà do `game/world/yard.gd` dựng. Mã của ô, vạch, hàng cọc, cổng không được trùng nhau.
Ô, vạch, hàng cọc, xe đỗ ghi thêm `name`: tên dùng khi báo trượt cho người chơi.

| Khóa | Nghĩa |
|---|---|
| `stalls` | Ô đỗ, ô dừng: `id`, `at` (giữa ô), `heading_deg` (hướng đầu xe khi đỗ đúng), `size` [rộng, dài], `paint`: `open_front` (mặc định, hở phía đầu ô), `closed`, `none`; `color`: `white`, `yellow` |
| `lines` | Vạch: `id`, `points`, `color` |
| `cones` | Hàng cọc tiêu: `id`, `points`, `every` (có thì rải dọc đường gãy khúc, cách nhau nhiều nhất chừng đó mét) |
| `gates` | Vạch ảo xe phải qua: `id`, `at`, `heading_deg` (chiều đi), `width` |
| `cars` | Xe đang đỗ: `model` trong `data/traffic/vehicles.toml`, `at`, `heading_deg`, `size` [rộng, cao, dài] |
| `fences`, `buildings`, `houses` | Hàng rào (các đường gãy khúc), nhà (`text` trên biển, `at`, `size` [rộng, cao, sâu], mặt tiền nhìn theo `heading_deg`), dãy nhà phố phía ngoài (`from`, `to`) |

## `routes`: tuyến đi

Một tuyến là dãy đoạn, nhìn như một con đường duy nhất có lý trình riêng tính từ đầu tuyến. Game lấy tuyến đầu tiên khi không chỉ rõ.

| Khóa | Ý nghĩa |
|---|---|
| `id`, `name`, `destination` | Tên tuyến, chữ trên màn hình dẫn đường |
| `start_name` | Tên điểm đầu ở màn hình chọn tuyến; không ghi thì lấy tên đường ở đó |
| `difficulty` | `easy`, `medium`, `hard`; không ghi thì hiện "Chưa ghi" |
| `status` | Dữ liệu đáng tin tới đâu, viết cho người chơi đọc; không ghi thì hiện "Qua bộ kiểm tự động, chưa đối chiếu thực địa" |
| `segments` | Tên các đoạn theo thứ tự; `"-tên"` là đi ngược |
| `start`, `start_lane`, `finish` | Điểm đầu, làn lúc đầu, điểm cuối |
| `start_stall` | `["bãi đỗ", ô]` thay cho `start`: xe đứng sẵn trong ô đỗ đó (đếm từ 0), mũi quay ra lối đi. Chọn ô nằm ngang cổng |
| `traffic_route` | Không còn tác dụng: từ V04-01 xe do máy lái chạy khắp mạng, không theo một tuyến. File cũ có ghi thì vẫn đọc được |
| `internal` | `true`: đường của xe giao thông hay của bài thử, không hiện ở màn hình chọn tuyến |
| `about` | Hồ sơ tuyến, xem dưới; không bắt buộc |
| `limits` | Ra khỏi khoảng này thì trò chơi đưa xe về điểm đầu; mặc định cả tuyến |
| `first_km`, `gantries`, `boards` | Số cột kilomet đầu, giá long môn, biển |
| `traffic` | Xe xếp sẵn lúc mở cảnh, cho mạng không ghi `traffic` ở gốc file; mạng có ghi thì bỏ qua danh sách này |

Mọi tuyến không có `internal` của mọi file ở đây tự hiện trong màn hình chọn tuyến, trừ các mạng thử kể ở `TEST_ROADS` trong `game/ui/route_menu.gd` (xem chúng: thêm tham số `--test-roads`). Chiều dài, thời gian (chạy đúng giới hạn tốc độ), loại đường và các đường khác
tới cùng đích do lõi tính, không ghi trong file. GPS lấy tên đường từ `name` của đoạn, và chỉ dẫn đường theo liên kết làn có thật.

Chỗ trên tuyến ghi bằng một số (lý trình dọc tuyến) hoặc `["đoạn", s]`.

`about`: `end_name`, `minutes` (thời gian ước tính), `road_types`, `directions` (chiều đi được), `weather`,
`traffic_note`, `map_version`, `data_source`, `validation_status`. Chiều dài lấy từ hình học: `length`, và quãng phải lái là `finish - start`.

Chỗ `sign` không ghi `signs` là chỗ để dành: không lỗi, không dựng gì, nhưng cây và cột vẫn tránh ra.

## Điều được kiểm

File sai thì không dựng gì cả, và mỗi lỗi nêu dòng, tên và lý do. Các ngưỡng là số ước để bắt lỗi nhập liệu, **không phải tiêu chuẩn thiết kế đường**.

| Lỗi | Ngưỡng |
|---|---|
| Đoạn hở: thiếu nút, hoặc `alignment` không tới nút của nó | 0,5 m |
| Hai đoạn nối nhau gãy góc ở nút không phải nút giao | 0,5 độ |
| Bán kính quá nhỏ | phố 12 m, đường dẫn 30 m, cao tốc 250 m |
| Dốc quá lớn | phố 10 %, đường dẫn 8 %, cao tốc 6 % |
| Làn không nối: làn cụt ở nút, đoạn không có làn nào đi vào, `ramps` hay `links` chỉ sai làn | |
| Chồng lấn giữa hai đường không cùng nút, chênh cao dưới tĩnh không | 4,5 m |
| Trụ cầu đứng trên mặt đường của đoạn bên dưới | |
| Biển: mã lạ, thiếu chữ hoặc số, biển tốc độ khác giới hạn ở chỗ đó | |
| Đèn: xem mục Đèn tín hiệu; nhánh có đèn mà không có vạch dừng hay chỗ cột đèn | |
| Tuyến không đi được: không có làn nào nối hai đoạn, hoặc điểm nằm ngoài tuyến | |
