# CarSML

Game mô phỏng lái ô tô ở Việt Nam: Godot 4.8 lo hình ảnh và giao diện, Rust lo mô phỏng, chạy trên Windows 10/11.
Yêu cầu đang có hiệu lực: [MASTER_PROMPT.md](tickets/master-prompt/MASTER_PROMPT.md). Việc cần làm: [tickets/](tickets/README.md).

Mỗi phiên đọc file này và [STATUS.md](STATUS.md) trước, cập nhật `STATUS.md` trước khi dừng. Quyết định và lý do nằm ở
[DECISIONS.md](DECISIONS.md).

## Lệnh

| Lệnh | Việc |
|---|---|
| `scripts/build-all.sh` | Build và test toàn bộ, chạy được từ clone mới. Chạy trước khi merge. Khoảng 5 phút khi đã dựng sẵn |
| `scripts/check-environment.sh` | Báo công cụ còn thiếu |
| `scripts/test.sh --quick` | Tầng nhanh, trong lúc sửa: fmt, clippy, test lõi trừ mô phỏng dài, build `.so`, smoke test. Khoảng 20 giây khi đã dựng sẵn, ngân sách 2 phút. `--only <bài>...` chỉ build rồi chạy vài bài Godot, thí dụ `--only hnhp_queue menu-buttons` |
| `scripts/test.sh` | Tầng đầy đủ trên Linux: thêm mô phỏng 30 phút, mọi bài Godot headless. 2,5 tới 6,5 phút tùy số bài chạy cùng lúc. Cuối log có bảng thời gian (cũng ở `.scratch/logs/times.txt`) |
| `scripts/test-deep.sh traffic [seed đầu]` | Tầng sâu, chạy tay: 485 lượt giao thông 30 phút: mật độ ngoài mức game, có và không có người đi bộ, và sáu mức của game có người chơi lái. **Chỉ khi sửa `crates/core/src/traffic`, một lần trước khi báo xong, một dải seed chưa ai chạy.** 30 tới 37 phút với 8 luồng. Lượt hỏng thì chạy lại riêng: `scripts/test-deep.sh one <mạng> <ô tô> <xe máy> <người> <seed>` hoặc `one <mạng> <mức> <seed>` |
| `scripts/test-deep.sh scenarios` | 20 seed cho mỗi cách diễn của mỗi tình huống bất ngờ, khoảng 40 giây. Chạy khi sửa `data/scenarios` hay `traffic/scenario` |
| `godot --path game -- --scenario <mã> [--seed n]` | Mở cảnh ngay trước chỗ xảy ra một tình huống (`phanh_gap`, `cat_dau`, `nguoi_bang_ngang`, `xe_hong`, hoặc `cat_dau/xe_may_tat_le`...), lái bằng bàn phím; seed khác thì chỗ khác |
| `scripts/test-open-leave.sh [số lượt] [số tiến trình]` | Chạy tay: mở và rời cảnh lái 200 lượt trong lúc luồng phụ đang dựng, mặc định một tiến trình trên 4 lõi. Khoảng 9 phút. Chạy khi sửa `stream.gd` hay mã chạy ở luồng phụ |
| `cargo test -p carsml-core -- --nocapture` | Test lõi và in số đo của xe (0-100, quãng phanh, quay đầu) |
| `cargo test -p carsml-core --test trace -- --ignored --nocapture --test-threads=1` | In bảng diễn biến từng giây khi tăng tốc, phanh, bò, chạy hết tốc độ; dùng khi chỉnh thông số xe |
| `scripts/build-windows.sh` | Build DLL rồi xuất `build/windows/CarSML.exe`. Thiếu `game/models/` thì FAIL, trừ khi thêm `--allow-missing-models` |
| `scripts/package.sh [--fps-file <file>]` | Đóng gói bản phát hành vào `dist/`: ZIP, bộ cài `Setup.exe`, `SHA256SUMS`, `RELEASE_NOTES.md`. File FPS phải có dòng `Cách đo:`. Không đưa lên mạng |
| `scripts/test-package.sh` | Giải nén ZIP trong `dist/`, kiểm file, checksum, version, chạy smoke test và lái hết tuyến bằng Wine, thử bộ cài, rồi cho bản 0.0.1 (cả bản cài bằng bộ cài) tự cập nhật lên đúng ZIP đó; kèm ca âm |
| `scripts/test-installer.sh [thư mục dist]` | Cài, cài đè, gỡ bằng Wine; file riêng của người chơi phải còn. `CASES="real wipe traps refusals"` chọn ca. Khoảng 45 giây |
| `scripts/test-windows.sh` | Mở `CarSML.exe` bằng Wine trong container, chạy smoke test và lái hết tuyến |
| `scripts/test-update.sh` | Dựng thêm một bản version cao hơn, cho bản hiện tại tự cập nhật lên bản đó bằng Wine với máy chủ giả, kèm các ca lỗi |
| `scripts/test-update.sh --released <ZIP>...` | Cho bản đã phát hành (ZIP tải từ GitHub) tự cập nhật lên bản mới. Chạy tay khi đổi khuôn `SHA256SUMS`, ZIP hay danh sách file |
| `scripts/test-update-live.sh [version]` | Cập nhật THẬT qua HTTPS từ GitHub Release: bản 0.0.1 tự lên bản mới nhất, so file với ZIP tải về. Cần mạng, không nằm trong `build-all.sh`: **chạy tay sau mỗi lần phát hành** |
| `scripts/shoot-menus.sh [thư mục]` | Chụp mọi màn hình menu ở ba cỡ cửa sổ và cabin ở ba mức đồ họa (cần GPU). Thiếu ảnh thì FAIL |
| `scripts/benchmark.sh [số lần] [--low-beam\|--high-beam] [--small-window] [--town\|--town-drive] [--at pho\|duong_dan\|cao_toc] [--quality low\|medium\|high] [--density <mức>] [--whole-route] [--opening] [--night]` | Đo FPS trong cabin ở 1080p, ba gương bật, xe đang chạy (cần GPU), trên cao tốc mẫu; `--at` đo trên tuyến đang chơi; `--whole-route` lái hết tuyến, ghi khung hình dài kèm lý trình và bộ nhớ; `--opening` đo lúc mở cảnh, thêm `--models-ready` nếu coi như menu đã đọc model. Mốc 60 FPS tính bằng `3 --small-window` (vẽ đủ 1080p, bỏ khâu chép hình của Xvfb). Báo số thì ghi cách đo |
| `tools/shoot.sh [close\|drive\|gauges\|lights\|seat\|shifter\|camera\|chase\|body\|manual\|roads\|signs\|town\|gps\|route\|quality\|density\|people\|traffic\|scenario\|lessons\|hud]` | Chụp ảnh trong game (cần GPU); từng chế độ chụp gì xem đầu file. Mỗi chế độ có danh sách ảnh phải ra: thiếu ảnh, bị cắt, có `ERROR` thì FAIL. Thêm ảnh thì thêm vào danh sách |
| `godot --path game -- --road-view [file]` | Xem mạng đường trong `data/roads/` từ trên xuống: nút, làn, tốc độ, lỗi dữ liệu. R đọc lại file |
| `tools/record_car_audio.sh [gearbox]` | Thu tiếng máy, lốp, gió theo kịch bản 37 giây, hoặc tiếng hộp số 20 giây, rồi đo bản thu. Kết quả không phụ thuộc tải máy |
| `godot --path game -- --town-sample` | Lái thử ở ngã tư đô thị mẫu bằng bàn phím |
| `godot --path game -- --road <mã file> [--route <mã tuyến>]` | Mở mạng đường khác tuyến mặc định, thí dụ `cao_toc_mau`. Tuyến mặc định là hằng `ROAD` trong `main.gd` |
| `tools/town/*.py` | Dựng ảnh của khu phố vào `game/world/town/tex/` (đã có trong git, chỉ chạy khi sửa): `fetch_sources.py` tải nguồn, rồi `make_surfaces.py`, `make_signs.py`, `bake_leaves.py` (Blender) |
| `uv run tools/signs/draw_atlas.py [--sheet ảnh.png]` | Vẽ lại tấm ảnh biển báo từ `data/signs/signs.json` (đã có trong git, chỉ chạy khi sửa hình hay thêm mã). `--check`: chữ không chạm mép ô, ảnh khớp mã |
| `tools/laws/*.py` | Tải văn bản gốc, dựng lại `data/laws/vietnam/`, đếm số hiệu biển (đã có trong git, chỉ chạy khi sửa bảng luật; [README](tools/laws/README.md)) |
| `scripts/test-shoot.sh` | Thử phần báo lỗi của ba script chụp ảnh và thu âm bằng Godot giả (nằm trong `build-all.sh`) |
| `tools/build_models.sh` | Dựng `game/models/` từ file gốc, khoảng 2 phút |
| `tools/build_models.sh people` | Dựng riêng người đi bộ, người lái và xe máy, khoảng 1 phút; lần đầu tải nguồn khoảng 0,9 GB. Ghi lại `data/people/models.json` |
| `scripts/clean-worktrees.sh [--apply] [--main] [--into <nhánh>] [--keep <tên>]` | Liệt kê thư mục build ở các worktree đã gộp; `--apply` mới xóa. `--main` dọn thêm `dist/`, `build/` của checkout chính |
| `scripts/setup-windows-target.sh` | Giải nén export template, dựng image MinGW + Wine (hai lệnh trên tự gọi) |

Log nằm trong `.scratch/logs/`. Đường dẫn công cụ đổi bằng biến môi trường `GODOT`, `GODOT_TEMPLATES_TPZ`, `CARGO_HOME`, `RUSTUP_HOME`;
mặc định xem `scripts/lib.sh`.

Mở project trong Godot lần đầu phải có `game/bin/libcarsml_godot.so`, nên chạy `scripts/test.sh` trước.

## Cấu trúc

- `crates/core`: lõi mô phỏng, Rust thuần. Không thêm phụ thuộc Godot. Logic và test nằm ở đây.
- `crates/core/src/vehicle`: vật lý xe, chạy nhịp cố định 60 Hz. Hỏi mặt đường và vật cản qua trait `World`.
  `body.rs` vật rắn, `suspension.rs` treo, `tire.rs` lốp, `sim.rs` gom lực, `driveline.rs` cần số và số tự động, `manual.rs` số sàn, côn, hỗ trợ, `engine.rs` máy,
  `sim/wheels.rs` phanh và tốc độ bánh, `sim/collide.rs` va chạm.
- `crates/core/src/road`: mạng đường. `data.rs` định dạng file, `build.rs` dựng mạng và gom lỗi, `check.rs` kiểm hình học, `lanes.rs` đồ thị làn, `place.rs` định vị,
  `route.rs` tuyến và tìm đường, `guidance.rs` chỉ dẫn, theo dõi xe, tìm đường lại, các đường khác tới đích, `mesh.rs` lưới vẽ và va chạm, `markings.rs` kích thước vạch.
- `crates/core/src/signs.rs`: thư viện biển báo; `road/signs.rs` kiểm biển và đèn khai trong mạng đường, trả lời "làn này đang đèn gì". `signals.rs`: chu kỳ đèn tín hiệu,
  chỉ là hàm của thời gian.
- `crates/core/src/traffic`: xe do máy lái, nhịp cố định 20 Hz, tất định theo seed. `spec.rs` đọc `data/traffic/vehicles.toml`, `map.rs` đường chạy dựng từ mạng, `follow.rs` giữ khoảng cách,
  `junction.rs` nhường và vào nút, `lanes.rs` đổi làn, `player.rs` tránh người chơi, `spawn.rs` vào ra ở đầu cụt, `body.rs` hộp xe và va chạm, `density.rs` bảng mức mật độ `data/traffic/density.toml`, `flow.rs` giữ số xe theo mức và cho xe vào ra ở chỗ khuất, `sight.rs` người chơi có thấy chỗ đó không, `detail.rs` ba vùng cập nhật theo khoảng cách, `bike.rs` xe máy (vị trí ngang liên tục, giữ chỗ trước khi dời, luồn, điểm mù), `sim.rs` ghép lại (`Traffic`). Ca nhỏ của xe máy ở `tests/traffic_bikes.rs`.
- `crates/core/src/traffic/walkers` (V04-03): người đi bộ, cùng nhịp với xe. `ways.rs` vỉa hè và chỗ qua đường thành lưới ô, vật chắn, khúc hẹp; `step.rs` đi, tránh nhau; `cross.rs` chờ, qua đường, xe nhường người; `spawn.rs` ra vào ở cửa nhà. Ca nhỏ ở `tests/traffic_walkers.rs`, bộ kiểm ở `tests/traffic_common/people.rs`.
- `crates/core/src/traffic/scenario` (V04-05): tình huống bất ngờ: `data.rs` đọc và kiểm `data/scenarios`, `mod.rs` lúc nào bắt đầu, `actors.rs` chọn vai và diễn từng bước, `margin.rs` người chơi còn kịp phản ứng không. Người lao ra đường ở `walkers/stray.rs`.
  Chỉ xe, người đang diễn được phạm luật, chỗ nào nới thì mã ghi rõ. Cả dòng xe chụp và nạp lại ở `traffic/snapshot.rs`: thêm trường vào `Traffic` thì trình biên dịch bắt khai ở đó. Ca nhỏ ở `tests/traffic_scenarios.rs`.
- `crates/core/src/law`: bộ đọc luật giao thông (`mod.rs` câu hỏi theo hành vi, xe, nơi, ngày; `data.rs` định dạng; `check.rs` bộ kiểm; `date.rs`). Số hiệu văn bản, điều khoản, mức tiền chỉ nằm trong `data/laws/`, không viết vào mã. Mức phạt hỏi bằng `Rule::penalty`.
- `crates/core/src/lights.rs`: luật đèn, xi nhan (nhịp nháy, tự trả), còi, gạt mưa.
- `crates/core/src/lesson`: bài tập: `data.rs` đọc `data/lessons/*.json`, `geometry.rs` thân xe với ô, vạch, cọc, `session.rs` xét từng nhịp (`Goal` để đạt, `Limit` để trượt, `Fault` nói vì sao và ở đâu). Bài mới từ các mảnh đang có thì chỉ thêm file dữ liệu. Sân của bài khai ở khóa `yard` của mạng đường (`road/yard.rs`).
- `crates/core/src/save`: chuyến đi đang lưu: định dạng có version và checksum (`format.rs`), ghi an toàn và bản dự phòng (`store.rs`). Trạng thái xe lấy ra, đặt lại ở
  `vehicle/sim/snapshot.rs`; thêm trường vào `VehicleSim` thì trình biên dịch bắt khai ở đó. Đổi hình dạng file lưu thì tăng `VERSION` và thêm một bước vào `MIGRATIONS`.
- `crates/core/src/update`: tự cập nhật: đọc bản phát hành, so version, checksum, giải nén an toàn, `apply.cmd` thay file.
- `installer/carsml.nsi`: bộ cài và bộ gỡ (NSIS, dựng trong Docker bằng `make_setup` của `scripts/package/stage.sh`). Bộ gỡ chỉ xóa file có tên trong `CarSML-files.txt` của gói:
  **không thêm lệnh xóa đệ quy nào chạm thư mục cài**. Hình vẽ bằng `uv run installer/draw_art.py`.
- `crates/godot`: cầu nối GDExtension, chỉ chuyển dữ liệu. Lớp gọi được từ GDScript: `CarSmlCore`, `CarSim` (xe; cách dùng ở `car_sim.rs`),
  `CarLights` (đèn; `car_lights.rs`), `CarSmlTrip` (file lưu chuyến đi; `trip.rs`), `CarSmlUpdater` (cập nhật; `updater.rs`), `CarSmlGpu` (danh sách card của Windows; `gpu.rs`), `CarSmlRoads` (mạng đường; `roads.rs`), `CarSmlTraffic` (xe do máy lái; `traffic.rs`), `CarSmlLaw` (luật giao thông; `law.rs`), `CarSmlLesson` (bài tập; `lessons.rs`).
- `data/vehicles/*.toml`: thông số xe, mỗi số ghi `[hãng]` hoặc `[ước]`; `sedan_d_mt.toml` là bản số sàn, chỉ khác `[transmission]`. `data/roads/*.json`: mạng đường và tuyến đi,
  định dạng ở [README](data/roads/README.md). `data/signs/signs.json`: biển báo, căn cứ và phần chưa đối chiếu của từng mã ([README](data/signs/README.md)). `data/laws/vietnam/`: quy định giao thông đã đối chiếu với văn bản gốc (mức phạt, điểm trừ, tốc độ, khoảng cách), dòng `chua_doi_chieu` không được dùng để phạt ([README](data/laws/README.md)). `data/traffic/vehicles.toml`: xe do máy lái và kiểu tài xế. `data/lessons/*.json`: bài tập ([README](data/lessons/README.md)). `data/people/`: `sidewalk_<mạng>.json` là các vật trên vỉa hè, đổi mạng đường hay cách bày vỉa hè thì ghi lại bằng `dev/traffic_sidewalk.gd`; bảng mô tả người và xe máy (node, clip, tốc độ bước, cách ghép; [README](data/people/README.md)). `data/scenarios/`: tình huống bất ngờ và xe đỗ của từng mạng ([README](data/scenarios/README.md)). `data/update.json`: nguồn cập nhật. Bản xuất chép `data/` ra cạnh exe.
- `game/`: project Godot. `boot.tscn` là cảnh khởi động: có tham số thử (xem `boot.gd`) thì chạy phần đó, không thì mở menu `ui/shell.gd`.
- `scripts/`: build và test; `scripts/tests/`: bảng bài Godot, ngân sách CPU, bộ chạy (`run.py`), ca âm của nó ở `scripts/test-runner.sh`. `tools/`: tải và xử lý model, chụp ảnh.

### Cảnh chơi trong `game/`

`main.gd` chỉ ghép các phần và theo dõi vị trí trên tuyến (đã đến, về điểm đầu). Mỗi việc một file:

| File | Việc |
|---|---|
| `world/road_path.gd` | Một tuyến đi nhìn như một con đường. Muốn đặt gì theo đường thì hỏi file này bằng (lý trình `s`, lệch ngang `x`); mặt cắt đổi theo `s` thì dùng `lane_x`, `edge_at`. `net` là cả mạng (`CarSmlRoads`) |
| `world/stream.gd` | **Tải cảnh theo đoạn** (`main.stream`): mỗi phần khai một `Piece` bằng `add`, lưới tính ở luồng phụ, luồng chính gắn theo ngân sách. Thêm vật dọc đường thì khai `Piece`, đừng dựng cả tuyến. `settle(chỗ)` trước khi đặt xe tới chỗ xa, `load_everything()` cho test cần cả mạng |
| `world/lod.gd` | Tầm vẽ theo mức đồ họa: gọi `Lod.give(node, tầm, loại)` thay cho gán `visibility_range_*`; biển, đèn dùng `FIXED` |
| `world/solids.gd` | Hình va chạm tĩnh gom vào một thân; vật ven đường thì gọi `roadside`, phần trên cao đánh dấu `HIGH` để chỉ camera tránh |
| `world/route_scenery.gd` | Khu phố, góc phố, nền đất, dây điện dọc tuyến, sinh từ `zone` của mạng đường; `follow` đổi ánh sáng theo chỗ xe đang ở. Vào cảnh sau `signs` |
| `world/suburb.gd` | Ngoại thành: nhà lẻ, xưởng, quán nước, ruộng, chuối, tre |
| `world/road.gd` | Đưa lưới đường của lõi vào cảnh: vật liệu, cột hộ lan, thân va chạm `Ground` và `Barriers` |
| `world/roadside.gd` | Biển, giá long môn, đèn, cọc, cây, nhà, đồng, núi. Thêm cột hay biển gần đường thì gọi `_solid_part`, `_block_pole` để xe va vào và camera tránh |
| `world/yard.gd` | Sân tập, dựng từ khóa `yard` của mạng đường: cọc (`topple`, `stand_up`), xe đỗ, hàng rào, nhà điều hành, cây. `stalls` là ô theo mã |
| `world/environment.gd` | Trời, nắng, các tầng bóng đổ, hiệu ứng màn hình; bản nhẹ cho gương. `--night` là trời tối để thử đèn, chỉ trong dev |
| `world/layers.gd` | Lớp vẽ nào camera chính thấy, lớp nào gương thấy; lớp va chạm `SOLID` (xe va vào) và `CAMERA_ONLY` (camera sau xe dò trước; cột và thân cây ở cả hai lớp) |
| `world/town/strip.gd` | **Khu phố**: một dải ven đường (hai điểm hoặc đường cong, bên, seed, khu) thành dãy nhà, vỉa hè, cột điện, cây, xe máy; cách gọi ở đầu file |
| `world/town/junction.gd` | Góc vỉa hè bo tròn, vạch đi bộ, vạch dừng, cột đèn tín hiệu, biển tên phố |
| `world/town/` còn lại | `house_plan.gd` chọn kiểu nhà từ seed, `house.gd`, `shopfront.gd` dựng nhà, `props.gd` đồ đạc, `motorbike.gd`, `trees.gd`, `poles.gd`, `kit.gd` gom mặt lưới, `materials.gd` và shader, `atmosphere.gd` ánh sáng trong phố |
| `world/signs/signs.gd` | Dựng cột, biển, giá long môn từ `spots` của mạng đường. Dựng dãy phố thì gọi `signs.keep_clear(strip)` trước `add_child` để cây không che biển |
| `world/signs/signals.gd` | Đèn tín hiệu: cột, bóng sáng, số đếm; `time` là đồng hồ đèn, `light_for(đoạn, làn, hướng)` trả đèn của một làn, `on_route(path)` các vạch dừng trên tuyến |
| `world/signs/` còn lại | `library.gd` đọc thư viện và bảng tra ảnh, `face.gd` xếp chữ và hình lên mặt biển, `sign_kit.gd` gom mặt lưới, `sign.gdshader` (phản quang), `lamp*.gdshader` bóng đèn và quầng |
| `player/player_car.gd` | Xe: chạy `CarSim`, bánh và vô lăng quay, vật liệu. `state` là trạng thái mới nhất cho đồng hồ, âm thanh |
| `player/keyboard.gd` | Bàn phím và tay cầm: làm mượt phím (cần, cò analog thì đi thẳng), giới hạn lái theo tốc độ, hỗ trợ sang số (`gear_assist`, `steer_sensitivity`), tín hiệu `pause_pressed`, `hint`. Đầu vào khác thì viết đối tượng có hàm `drive` như vậy rồi gán cho `car.driver` |
| `input/bindings.gd` | Gán phím, nút: đổi chỗ khi trùng, về mặc định, lưu ở `user://controls.json`. Input Map là nơi giữ kết quả; mặc định là `[input]` của `project.godot` |
| `input/gamepad.gd` | Tay cầm: vùng chết, đường cong lái, nút đang giữ, cắm rút; `Gamepad.in_use` là người chơi đang dùng tay cầm |
| `input/wheel.gd` | Vô lăng, bàn đạp, cần chữ H khi lái: góc đi thẳng vào xe, giành lái với phím, báo khi rút. Trục và nút số của thiết bị đã cân chỉnh không tới menu hay `gamepad.gd` |
| `input/wheel_profiles.gd` | Cân chỉnh theo từng thiết bị (`user://wheels.json`), đổi số đọc thô thành góc, bàn đạp, số. `fake` là thiết bị giả cho test |
| `input/wheel_capture.gd` | Nhận trục, chiều, nút từ động tác của người chơi |
| `input/rumble.gd` | Rung khi ABS, va chạm, cà hộ lan |
| `player/manual_feet.gd` | Phần số sàn của bàn phím và tay cầm: chân côn, phím lên xuống số, nút khởi động, câu nhắc về máy và số |
| `player/gearbox_setup.gd` | Đưa cài đặt hộp số và hỗ trợ vào xe, đổi file thông số khi người chơi đổi hộp số |
| `player/shifter.gd` | Cần số trong cabin: ô của từng số, đi theo rãnh; `at` là ô đang ở |
| `player/car_camera.gd` | Camera duy nhất của người chơi, đổi góc bằng chuyển cảnh ngắn giữa `driver_camera.gd` (ghế lái, nhìn quanh) và `chase_camera.gd` (sau xe, tránh vật cản); tự gọi `car.set_seen_from_inside` |
| `player/dashboard.gd` | Bảng đồng hồ sau vô lăng; `reading()` trả điều bảng đang hiện; kim vẽ tối đa 30 lần/giây, thứ cần hiện ngay thì gọi `request_redraw()` |
| `player/seat.gd` | Tư thế ghế, hướng gương: giới hạn, lưu riêng từng xe ở `user://seat.json`. `EYE` là mắt mặc định |
| `player/lights.gd`, `player/wipers.gd` | Đèn (vật liệu `Lamp_*`, nguồn sáng, cần xi nhan) và cần gạt mưa; `car.lights.state` là trạng thái mới nhất |
| `audio/car_audio.gd` | Tiếng máy, lốp, gió; `player_car.gd` tạo và cập nhật |
| `audio/control_audio.gd` | Tiếng xi nhan, còi, gạt mưa |
| `audio/gearbox_audio.gd` | Tiếng vào số, nghiến số, máy chết, phát theo sự kiện của lõi; tiếng đề ở `car_audio.gd` |
| `audio/mix_recorder.gd` | Thu bus ra WAV khớp từng mẫu với kịch bản, cho các cảnh thu thử |
| `player/mirrors.gd` | Ba gương |
| `player/navigator.gd` | Chỉ đường của chuyến: đi sai thì tìm đường lại ở luồng phụ rồi đổi `main.path`. `state`, `reading` là điều GPS và HUD đọc. Cảnh hai bên và giao thông vẫn theo tuyến trong file |
| `player/gps.gd`, `player/gps_face.gd` | Màn hình GPS giữa táp-lô: bản đồ; các dải chữ. `content()` là điều đang nói, `press()` nhận phím `gps_*` |
| `traffic/traffic.gd` | Xe do máy lái: chạy `CarSmlTraffic`, vẽ và đặt thân va chạm. `cars()` là id -> thân xe, `core.car(id)` là trạng thái; `restart()` rải lại xe quanh người chơi; `set_level(mức)` đổi mật độ dần dần; `cars()` chỉ có xe trong tầm vẽ, hỏi cả mạng thì `core.near`; `amount = 0` rồi `restart()` là đường trống; `bikes` là số xe máy, `is_bike(id)`, tín hiệu `blind_spot`; tín hiệu `scenario`, `rehearsal` và `reseed` để dựng sẵn một tình huống; `surprises` tắt sẵn trong bài thử, ảnh, đo FPS: bài nào cần tình huống tự xảy ra thì bật |
| `traffic/car_model.gd` | Hình một xe do máy lái, bánh quay khi ở gần |
| `traffic/bike_model.gd`, `traffic/bike_rig.gd` | Hình một xe máy có một hoặc hai người: bản xa nướng thành một mặt lưới gồm cả đèn, vẽ bằng `bike_far.gdshader` (cũng là bóng đổ và hình trong gương); bản gần có xương, bánh quay, ghi đông lái, nghiêng khi vào cua |
| `traffic/car_lamps.gd` | Đèn của xe do máy lái: gộp các mặt `Lamp_*` của model thành một lưới, đèn nào sáng là tham số riêng từng xe (`lit`); `car_lamps.gdshader` kính đèn, `car_halo.gdshader` quầng sáng ban đêm. Ngưỡng đèn phanh, nhịp nháy ở `crates/godot/src/traffic_lamps.rs` |
| `traffic/car_beams.gd` | Vệt sáng trên mặt đường lúc trời tối, chỉ cho vài xe gần nhất (`MOST`) |
| `traffic/walkers.gd`, `traffic/walker_model.gd` | Người đi bộ: kho hình quanh người chơi, thân va chạm cho người ở gần (con của `traffic`); một người: bản gần, bản xa, clip khớp tốc độ. `traffic.people` là số người, tín hiệu `struck` khi xe người chơi chạm ai |
| `traffic/parked.gd` | Xe đỗ trên vỉa hè khai trong `data/scenarios`: hình và thân va chạm |
| `traffic/scenario_note.gd` | Câu báo trên HUD sau mỗi tình huống; chữ là `scenario_<mã>` ở `texts.gd` |
| `ui/hud.gd` | HUD lúc lái: ghép các phần dưới; ở camera sau xe có thêm tốc độ, số, chỉ dẫn rẽ. Thứ gì phím `toggle_hud` phải ẩn thì đặt trong `body`; câu báo quan trọng gọi `show_banner` |
| `ui/hud_keys.gd` | Thẻ phím: thẻ nào hiện theo hộp số và thiết bị, lúc nào mờ, lúc nào hiện lại (`FADE_AFTER`, `SHOW_AFTER`) |
| `ui/hud_limit.gd`, `ui/hud_warnings.gd` | Biển giới hạn của đoạn đang đi; thẻ cảnh báo. Thêm cảnh báo: một dòng `KINDS`, điều kiện ở `refresh`, hình ở `_draw_icon`, chữ `hud_<tên>` ở `texts.gd` |
| `ui/perf_overlay.gd` | Lớp F3 (card, driver, vsync, FPS); tự nghe phím của mình để dùng được cả khi tạm dừng |
| `system/startup.gd` | Việc làm lúc mở game bình thường, `boot.gd` gọi sau `Settings.start` và trước `Shell`: ghi log card, rồi các file dưới |
| `lessons/lesson_run.gd` | Một bài đang tập: đặt xe, hỏi `CarSmlLesson` mỗi khung hình, câu hướng dẫn, khung xanh ở ô đích, mốc đỏ chỗ mắc lỗi. Tập lại là `world.restart()`. Hộp số và hỗ trợ do bài quyết định, rời bài thì về theo Cài đặt |
| `lessons/progress.gd` | Bài đã đạt, ở `user://lessons.json` |
| `system/trip_save.gd` | Chuyến đang chạy: tự lưu 30 giây một lần, lưu khi rời cảnh lái hay đóng cửa sổ, nạp lại. `ui/shell.gd` tạo và điều khiển (`trips`) |
| `system/player_file.gd` | Đọc, ghi file JSON của người chơi (cài đặt, phím, vô lăng, ghế): bản dự phòng, để riêng file hỏng, câu báo cho menu. File mới trong `user://` thì đi qua đây |
| `system/gpu_info.gd` | `read()` trả tên, loại card, driver, vsync cho lớp F3 và menu cài đặt |
| `system/gpu_switch.gd`, `system/relaunch.gd` | Chạy nhầm card tích hợp thì mở lại game trên card rời; có đường lùi và chống lặp |
| `system/frame_limit.gd` | Giới hạn FPS theo màn hình, giảm khi mất focus. Nơi duy nhất gán `Engine.max_fps`; nơi khác gọi `FrameLimit.ask()` |
| `system/safe_mode.gd` | `--safe-mode`; `SETTINGS` là các cài đặt mà `Settings` khóa lại trong lần chạy đó |
| `system/mixer_guard.gd` | Autoload giữ luồng trộn âm thanh và luồng chính không giẫm nhau, và trả hết tiếng lúc thoát. Phải đứng đầu `[autoload]` |
| `ui/controls_menu.gd` | Màn hình Điều khiển: ô phím, ô tay cầm của mọi hành động, cài đặt tay cầm |
| `ui/wheel_menu.gd` | Màn hình cân chỉnh vô lăng, bàn đạp, cần số, mở từ màn hình Điều khiển |
| `ui/key_guide.gd`, `ui/hint.gd` | Bảng hướng dẫn phím sinh từ Input Map (F1, hoặc gọi `open()`); câu nhắc ngắn |
| `ui/shell.gd` | Vỏ game: menu chính, tạm dừng, vào ra cảnh lái. `open_route(mạng, tuyến, đoạn)` là nơi duy nhất dựng cảnh lái; ở menu thì cảnh đứng yên làm nền |
| `ui/route_menu.gd`, `ui/route_map.gd` | Màn hình chọn tuyến: mọi tuyến trong `data/roads/` (mạng thử ẩn, `TEST_ROADS`; `--test-roads` để hiện), và bản đồ kéo, phóng được |
| `ui/road_map.gd`, `ui/turn_arrow.gd`, `ui/distance_text.gd` | Vẽ mạng đường, mũi tên chỉ dẫn, chữ khoảng cách và thời gian: GPS và menu dùng chung |
| `ui/law_menu.gd`, `ui/law_lookup.gd`, `ui/sign_library.gd` | Màn hình Luật và biển báo: tra luật theo ngày (`Settings.law_day()`), thư viện biển. `ui/reading_pane.gd` khung chữ cuộn bằng phím, `ui/sign_picture.gd` hình biển phẳng, `ui/sign_samples.gd` chữ ví dụ của biển |
| `ui/nav_hint.gd` | Mũi tên và khoảng cách trên HUD ở camera sau xe |
| `ui/settings.gd` | Autoload `Settings`: cài đặt có lưu, bảng mức đồ họa, cửa sổ. Thêm cài đặt: xem đầu file |
| `ui/main_menu.gd`, `pause_menu.gd`, `settings_menu.gd`, `update_card.gd` | Từng màn hình; màu và kiểu nút ở `ui/menu_theme.gd` |
| `ui/density_choice.gd` | Sáu nút chọn mức mật độ, dùng ở màn hình chọn tuyến và cài đặt |
| `ui/confirm_box.gd` | Hộp hỏi lại trước việc không lấy lại được |
| `ui/lessons_menu.gd`, `ui/lesson_result.gd` | Danh sách "Học lái"; màn đạt, trượt. Câu nói vì sao trượt ở `LessonRun.fault_text` |
| `ui/seat_menu.gd` | Màn hình chỉnh ghế và gương (F4 hoặc menu tạm dừng) |
| `ui/texts.gd` | Mọi chữ của menu, cài đặt, cập nhật |
| `update/updater.gd` | Hỏi bản mới, tải, gọi `CarSmlUpdater`, mở lại game |
| `dev/frame_parts.gd` | Chia thời gian mỗi khung hình theo phần, cho `dev/benchmark.gd` |
| `dev/road_view.gd`, `dev/net_test.gd`, `dev/net_pilot.gd` | Xem mạng đường; test lái qua nút giao, dò mối nối (`net_*`); tài xế đi theo tuyến trên mạng. `dev/net_trip_test.gd`: lưu chuyến và giao thông trên mạng. `dev/guide_test.gd` (`guide_*`): đi đúng, rẽ sai, lỡ lối ra, ngõ cụt theo GPS, trên `thu_chi_duong` |
| `dev/law_menu_test.gd` | Bài `menu-law`: đổi ngày, tìm biển, mọi nút của màn hình Luật và biển báo |
| `dev/stream_test.gd`, `dev/route_bench.gd`, `dev/quality_shots.gd` | Test tải theo đoạn (`stream_*`: 230 km/h, mọi làn, dựng lại, lưu chuyến, đổi mức, thoát giữa chừng); đo cả tuyến và lúc mở cảnh; ảnh ba mức |
| `dev/people_kit.gd`, `dev/people_test.gd`, `dev/people_shots.gd` | Ghép mẫu người và xe máy từ `game/models`; kiểm bảng `data/people/models.json` với file; chụp ảnh (`--people test`, `--people <thư mục>`) |
| `dev/damaged_test.gd` | File của người chơi hỏng đủ kiểu (`menu-damaged`). Thêm loại file thì thêm vào `_good` |
| `dev/pole_test.gd` | Test đâm xe vào từng loại cột, cây ven đường (`poles`, `poles_ct`). Thêm loại cột mới thì thêm vào `KINDS` |
| `dev/wheel_test.gd` | Vô lăng, bàn đạp, cần chữ H giả lập: `wheel` lái hết tuyến mẫu bằng số sàn, `wheel_parts` cân chỉnh và từng phần |
| `dev/lesson_test.gd`, `dev/lesson_pilot.gd`, `dev/lesson_menu_test.gd`, `dev/lessons_shots.gd` | Năm bài bằng xe thật (`lessons`; `LESSONS=<mã>` chỉ chạy một bài), tài xế máy của chúng, test menu Học lái, chụp ảnh |
| `dev/signs_test.gd`, `dev/signs_shots.gd` | Test biển và đèn (đủ tấm, đúng hướng, không khuất); chụp biển và đèn |
| `dev/route_test.gd`, `dev/route_trip_test.gd`, `dev/route_guide_test.gd`, `dev/route_signs_test.gd`, `dev/route_pilot.gd`, `dev/route_shots.gd` | Tuyến đang chơi: test `hnhp_*` (lái hết tuyến, cảnh, mối nối, lưu chuyến, rẽ sai rồi theo GPS, biển và đèn nhìn thấy được), tài xế theo đèn, chụp ảnh. Test cũ thì ghim vào `cao_toc_mau` |
| `dev/scenario_play.gd`, `dev/scenario_stage.gd`, `dev/scenario_test.gd`, `dev/scenario_shots.gd` | `--scenario`; đưa xe tới trước chỗ xảy ra; test `hnhp_scenarios`; chụp ảnh. `dev/late_pilot.gd`, `dev/late_sense.gd`: tài xế máy phản ứng chậm 1 giây |
| `dev/hud_test.gd`, `dev/hud_shots.gd` | Test HUD lúc lái (`hnhp_hud`): giới hạn, cảnh báo, thẻ phím, phím bật tắt, không đè nhau; chụp ảnh ở ba cỡ cửa sổ |
| `dev/traffic_lamps_test.gd` | Test đèn của xe do máy lái (`hnhp_lamps`): đèn phanh, xi nhan, đèn ban đêm, xi nhan bật sớm bao lâu |
| `dev/kit_threads_test.gd`, `dev/first_run_test.gd` | Nhiều luồng phụ cùng dựng lưới: bảng chỉ số chung (`kit-threads`), lần chạy đầu của mã dựng nhà (`first-run-threads`) |
| `dev/traffic_test.gd`, `dev/traffic_sense.gd`, `dev/traffic_shots.gd` | Xe do máy lái: test `hnhp_traffic` (lái hết tuyến giữa dòng xe), `hnhp_queue` (dừng đèn đỏ, bị húc); xe không lấn vào cột, cây ở `hnhp_scene`; mắt nhìn xe khác của tài xế máy (`NetPilot`, `RoutePilot` nhận `traffic`); chụp ảnh |
| `dev/` | Tài xế máy, test lái, test đồng hồ và tiếng xe (`gauge_test`), test phanh gấp (`brake_test`), số sàn (`manual_test`, tài xế `manual_pilot`), đề-pa lên dốc (`hill_test`), tiếng hộp số và cần số (`shifter_test`), ngã tư đô thị mẫu (`town_sample`, `town_shots`, `town_test`), test tay cầm (`gamepad_test`), test camera (`camera_test`, `chase_test`), lưu chuyến đi (`trip_test`, phần menu `trip_menu_test`), test menu và gán phím (`rebind_test`), máy chủ phát hành giả, chụp ảnh, đo FPS |

Không đưa vào git: `target/`, `build/`, `dist/`, `game/bin/`, `game/models/`, `game/.godot/`, `.scratch/`.

## Quy tắc

- Không đưa đường dẫn máy dựng vào bản phát hành: mọi lần dựng Rust đi qua `scripts/lib.sh` (`--remap-path-prefix`), `scripts/test-package.sh` kiểm cả gói.
- Đổi version thì sửa cả `Cargo.toml` và `config/version` trong `game/project.godot`; smoke test báo FAIL nếu lệch.
- Thêm hàm vào cầu nối thì thêm một dòng kiểm tra trong `game/smoke_test.gd`.
- Hiện tên phím cho người chơi thì gọi `KeyGuide.keys_of(hành động)`, không viết tay: phím đổi được, và người chơi có thể đang dùng tay cầm.
- Thêm phím: khai báo trong `[input]` của `project.godot` (nút tay cầm nếu còn nút trống), xử lý ở `_press` của `keyboard.gd`, đặt tên ở `key_guide.gd`, thêm cách thử ở
  `dev/controls_test.gd`. Thiếu tên hoặc thiếu cách thử thì test báo FAIL.
- Chế độ thử trong `MODES` của `boot.gd` chạy không vsync, không giới hạn FPS; chỉ game mở bình thường mới qua `system/startup.gd`.
- [docs/tests.md](docs/tests.md) ghi mỗi bài test bảo vệ yêu cầu nào; thêm, đổi tên, bỏ bài thì sửa file đó trong cùng commit (`test.sh` báo FAIL khi lệch).
- Test mới: đầu file ghi bảo vệ dòng **Xong khi** hay mục đặc tả nào; ngưỡng lấy từ câu chữ yêu cầu, số tự chọn ghi `[ước]` kèm lý do; ticket không đòi thì không viết. Bài Godot mới thêm một dòng vào `scripts/tests/godot.txt`.
- Bài làm tầng đầy đủ thêm quá 10 giây CPU phải có lý do trong `docs/tests.md`. Quét nhiều seed, mật độ ngoài mức game thì vào tầng sâu.
- Log của test không được có `ERROR`, `WARNING`. Ca âm cố ý gây cảnh báo thì khai trong `expected_warnings` của `scripts/lib.sh`.
- Mã chạy ở luồng phụ (`make` của `Piece`, `WorkerThreadPool`): biến `static` nào có luồng gán thì cả đọc lẫn ghi phải giữ `Mutex` (xem `_indices` của `kit.gd`), hoặc nạp xong ở luồng chính trước (`warm_up`). Gán một mảng, từ điển trong GDScript không phải một bước.
- Mã chạy ở luồng phụ: **mọi phép tính, so sánh, `match`, `in` phải có hai vế đã khai kiểu** (số, chuỗi, `Vector3`...). Lấy giá trị từ Dictionary, mảng không kiểu, `Callable.call` thì gán vào biến có kiểu trước (`var x: float = spot.x`) rồi mới tính. So với
  `null` thì dùng `if vật:` hay `is_same`. Không dùng `/` và `%` giữa hai số nguyên: dùng `posmod`, `& 1`, `>> 1`, hoặc chia cho số thực. Viết khác thì Godot 4.8 có thể sập ở lần chạy đầu (V04-13, issue godotengine/godot#124010); bài
  `first-run-threads` chỉ canh `house.gd`, nên phải tự giữ quy tắc này.
- Smoke test, test lái, test menu không được cần `game/models/` (clone mới không có).
- Server dùng chung GPU: build và test chỉ chạy Godot `--headless`. Chụp ảnh và đo FPS thì chạy từng tiến trình một, xem `nvidia-smi` trước.
- Sửa `tools/prep_traffic.py` thì chạy lại `tools/build_models.sh traffic` ở mọi worktree; model xe giao thông thiếu lưới `Lamps` thì game cảnh báo trong log và xe đó không có đèn.
- Dáng đầu, đuôi, mâm xe người chơi vẽ bằng số trong `tools/restyle_sedan.py`, cần số trong `tools/shifter_sedan.py`. Sửa các file này hay `tools/prep_player_sedan.py` thì dựng lại `game/models/` ở mọi worktree; thiếu node hay thiếu `player_sedan_lod.glb` thì game cảnh báo trong log.
- Sau mỗi lần gộp nhánh vào main và đã kiểm xong: `scripts/clean-worktrees.sh --apply`. Báo cáo, log, ảnh trong `.scratch/` giữ lại.
- Tiêu đề commit bắt đầu bằng mã ticket, viết tiếng Anh.
