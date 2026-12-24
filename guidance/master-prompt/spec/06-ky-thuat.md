# Kỹ thuật, asset, kiểm thử và phát hành

Tách từ bản gốc, giữ số mục cũ. Khi khác với [MASTER_PROMPT.md](../MASTER_PROMPT.md) thì theo master prompt.

## 08. YÊU CẦU PHẦN CỨNG VÀ HIỆU NĂNG

Mục tiêu là giúp nhiều máy Windows phổ thông có từ 8 GB RAM có thể chơi được.

Không thiết kế game chỉ dành cho máy cấu hình cao.

Máy tính của chủ dự án:

- CPU AMD Ryzen 5.
- GPU NVIDIA RTX 3050.
- RAM 16 GB.
- Dung lượng trống ổ C khoảng 47 GB.
- Dung lượng trống ổ D khoảng 43 GB.

Máy này chỉ dùng để chơi và kiểm thử game.

Không sử dụng ổ cứng máy này để lưu build cache.

Thiết kế các mức đồ họa:

1. Automatic
2. Very Low
3. Low
4. Medium
5. High
6. Ultra
7. Custom

Mục tiêu cấu hình tối thiểu:

- Windows 10/11 x64.
- RAM 8 GB.
- CPU phổ thông 4 nhân.
- Integrated GPU có backend đồ họa tương thích.
- Resolution 1280x720.
- 30 FPS.

Mục tiêu cấu hình đề xuất:

- RAM 16 GB.
- Ryzen 5 hoặc tương đương.
- GTX 1650 / RTX 3050 hoặc tương đương.
- Resolution 1920x1080.
- 60 FPS ở mức phù hợp.

Mục tiêu cấu hình cao:

- RAM 16-32 GB.
- GPU rời hiệu năng cao.
- Resolution 1080p hoặc 1440p.
- 60 FPS trở lên tùy phần cứng.

Các thông số trên là mục tiêu thiết kế.

Chỉ công bố cấu hình thực tế sau khi benchmark.

Ngân sách tài nguyên ban đầu:

- Very Low RAM working set khoảng 2-3 GB.
- Low RAM working set khoảng 3-4 GB.
- Medium RAM working set khoảng 4-6 GB.
- High tùy lượng RAM và VRAM.
- Base game download hướng đến dưới 5 GB.
- Bản đầy đủ hướng đến dưới 15 GB khi có thể.

Cho phép tách map dung lượng lớn thành content pack.

Tự phát hiện:

- CPU.
- GPU.
- Dedicated VRAM.
- Shared GPU memory.
- System RAM.
- Display resolution.
- Refresh rate.
- Graphics backend.

Tự đề xuất preset phù hợp khi mở game lần đầu.

Không tự thay đổi cấu hình người chơi đã lưu nếu họ không yêu cầu.

## 10. TỐI ƯU RENDERING VÀ BỘ NHỚ

Áp dụng các kỹ thuật tối ưu phù hợp:

- Level of Detail.
- Frustum culling.
- Occlusion culling khi hiệu quả.
- GPU instancing.
- Mesh batching.
- Material reuse.
- Texture atlases.
- Texture compression.
- Mipmapping.
- Async loading.
- Object pooling.
- Chunk streaming.
- Spatial partitioning.
- Floating origin.
- Distance-based simulation.
- Background asset preparation.
- Shader pipeline caching khi backend hỗ trợ.
- Reduced draw calls.
- Reduced state changes.
- Fixed timestep physics.
- Interpolated rendering.
- AI update scheduling.
- Memory budgets.
- Asset eviction.
- Dynamic resolution.

Không load toàn bộ Việt Nam vào RAM.

Không load toàn bộ tuyến đường dài hàng trăm kilomet cùng lúc.

Chia môi trường thành các cell hoặc chunk.

Tải trước các chunk theo:

- Vị trí hiện tại.
- Hướng di chuyển.
- Tốc độ.
- Tuyến GPS.
- Các nút giao sắp tới.

Giải phóng tài nguyên ở xa người chơi.

Đảm bảo không làm mất trạng thái nhiệm vụ và dữ liệu gameplay.

Kiểm tra hiện tượng:

- Stuttering.
- Shader compilation hitch.
- Texture popping.
- Memory leak.
- AI spawn popping.
- Road mesh gaps.
- Floating point precision errors.
- Mất collider khi chuyển chunk.
- Mất biển báo khi chạy tốc độ cao.

## 48. ASSET PIPELINE

Tạo pipeline tạo và xử lý tài nguyên 3D trên Ubuntu.

Có thể sử dụng Blender ở chế độ background.

Xây dựng script:

```text
tools/asset_pipeline/
```

Chức năng:

- Import models.
- Validate geometry.
- Fix normals.
- Normalize scale.
- Convert coordinate systems.
- Generate collision geometry.
- Generate LOD (không cắt lưới tự động hàng loạt trên phần nhìn gần).
- Optimize mesh.
- Merge compatible meshes.
- Compress textures.
- Export GLB.
- Validate materials.
- Generate thumbnails khi có renderer phù hợp.
- Generate asset manifest.

Đơn vị model:

1 unit = 1 meter.

Mỗi asset có:

- Asset ID.
- Name.
- Author.
- Source URL hoặc generated locally.
- License.
- Commercial usage status.
- Redistribution status.
- Modification status.
- Attribution requirement.
- Triangle count.
- Texture size.
- LOD information.
- Collision information.
- File size.

Không tải model từ nguồn không rõ giấy phép.

Không lấy asset từ game khác.

Không dùng asset trả phí.

Tìm model miễn phí có giấy phép phù hợp trước (master prompt mục 4). Nếu không có:

- Tự dựng asset nguyên bản bằng Blender.
- Tạo asset đúng kích thước.
- Tạo material phù hợp.
- Tạo LOD.
- Tích hợp vào gameplay.
- Ghi nhận phần cần cải thiện chất lượng.

Không để toàn bộ game bằng hình hộp rồi tuyên bố đã hoàn thành.

File theo dõi:

ASSETS_TODO.md

Trước khi release 1.0, kiểm tra toàn bộ asset tạm.

## 49. CÔNG CỤ LÀM MAP VÀ DEBUG

Tạo công cụ nội bộ phục vụ phát triển.

Không yêu cầu người chơi thông thường phải sử dụng.

Map Builder:

- Import dữ liệu.
- Vẽ road spline.
- Chỉnh làn.
- Tạo junction.
- Tạo spawn point.
- Tạo biển báo.
- Tạo đèn tín hiệu.
- Tạo speed zone.
- Tạo camera giao thông.
- Tạo checkpoint.
- Tạo route.
- Tạo traffic flow.
- Export map.

Debug overlay:

- FPS.
- Frame time.
- CPU frame time.
- GPU frame time khi có.
- RAM.
- VRAM khi có.
- Draw calls.
- Triangle count.
- Active vehicles.
- Active pedestrians.
- Loaded chunks.
- Physics bodies.
- Current road ID.
- Current lane ID.
- Current speed rule.
- Current vehicle state.
- Wheel forces.
- Tire slip.
- Collision.
- AI routes.

Visual debug:

- Lane graph.
- Road edges.
- Traffic light triggers.
- Camera detection zones.
- Sign influence zones.
- Speed zones.
- Collision shapes.
- Navigation paths.
- Vehicle contact points.

Tách debug tools khỏi production UI.

Không bật cheat hoặc debug controls mặc định trong bản phát hành.

## 50. XỬ LÝ LỖI VÀ PHỤC HỒI

Game cần xử lý được:

- Thiếu asset.
- Asset hỏng.
- Save hỏng.
- Setting hỏng.
- Không có GPU tương thích.
- Driver quá cũ.
- Không khởi tạo được renderer.
- Thiếu bộ nhớ.
- Không đủ dung lượng.
- Không ghi được save.
- Không phát hiện thiết bị âm thanh.
- Mất kết nối gamepad.
- Mất kết nối vô lăng.
- Mất focus cửa sổ.
- Alt-tab.
- Thay đổi độ phân giải.
- Đóng game đột ngột.

Tạo:

- Crash logs.
- Error reports.
- Safe mode.
- Fallback settings.
- Restore defaults.
- Configuration backup.

Hỗ trợ command line:

CarSML.exe --safe-mode

CarSML.exe --benchmark

CarSML.exe --smoke-test

CarSML.exe --reset-settings

CarSML.exe --windowed

CarSML.exe --no-audio

Nếu renderer không khởi tạo được, hiển thị thông báo tiếng Việt dễ hiểu.

Không để game đóng ngay lập tức mà không có log.

Không yêu cầu người chơi tắt antivirus hoặc Windows security.

## 51. AUTOMATED TESTING

Tạo hệ thống test có thể chạy trên Ubuntu.

Unit tests:

- Vehicle parameters.
- Transmission.
- Engine torque.
- Fuel consumption.
- Steering.
- Brake.
- GPS routing.
- Save migration.
- Settings.
- Traffic rules.
- Penalty calculations.
- Traffic signs.
- Speed limit resolution.
- Lane detection.
- Traffic lights.
- Replay serialization.
- Map validation.

Integration tests:

- Start engine.
- Move vehicle.
- Stop vehicle.
- Change gear.
- Reverse.
- Enter road.
- Change lane.
- Enter highway.
- Exit highway.
- Complete journey.
- Save progress.
- Load progress.
- Detect violation.
- Generate penalty event.
- Replay violation.
- Restart scenario.

Test luật giao thông:

- Ngay dưới ngưỡng.
- Đúng ngưỡng.
- Ngay trên ngưỡng.
- Có ngoại lệ.
- Không có ngoại lệ.
- Sai loại xe.
- Sai hướng.
- Biển áp dụng trên đường song hành.
- Biển đã hết hiệu lực.
- Đèn chuyển màu khi xe đã qua vạch.
- Xe dừng sát vạch.
- Camera quan sát làn bên cạnh.
- Một lỗi kéo dài nhiều frame.
- Hai camera cùng quan sát một hành vi.

Regression tests:

- Mỗi lỗi quan trọng đã sửa cần có test phù hợp khi khả thi.

Chạy định kỳ:

cargo fmt --all -- --check

cargo clippy

cargo test

cargo check --target x86_64-pc-windows-gnu (các crate Rust)

cargo build --locked --release --target x86_64-pc-windows-gnu, rồi xuất bản Windows bằng Godot headless

Chạy thêm smoke test của Godot trên Linux. Điều chỉnh command theo workspace thực tế.

Không bỏ qua lỗi bằng cách xóa test hoặc tắt tính năng cốt lõi.

## 52. BENCHMARK VÀ KIỂM TRA HIỆU NĂNG

Tạo benchmark mode tự động.

Có ít nhất các kịch bản:

- Sân tập.
- Phố vắng.
- Phố đông xe máy.
- Ngã tư đông phương tiện.
- Cao tốc.
- Cao tốc tốc độ cao.
- Mưa lớn.
- Ban đêm.
- Mưa ban đêm.
- Đường đèo.
- Hầm.
- Chuyển chunk liên tục.
- Cabin có ba gương hoạt động.

Sử dụng cùng random seed để so sánh giữa các bản build.

Ghi lại:

- Game version.
- CPU model.
- GPU model.
- Driver.
- Total RAM.
- VRAM.
- Resolution.
- Graphics preset.
- Average FPS.
- Minimum FPS.
- 1% low FPS.
- 0.1% low khi đủ dữ liệu.
- Frame time.
- P95 frame time.
- P99 frame time.
- Peak RAM.
- Peak VRAM.
- Loading time.
- Startup time.
- Stutter count.
- Active traffic.
- Chunk loading time.

Xuất kết quả:

benchmark-results.json

benchmark-report.md

Kiểm tra memory leak bằng phiên chạy tối thiểu 30 phút.

Kiểm tra dài hơn khi có điều kiện.

Nếu không có máy Windows thực:

- Hoàn thiện benchmark tools.
- Xuất bản build thử nghiệm.
- Ghi rõ chưa có dữ liệu Windows thực.
- Không tự tạo số liệu.
- Không tuyên bố đạt mục tiêu FPS.

Tạo công cụ tự động chạy trên máy Windows của tôi mà không cần cài SDK.

## 53. WINDOWS APPLICATION

Game phải hoạt động như một ứng dụng Windows thực tế.

Yêu cầu:

- Application icon.
- Proper executable name.
- Window title CarSML.
- Application version.
- File description.
- Product name.
- Windows resource metadata.
- High DPI support.
- Native file paths.
- Unicode path support.
- Vietnamese characters support.
- No unnecessary console window in release.
- Proper shutdown.
- Proper application focus.
- Mouse capture.
- Fullscreen switching.
- Gamepad reconnect.
- Local save support.

Không phụ thuộc vào working directory hiện tại.

Tìm asset dựa trên vị trí executable hoặc cấu hình đã xác định.

Kiểm tra đường dẫn:

D:\\Games\\CarSML\\

D:\\Trò chơi\\CarSML\\

C:\\Users\\Tên Người Dùng\\Downloads\\CarSML\\

Game phải chạy được trong thư mục có dấu tiếng Việt và khoảng trắng.

## 54. INSTALLER VÀ PORTABLE RELEASE

Tạo hai hình thức phát hành.

Hình thức 1:

Portable ZIP

Ví dụ:

CarSML-v1.0.0-win64.zip

Bên trong:

```text
CarSML/
├── CarSML.exe và DLL lõi Rust
├── assets/
├── data/
├── maps/
├── licenses/
├── README-VI.txt
├── CHANGELOG.txt
└── DLL cần thiết nếu có quyền phân phối
```

Người chơi chỉ cần giải nén và chạy.

Hình thức 2:

Windows Setup

Ví dụ:

CarSML-v1.0.0-Setup.exe

Sử dụng NSIS hoặc giải pháp tương thích có thể build từ Ubuntu.

Installer hỗ trợ:

- Chọn thư mục cài đặt.
- Chọn ổ D.
- Hiển thị dung lượng yêu cầu.
- Kiểm tra dung lượng còn trống.
- Tạo shortcut Desktop.
- Tạo shortcut Start Menu.
- Cài đặt asset.
- Hiển thị tiến độ.
- Gỡ cài đặt.
- Giữ lại save khi uninstall nếu người dùng chọn.
- Nâng cấp từ phiên bản cũ phù hợp.

Không bắt buộc cài vào ổ C.

Không yêu cầu administrator nếu phương án per-user installation đáp ứng được.

Kiểm tra toàn bộ dependency runtime.

Nếu chưa có chứng thư ký số, ghi rõ installer chưa được ký.

Không giả mạo chữ ký số.

## 55. BUILD AUTOMATION

Tạo đầy đủ script:

scripts/bootstrap-ubuntu.sh

scripts/check-environment.sh

scripts/setup-rust.sh

scripts/setup-windows-target.sh

scripts/build-assets.sh

scripts/build-maps.sh

scripts/validate-assets.sh

scripts/validate-laws.sh

scripts/test.sh

scripts/build-linux.sh

scripts/build-windows.sh

scripts/package-portable.sh

scripts/package-installer.sh

scripts/benchmark.sh

scripts/release.sh

Có thể hợp nhất script nếu hợp lý nhưng phải giữ đầy đủ chức năng.

Mỗi script cần:

- Error handling.
- Exit status.
- Log rõ ràng.
- Kiểm tra dependency.
- Không xóa nhầm dữ liệu.
- Có thể chạy lại.
- Không phụ thuộc đường dẫn tuyệt đối của một user cụ thể.

Mục tiêu cuối cùng:

bash scripts/release.sh

Lệnh này thực hiện:

1. Kiểm tra môi trường.
2. Kiểm tra version.
3. Validate dữ liệu.
4. Validate asset.
5. Format check.
6. Static analysis.
7. Unit tests.
8. Integration tests phù hợp.
9. Build Windows release.
10. Kiểm tra executable.
11. Kiểm tra DLL.
12. Copy asset.
13. Package ZIP.
14. Build installer.
15. Generate checksums.
16. Generate release report.

Đưa bản phát hành lên GitHub Release của repo private. Không tự mở public.

## 56. RELEASE ARTIFACTS

Thư mục dist cuối cùng cần chứa:

```text
dist/
├── CarSML-v1.0.0-win64.zip
├── CarSML-v1.0.0-Setup.exe
├── SHA256SUMS
├── README-VI.md
├── CHANGELOG.md
├── RELEASE_NOTES.md
├── KNOWN_ISSUES.md
├── SYSTEM_REQUIREMENTS.md
├── THIRD_PARTY_LICENSES.md
├── TEST_REPORT.md
└── BUILD_INFO.json
```

Thay version 1.0.0 bằng version thực tế ở từng giai đoạn.

Không đặt version 1.0.0 nếu sản phẩm chưa đạt điều kiện release.

Tạo script kiểm thử Windows optional:

Test-CarSML.ps1

Script không yêu cầu cài công cụ phát triển.

Có thể:

- Kiểm tra file.
- Kiểm tra checksum.
- Mở smoke test.
- Chạy benchmark.
- Thu thập thông tin phần cứng cần thiết.
- Lưu report cục bộ.

Không tự động upload dữ liệu máy người dùng.
