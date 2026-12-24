# CarSML

Game mô phỏng lái ô tô ở Việt Nam: Godot 4.8 lo hình ảnh và giao diện, Rust lo mô phỏng, chạy trên Windows 10/11.
Yêu cầu đang có hiệu lực: [MASTER_PROMPT.md](tickets/master-prompt/MASTER_PROMPT.md). Việc cần làm: [tickets/](tickets/README.md).

Mỗi phiên đọc file này và [STATUS.md](STATUS.md) trước, cập nhật `STATUS.md` trước khi dừng. Quyết định và lý do nằm ở
[DECISIONS.md](DECISIONS.md).

## Lệnh

| Lệnh | Việc |
|---|---|
| `scripts/build-all.sh` | Build và test toàn bộ, chạy được từ clone mới. Chạy trước khi merge |
| `scripts/check-environment.sh` | Báo công cụ còn thiếu |
| `scripts/test.sh` | fmt, clippy, test lõi, build `.so`, smoke test Godot headless trên Linux |
| `cargo test -p carsml-core -- --nocapture` | Test lõi và in số đo của xe (0-100, quãng phanh, quay đầu) |
| `scripts/build-windows.sh` | Build DLL rồi xuất `build/windows/CarSML.exe` |
| `scripts/test-windows.sh` | Mở `CarSML.exe` bằng Wine trong container và chạy smoke test |
| `scripts/setup-windows-target.sh` | Giải nén export template, dựng image MinGW + Wine (hai lệnh trên tự gọi) |

Log nằm trong `.scratch/logs/`. Đường dẫn công cụ đổi bằng biến môi trường `GODOT`, `GODOT_TEMPLATES_TPZ`, `CARGO_HOME`, `RUSTUP_HOME`;
mặc định xem `scripts/lib.sh`.

Mở project trong Godot lần đầu phải có `game/bin/libcarsml_godot.so`, nên chạy `scripts/test.sh` trước.

## Cấu trúc

- `crates/core`: lõi mô phỏng, Rust thuần. Không thêm phụ thuộc Godot. Logic và test nằm ở đây.
- `crates/core/src/vehicle`: vật lý xe, chạy nhịp cố định 60 Hz. Hỏi mặt đường và vật cản qua trait `World`.
- `crates/godot`: cầu nối GDExtension, chỉ chuyển dữ liệu. Lớp gọi được từ GDScript: `CarSmlCore`, và `CarSim` (xe; cách dùng ở `car_sim.rs`).
- `data/vehicles/*.toml`: thông số xe, mỗi số ghi `[hãng]` hoặc `[ước]`. Bản xuất chép `data/` ra cạnh exe.
- `game/`: project Godot. `boot.tscn` là cảnh khởi động: có `--smoke-test` thì chạy `smoke_test.gd` rồi thoát, không thì mở `sample.tscn`.
- `scripts/`: build và test. `tools/`: tải và xử lý model, chụp ảnh.

Không đưa vào git: `target/`, `build/`, `game/bin/`, `game/models/`, `game/.godot/`, `.scratch/`.

## Quy tắc

- Đổi version thì sửa cả `Cargo.toml` và `config/version` trong `game/project.godot`; smoke test báo FAIL nếu lệch.
- Thêm hàm vào cầu nối thì thêm một dòng kiểm tra trong `game/smoke_test.gd`.
- Smoke test không được dùng `game/models/` (clone mới không có).
- Server dùng chung GPU: build và test chỉ chạy Godot `--headless`.
- Tiêu đề commit bắt đầu bằng mã ticket, viết tiếng Anh.
