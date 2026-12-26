# `data/scenarios/`: tình huống bất ngờ và xe đỗ

Mỗi mạng đường một file, tên trùng mã mạng (`ha_noi_hai_phong_01.json`); mạng không có file thì không có tình huống. Lõi đọc và diễn bằng
`crates/core/src/traffic/scenario/`. File sai thì báo ngay lúc đọc, mỗi dòng một chỗ sai.

**Mọi con số ở đây (giây, mét, m/s², tỉ lệ) là `[ước]` của dự án**, chọn cho người chơi kịp xử lý, không lấy từ văn bản nào. Không ghi số hiệu luật hay mức phạt vào đây.

## Trường ngoài cùng

| Trường | Nghĩa |
|---|---|
| `version` | `1` |
| `rhythm` | `first`: giây lái trước tình huống đầu tiên; `apart`: nghỉ sau mỗi tình huống, không dưới 120; `again`: cùng một tình huống thì nghỉ chừng này. Không bao giờ có hai cái cùng lúc |
| `parked` | xe đỗ trên vỉa hè: `id`, `model` (mã trong `data/traffic/vehicles.toml`), `segment`, `side` (`left`, `right` theo chiều của đoạn), `s` giữa xe, `from_kerb` từ bó vỉa tới hông xe. Phải chừa ít nhất 1 m vỉa hè. Người đi bộ đi vòng, xe người chơi va vào được |
| `scenarios` | `id`, `name`, và `cases`: các cách diễn ra. Mã đầy đủ của một cách là `<tình huống>/<cách>` |

## Một cách diễn ra

| Trường | Nghĩa |
|---|---|
| `places` | các chỗ xảy ra, trên một làn của một đoạn. Không có người: `s` [từ, tới] là chỗ người chơi đang ở lúc bắt đầu. Có người: `at` là lý trình chỗ bước xuống, `cover` là xe đỗ che, `at` phải ngay sau đầu phía xa của xe ấy; chỉ ở phố mỗi chiều một làn |
| `trigger` | mọi điều phải cùng đúng, xem dưới |
| `roles` | tên vai và người đóng: xem dưới. Một vai xe, một vai người, hoặc mỗi thứ một |
| `reaction` | từ lúc người chơi **nhìn thấy được** dấu hiệu tới lúc phải phanh: ít nhất chừng này giây. Không dưới 1,5. Tính bằng tốc độ và mức tăng tốc lúc đó, mức phanh của xe người chơi (đã trừ hao) và khoảng cách thật; không đủ thì **không bắt đầu** |
| `within` | còn dư hơn chừng này giây thì chưa bắt đầu, để tình huống còn bất ngờ; tính như người chơi thôi tăng tốc. Không ghi là không giới hạn |
| `steps` | việc theo thứ tự: `at` giây sau lúc bắt đầu, `who` tên vai, `do` việc làm |
| `end` | `least`: xong sớm nhất; `most`: muộn nhất; `passed`: chờ người chơi vượt qua xe diễn chừng này mét. Xong thì xe chạy tiếp như thường, người lên vỉa hè |

`trigger`:

| Trường | Nghĩa |
|---|---|
| `speed_kmh` | [từ, tới], tốc độ người chơi |
| `chance` | 0 tới 1, rút một lần cho mỗi lần tới chỗ này, theo seed của giao thông |
| `after` | chưa lái đủ chừng này giây thì không |
| `action` | người chơi vừa làm: `signal_left`, `signal_right`, `change_lane`, `brake` |
| `clear_ahead` | `true`: không có ô tô nào giữa người chơi và chỗ xảy ra |
| `weather` | **chưa có**: thời tiết là việc của v0.7, ghi vào thì file bị từ chối |

`roles` (`take`): `car_ahead`, `car_beside`, `bike_at_kerb` lấy xe đang chạy có đuôi cách mũi xe người chơi `gap` [từ, tới] mét, ở cùng làn, làn bên, sát lề;
`person` là một người ra đứng sau xe đỗ khi người chơi còn cách hơn 62 m.

`do`:

| Việc | Vai | Nghĩa |
|---|---|---|
| `signal` | xe | xi nhan về phía làn người chơi |
| `hazard` | xe | hai xi nhan cùng nháy |
| `brake` `rate`, `share` | xe | phanh `rate` m/s² tới `share` lần tốc độ người chơi lúc bắt đầu, rồi giữ; 0 là dừng hẳn |
| `cut_in` `seconds` | xe | sang chỗ người chơi. Ô tô mất chừng này giây; xe máy dời theo tốc độ dời ngang của nó |
| `go` | xe | thôi diễn, chạy tiếp như thường |
| `walk` `beyond`, `speed` | người | bước xuống, dừng cách bó vỉa `beyond` m |
| `back` `speed` / `cross` `speed` | người | quay lại vỉa hè / sang hẳn bên kia |

## Thử

- `godot --path game -- --scenario <mã> [--seed n]`: mở cảnh ngay trước chỗ xảy ra; mã tình huống hay mã đầy đủ đều được.
  Người chơi xuất phát từ đứng yên ở làn của chỗ ấy; **đi khỏi làn đó thì tình huống không diễn ra**. Hai chỗ sau xe `xe_tai_pho_2_cuoi` thường cũng không: biển
  cho tăng từ 40 lên 50 km/h ngay trước đó, người chơi đang đạp ga nên phép tính từ chối.
- `cargo test -p carsml-core --test traffic_scenarios`: mỗi cách có người lái cẩn thận thoát được và người không phản ứng thì va chạm.
- `scripts/test-deep.sh scenarios`: 20 seed mỗi cách, mọi chỗ khai, người chơi đang chạy và xuất phát từ đứng yên. Chạy sau khi đổi số ở đây.
