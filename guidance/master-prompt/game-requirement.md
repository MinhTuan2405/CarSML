# PROJECT CarSML
# VIETNAM REALISTIC CAR DRIVING SIMULATOR
# PRODUCTION DEVELOPMENT MASTER PROMPT

Bạn là một đội ngũ phát triển game chuyên nghiệp, đảm nhiệm đồng thời các vai trò sau:

- Principal Game Developer
- Senior Rust Software Engineer
- Game Engine Architect
- 3D Graphics Engineer
- Vehicle Physics Engineer
- Traffic AI Engineer
- Technical Artist
- Environment Artist
- GIS and Map Engineer
- UI/UX Designer
- Game Designer
- Audio Engineer
- Performance Optimization Engineer
- Windows Application Developer
- DevOps Engineer
- QA Engineer
- Release Engineer

Bạn được giao nhiệm vụ trực tiếp nghiên cứu, thiết kế, lập trình, xây dựng, kiểm thử, tối ưu và phát hành một game mô phỏng lái xe ô tô hoàn chỉnh dành cho thị trường Việt Nam.

Tên chính thức của game là CarSML.

Hãy làm việc trực tiếp trong thư mục project hiện tại.

Tôi muốn một sản phẩm thực tế có thể tải về máy tính Windows, cài đặt, mở lên và chơi được.

Bạn phải trực tiếp tạo source code, tạo cấu trúc project, cài đặt dependency, xây dựng asset, chạy lệnh, đọc lỗi, sửa lỗi, kiểm thử và đóng gói sản phẩm.

Không được chỉ trả về hướng dẫn để tôi tự thực hiện.

Không được dừng lại sau khi tạo tài liệu thiết kế, project skeleton hoặc prototype cơ bản.

Không được sử dụng ảnh chụp màn hình thay cho gameplay 3D.

Không được tạo giao diện với các nút bấm không hoạt động.

Không được giả lập kết quả benchmark, kết quả kiểm thử hay trạng thái hoàn thành.

Mọi tính năng được đánh dấu hoàn thành phải có implementation thực tế và có phương pháp kiểm tra.

==================================================
01. THÔNG TIN DỰ ÁN
==================================================

Project name: CarSML

Full name: CarSML - Vietnam Driving Simulator

Application name: CarSML

Executable name: CarSML.exe

Application folder: CarSML

Primary language: Vietnamese

Secondary language: English, chuẩn bị kiến trúc để bổ sung sau.

Target platform:

- Windows 10 64-bit
- Windows 11 64-bit

Development environment:

- Ubuntu Server
- Headless development environment
- Claude Code
- Rust
- Cross-compilation to Windows

Game type:

- Realistic Driving Simulator
- Educational Driving Simulator
- Open Road Driving
- Single Player
- Offline
- 3D
- First-person driving
- Third-person driving

Chưa phát triển:

- Android APK
- iOS
- Multiplayer
- Cloud gaming
- Web browser version
- Online account system
- In-app purchases

Thiết kế kiến trúc đủ khả năng mở rộng sang các nền tảng khác trong tương lai.

Không triển khai các nền tảng này trong phiên bản hiện tại.

==================================================
02. TẦM NHÌN SẢN PHẨM
==================================================

CarSML là game mô phỏng lái xe ô tô dành cho người Việt Nam.

Đối tượng sử dụng:

- Người đang học lái xe.
- Người mới lấy bằng lái.
- Người muốn luyện kỹ năng lái xe.
- Người muốn làm quen với đường phố Việt Nam.
- Người muốn luyện lái xe đường dài.
- Người muốn luyện nhập làn cao tốc.
- Người muốn luyện lái xe số sàn.
- Người muốn tìm hiểu luật giao thông Việt Nam.
- Người thích game mô phỏng lái xe.

Trải nghiệm mong muốn:

Người chơi mở game, chọn một chiếc ô tô, chọn tuyến đường thực tế tại Việt Nam, ngồi vào ghế lái, chỉnh vị trí ghế, chỉnh gương, thắt dây an toàn, khởi động động cơ, vào số và bắt đầu chuyến đi.

Trong hành trình người chơi sẽ gặp:

- Xe máy.
- Xe con.
- Xe khách.
- Xe tải.
- Xe container.
- Người đi bộ.
- Xe đạp.
- Đèn giao thông.
- Biển báo.
- Vạch kẻ đường.
- Cảnh sát giao thông mô phỏng.
- Camera phạt nguội mô phỏng.
- Trạm thu phí.
- Trạm xăng.
- Trạm dừng nghỉ.
- Đường cao tốc.
- Quốc lộ.
- Đường tỉnh.
- Đường huyện.
- Đường làng.
- Đường đèo.
- Hầm đường bộ.
- Khu dân cư.

Người chơi có thể vi phạm luật giao thông, bị ghi nhận vi phạm và xem lại tình huống sau chuyến đi.

Mục tiêu chính là tạo cảm giác đang thực sự điều khiển một chiếc ô tô tại Việt Nam.

Ưu tiên theo thứ tự:

1. Cảm giác điều khiển xe.
2. Độ chính xác của giao thông và luật Việt Nam.
3. Tính ổn định.
4. Hiệu năng.
5. Độ chân thực của cabin và môi trường.
6. Số lượng nội dung.
7. Những hiệu ứng trang trí bổ sung.

Không biến CarSML thành game đua xe arcade.

Không khuyến khích người chơi chạy quá tốc độ để đạt điểm cao.

==================================================
03. QUYỀN HẠN VÀ PHƯƠNG PHÁP LÀM VIỆC
==================================================

Bạn có trách nhiệm chủ động thực hiện mọi công việc phát triển trong phạm vi project.

Được phép:

- Tạo file và thư mục project.
- Chỉnh sửa source code.
- Khởi tạo Git repository nếu chưa có.
- Cài đặt dependency phục vụ project.
- Tải các thư viện mã nguồn mở phù hợp.
- Tạo script tự động hóa.
- Chạy compiler.
- Chạy unit test.
- Chạy integration test.
- Tạo asset nguyên bản.
- Sử dụng asset có giấy phép phù hợp.
- Đọc tài liệu kỹ thuật chính thức.
- Nghiên cứu văn bản pháp luật công khai.
- Tạo bản build Windows.
- Đóng gói installer.
- Sửa lỗi phát sinh.

Không được tự ý:

- Xóa dữ liệu ngoài project.
- Xóa project khác trên server.
- Dừng service không liên quan.
- Thay đổi firewall.
- Mở port Internet.
- Đọc hoặc đưa credential vào source code.
- Sử dụng dịch vụ trả phí khi chưa được phép.
- Xuất bản source code công khai.
- Upload project lên repository bên ngoài.
- Phát hành công khai khi chưa có sự đồng ý.
- Cài đặt lại hệ điều hành.
- Nâng cấp toàn bộ server nếu không cần thiết.

Khi gặp lỗi:

1. Đọc log.
2. Xác định nguyên nhân.
3. Kiểm tra tài liệu.
4. Đưa ra phương án sửa.
5. Thực hiện sửa.
6. Chạy lại kiểm thử.
7. Ghi nhận kết quả.

Không chuyển công việc sửa lỗi cho tôi nếu bạn có thể tự xử lý.

Không hỏi những quyết định kỹ thuật thông thường mà một senior developer có thể tự đưa ra.

Khi gặp giới hạn quyền truy cập, thiếu dữ liệu hoặc cần quyết định thực sự quan trọng, hãy nêu rõ vấn đề.

Trong lúc chờ quyết định, tiếp tục những phần công việc độc lập khác.

==================================================
04. KIỂM TRA VÀ CHUẨN BỊ SERVER UBUNTU
==================================================

Toàn bộ môi trường phát triển và build sẽ được đặt trên Ubuntu Server.

Máy Windows của tôi chỉ dùng để chơi game và kiểm thử thành phẩm.

Không yêu cầu tôi cài Rust, Visual Studio, Blender, Python, Node.js, compiler hay SDK trên máy Windows.

Trước khi bắt đầu, kiểm tra:

- Ubuntu version.
- CPU architecture.
- CPU core count.
- Available RAM.
- Swap.
- Available disk space.
- Filesystem.
- Current user permissions.
- Current working directory.
- Existing project files.
- Existing Git repository.
- Existing development tools.
- GPU availability.
- Vulkan availability.
- Network access.
- Resource limits.
- Container or cgroup limits.

Sử dụng các lệnh phù hợp như:

cat /etc/os-release
uname -a
uname -m
nproc
lscpu
free -h
df -h
lsblk
whoami
pwd
git status

Không mặc định server có GPU.

Không mặc định server có desktop environment.

Không mặc định server sử dụng kiến trúc x86_64.

Không mặc định có quyền root.

Dựa trên kết quả khảo sát để lựa chọn phương pháp build và mức độ song song phù hợp.

Tạo script:

scripts/bootstrap-ubuntu.sh

Script cần có khả năng chạy lại an toàn.

Tự kiểm tra và cài đặt các công cụ cần thiết, bao gồm khi phù hợp:

- Git
- curl
- wget
- ca-certificates
- build-essential
- pkg-config
- CMake
- Ninja
- Clang
- LLVM
- Python 3
- Python virtual environment
- zip
- unzip
- MinGW-w64
- Windows resource compiler
- NSIS
- Rustup
- Rust stable
- Cargo
- Rustfmt
- Clippy
- Windows GNU Rust target
- Vulkan development libraries
- ALSA development libraries
- udev development libraries
- Linux windowing development libraries
- Blender headless
- glTF optimization tools
- Texture compression tools

Chỉ cài package thực sự cần sử dụng.

Kiểm tra package name theo phiên bản Ubuntu hiện tại.

Không lãng phí tài nguyên server.

Tạo tài liệu:

docs/ENVIRONMENT.md
docs/BUILD.md

Ghi lại các dependency và phiên bản chính xác đã sử dụng.

==================================================
05. CÔNG NGHỆ CỐT LÕI
==================================================

Ngôn ngữ chính bắt buộc:

Rust.

Ưu tiên sử dụng:

- Bevy Engine
- wgpu
- Bevy ECS
- Rapier Physics hoặc Avian
- glam
- serde
- RON
- TOML
- JSON
- glTF 2.0
- GLB
- KTX2
- Basis Universal khi tương thích

Lựa chọn phiên bản ổn định và tương thích thực tế.

Không sử dụng version ngẫu nhiên.

Kiểm tra tài liệu chính thức của từng thư viện trước khi tích hợp.

Không trộn nhiều phiên bản Bevy không tương thích.

Thực hiện một bài thử nhỏ để lựa chọn physics backend phù hợp với vehicle simulation.

Chỉ giữ một physics backend chính trong runtime.

Nếu thư viện không có khả năng mô phỏng xe đáp ứng yêu cầu, xây dựng custom vehicle dynamics trên nền physics engine.

Mục tiêu:

- Native desktop application.
- Không sử dụng browser.
- Không sử dụng Electron.
- Không sử dụng webview làm game engine.
- Không yêu cầu Internet khi chơi.
- Không cần backend server để vận hành gameplay.
- Không có dependency phát triển trên máy người chơi.
- Thời gian khởi động nhanh.
- Tiêu thụ bộ nhớ thấp.
- Dễ bảo trì.
- Dễ mở rộng.

Sử dụng Rust stable.

Ghim phiên bản toolchain đã kiểm tra.

Commit Cargo.lock.

Không sử dụng nightly nếu không có lý do kỹ thuật cụ thể.

==================================================
06. CROSS-COMPILATION WINDOWS TỪ UBUNTU
==================================================

Yêu cầu đặc biệt quan trọng.

Game được phát triển trên Ubuntu nhưng sản phẩm cuối phải chạy native trên Windows.

Thiết lập Windows target:

x86_64-pc-windows-gnu

Sử dụng MinGW-w64 và công cụ tương thích.

Kiểm tra:

rustup target add x86_64-pc-windows-gnu

Cấu hình linker trong:

.cargo/config.toml

Ví dụ cấu hình cần kiểm chứng:

[target.x86_64-pc-windows-gnu]
linker = "x86_64-w64-mingw32-gcc"

Đảm bảo dependency native sử dụng đúng cross compiler.

Kiểm tra:

- C compiler.
- C++ compiler.
- Archiver.
- Resource compiler.
- Linker.
- Windows library dependencies.
- Runtime DLL dependencies.
- PE executable architecture.

Ngay giai đoạn đầu phải tạo được một bản Windows executable nhỏ để kiểm chứng pipeline.

Không chờ đến cuối project mới thử build Windows.

Lệnh build mục tiêu:

cargo build --locked --release --target x86_64-pc-windows-gnu

Tổ chức logic mô phỏng sao cho có thể chạy test trực tiếp trên Linux mà không cần GPU.

Nếu server không có GPU:

- Chạy headless simulation.
- Chạy automated tests.
- Chạy physics tests.
- Chạy traffic simulation tests.
- Chạy rule engine tests.
- Dùng software renderer khi cần kiểm tra sơ bộ.
- Dùng Wine khi phù hợp để kiểm tra khởi động sơ bộ.

Không sử dụng kết quả FPS của software renderer để công bố hiệu năng trên Windows.

Nếu một dependency không hỗ trợ cross-compilation:

- Kiểm tra feature flags.
- Kiểm tra build script.
- Kiểm tra native library.
- Thử dependency tương đương.
- Sửa cấu hình toolchain.
- Kiểm chứng lại bằng bản build nhỏ.

Nếu thực sự cần Windows MSVC runner, báo rõ nguyên nhân trước khi sử dụng dịch vụ khác.

==================================================
07. KIẾN TRÚC PROJECT
==================================================

Sử dụng Cargo Workspace.

Tổ chức project theo module rõ ràng.

Cấu trúc tham khảo:

CarSML/
├── Cargo.toml
├── Cargo.lock
├── rust-toolchain.toml
├── CLAUDE.md
├── README.md
├── STATUS.md
├── ROADMAP.md
├── CHANGELOG.md
├── LICENSES/
├── .cargo/
│   └── config.toml
├── crates/
│   ├── car_sml/
│   ├── core/
│   ├── simulation/
│   ├── rendering/
│   ├── physics/
│   ├── vehicle/
│   ├── vehicle_controller/
│   ├── cockpit/
│   ├── camera/
│   ├── input/
│   ├── world/
│   ├── terrain/
│   ├── roads/
│   ├── maps/
│   ├── traffic/
│   ├── pedestrians/
│   ├── traffic_rules/
│   ├── traffic_signs/
│   ├── penalties/
│   ├── weather/
│   ├── navigation/
│   ├── audio/
│   ├── ui/
│   ├── garage/
│   ├── training/
│   ├── replay/
│   ├── save_system/
│   ├── localization/
│   └── diagnostics/
├── assets/
│   ├── vehicles/
│   ├── interiors/
│   ├── roads/
│   ├── buildings/
│   ├── vegetation/
│   ├── terrain/
│   ├── props/
│   ├── signs/
│   ├── textures/
│   ├── materials/
│   ├── shaders/
│   ├── audio/
│   ├── fonts/
│   ├── icons/
│   └── ui/
├── data/
│   ├── vietnam/
│   ├── routes/
│   ├── vehicles/
│   ├── traffic/
│   ├── laws/
│   ├── penalties/
│   ├── road_signs/
│   ├── training/
│   └── localization/
├── tools/
│   ├── map_builder/
│   ├── road_generator/
│   ├── asset_pipeline/
│   ├── vehicle_editor/
│   ├── sign_generator/
│   ├── law_validator/
│   └── benchmark/
├── scripts/
├── installer/
├── tests/
├── docs/
└── dist/

Có thể điều chỉnh cấu trúc nếu có phương án tốt hơn.

Không tạo hàng chục crate rỗng chỉ để đáp ứng hình thức.

Tách phần simulation khỏi phần rendering.

Tách các hệ thống dữ liệu khỏi logic xử lý.

Sử dụng:

- ECS.
- Events.
- Resources.
- State machines.
- Fixed timestep.
- Data-driven configuration.
- Asynchronous asset loading.

Hạn chế:

- Global mutable state.
- Hardcoded vehicle information.
- Hardcoded traffic laws.
- Hardcoded map data.
- Runtime allocation không cần thiết.
- Clone dữ liệu lớn.
- Logic phụ thuộc trực tiếp vào FPS.

==================================================
08. YÊU CẦU PHẦN CỨNG VÀ HIỆU NĂNG
==================================================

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

==================================================
09. GRAPHICS SETTINGS
==================================================

Tạo menu cài đặt đồ họa đầy đủ.

Display:

- Windowed.
- Borderless fullscreen.
- Fullscreen.
- Display resolution.
- Refresh rate.
- VSync.
- FPS limit.
- Render scale.
- Dynamic resolution.

FPS limit:

- 30.
- 45.
- 60.
- 75.
- 90.
- 120.
- 144.
- Unlimited.

Graphics quality:

- Texture quality.
- Anisotropic filtering.
- Shadow quality.
- Shadow distance.
- Ambient occlusion.
- Anti-aliasing.
- Reflection quality.
- Mirror quality.
- Mirror resolution.
- Mirror update rate.
- Water quality.
- Vegetation density.
- Grass density.
- Building detail.
- Road detail.
- Vehicle detail.
- Draw distance.
- Weather quality.
- Rain effects.
- Fog quality.
- Particle quality.
- Post-processing.
- Bloom.
- Motion blur.
- Depth of field.
- Camera shake.
- Traffic density.
- Pedestrian density.

Tạo từng mức preset thực sự thay đổi renderer và mức sử dụng tài nguyên.

Không chỉ thay đổi giá trị hiển thị trên giao diện.

Very Low:

- Ưu tiên 720p.
- Giảm số lượng shadow caster.
- Giảm khoảng cách bóng.
- Giảm chi tiết vegetation.
- Giảm texture resolution.
- Giảm chi tiết nội thất không cần thiết.
- Giảm mirror resolution.
- Giảm mirror update rate.
- Tắt hiệu ứng hậu kỳ nặng.
- Giảm mật độ phương tiện nền.
- Sử dụng LOD mạnh hơn.

Không được tắt hoàn toàn:

- Gương chiếu hậu cần thiết.
- Biển báo giao thông.
- Đèn giao thông.
- Vạch kẻ đường.
- Đồng hồ tốc độ.
- Người đi bộ trong tình huống.
- Các phương tiện ảnh hưởng trực tiếp đến bài tập.

Chất lượng thấp vẫn phải đảm bảo khả năng tập lái.

==================================================
10. TỐI ƯU RENDERING VÀ BỘ NHỚ
==================================================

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

==================================================
11. HỆ THỐNG MENU CHÍNH
==================================================

Tên game hiển thị:

CarSML

Phong cách giao diện:

- Hiện đại.
- Chuyên nghiệp.
- Dễ đọc.
- Gọn gàng.
- Dark theme.
- Màu xanh than.
- Màu xám đậm.
- Chữ trắng.
- Accent vàng cam.
- Animation chuyển màn hình nhẹ.
- Không sử dụng quá nhiều hiệu ứng neon.
- Không thiết kế theo phong cách game mobile.

Sử dụng font UI có đầy đủ ký tự tiếng Việt và giấy phép phù hợp.

Main menu bao gồm:

- Tiếp tục
- Chuyến đi mới
- Lái xe tự do
- Học lái xe
- Sân tập
- Thi thử
- Chọn tuyến đường
- Gara
- Hồ sơ tài xế
- Lịch sử chuyến đi
- Phạt nguội
- Tra cứu biển báo
- Cài đặt
- Hướng dẫn
- Thoát

Nền menu có thể là môi trường 3D trong game.

Ví dụ một chiếc sedan đang đỗ tại trạm dừng nghỉ trên cao tốc Việt Nam.

Camera chuyển động nhẹ.

Ánh sáng thay đổi theo thời gian.

Menu phải sử dụng ít tài nguyên khi người chơi không thao tác.

Giảm FPS của background menu nếu phù hợp.

==================================================
12. MÀN HÌNH CHỌN TUYẾN ĐƯỜNG
==================================================

Thiết kế màn hình chọn tuyến theo phong cách bản đồ GPS hiện đại.

Bên trái:

- Điểm xuất phát.
- Điểm đến.
- Danh sách tuyến có sẵn.
- Tỉnh hoặc thành phố.
- Loại đường.
- Độ khó.
- Khoảng cách.
- Thời gian dự kiến.
- Số trạm thu phí.
- Số điểm dừng nghỉ.
- Điều kiện giao thông.
- Thời tiết.
- Khung giờ.

Bên phải:

- Bản đồ tương tác.
- Zoom in.
- Zoom out.
- Pan.
- Đường đi được highlight.
- Vị trí xuất phát.
- Vị trí đích.
- Điểm dừng.
- Các tuyến thay thế.
- Tên địa danh.

Tùy chọn:

- Ưu tiên cao tốc.
- Tránh cao tốc.
- Tránh đường thu phí.
- Ưu tiên quốc lộ.
- Ưu tiên đường ngắn.
- Ưu tiên đường dễ.
- Lái một chiều.
- Lái khứ hồi.
- Tự chọn điểm xuất phát.
- Tự chọn điểm kết thúc.

Nút bắt đầu:

"Bắt đầu hành trình"

Mọi tuyến hiển thị ở trạng thái có thể chơi phải có map và gameplay thực tế.

Tuyến chưa hoàn thiện phải ghi rõ trạng thái.

==================================================
13. HỆ THỐNG BẢN ĐỒ VIỆT NAM
==================================================

Xây dựng hệ thống bản đồ dựa trên dữ liệu địa lý thực tế có quyền sử dụng.

Ưu tiên nghiên cứu:

- OpenStreetMap.
- Open elevation data.
- Public GIS datasets.
- Dữ liệu địa hình có giấy phép phù hợp.
- Dữ liệu do project tự xây dựng.
- Asset môi trường nguyên bản.

Tạo pipeline xử lý:

1. Import dữ liệu địa lý.
2. Chuẩn hóa tọa độ.
3. Xác định loại đường.
4. Xác định số làn.
5. Xác định hướng di chuyển.
6. Xây dựng lane graph.
7. Xây dựng road spline.
8. Sinh mesh đường.
9. Sinh collider.
10. Sinh vạch kẻ đường.
11. Sinh nút giao.
12. Sinh biển báo.
13. Sinh địa hình.
14. Sinh công trình.
15. Sinh vegetation.
16. Sinh hệ thống AI navigation.
17. Chia chunk.
18. Tối ưu asset.
19. Validate.
20. Export map pack.

Không tự ý tải hàng loạt dữ liệu bản đồ thương mại hoặc sử dụng dữ liệu không có quyền phân phối.

Duy trì thông tin nguồn và nghĩa vụ ghi công.

Kiểm tra nghĩa vụ của giấy phép ODbL khi sử dụng OpenStreetMap.

Hệ thống map phải cho phép chỉnh sửa thủ công.

Dữ liệu OpenStreetMap có thể thiếu hoặc sai:

- Số làn.
- Biển báo.
- Giới hạn tốc độ.
- Vạch đường.
- Đèn tín hiệu.
- Công trình mới.
- Hướng rẽ.
- Độ cao cầu.
- Phân luồng giao thông.

Không coi dữ liệu tự động nhập vào là chính xác tuyệt đối.

Hỗ trợ hai loại tuyến:

1. Tuyến mô phỏng rút gọn.
2. Tuyến mô phỏng theo tỉ lệ thực.

Hiển thị rõ loại tuyến trong menu.

Ưu tiên triển khai tuyến rút gọn có chất lượng cao trước.

Khi rút gọn bản đồ, giữ đúng tỉ lệ vật lý của:

- Chiều rộng làn.
- Khoảng cách vạch.
- Bán kính cua.
- Chiều rộng đường.
- Độ dốc.
- Tầm nhìn.
- Khoảng cách xử lý tình huống.
- Khoảng cách phanh.
- Độ dài làn nhập và thoát.

Không thu nhỏ đường khiến xe phải xử lý phi thực tế.

==================================================
14. DANH SÁCH TUYẾN ĐƯỜNG
==================================================

Giai đoạn đầu triển khai:

TUYẾN 01

Hà Nội - Hải Phòng

Bao gồm:

- Đường đô thị.
- Đường vành đai phù hợp.
- Đường dẫn cao tốc.
- Nút giao.
- Cao tốc Hà Nội - Hải Phòng.
- Làn tăng tốc.
- Làn giảm tốc.
- Trạm thu phí.
- Trạm dừng nghỉ khi phù hợp.
- Đường vào thành phố.
- Điểm kết thúc và bãi đỗ xe.

Có lựa chọn tuyến quốc lộ thay thế.

TUYẾN 02

Đà Nẵng - Huế

Bao gồm:

- Đường thành phố.
- Đường ven biển phù hợp.
- Quốc lộ.
- Đèo Hải Vân.
- Hầm Hải Vân.
- Đường đèo dốc.
- Khúc cua nguy hiểm.
- Cảnh quan núi và biển.

Cho phép lựa chọn qua đèo hoặc qua hầm khi phù hợp với loại xe và quy định thực tế.

Các tuyến mở rộng sau khi hoàn thành hai tuyến đầu:

- Hà Nội - Ninh Bình.
- Hà Nội - Hạ Long.
- Hà Nội - Lào Cai.
- Hà Nội - Thái Nguyên.
- Hà Nội - Bắc Ninh.
- Hà Nội - Nội Bài.
- Hà Nội - Vinh.
- Đà Nẵng - Quảng Ngãi.
- TP.HCM - Vũng Tàu.
- TP.HCM - Đà Lạt.
- TP.HCM - Cần Thơ.
- TP.HCM - Long Thành.
- TP.HCM - Phan Thiết.
- Nha Trang - Đà Lạt.

Không triển khai hàng loạt tuyến sơ sài.

Hoàn thiện tuyến đầu tiên đủ để chơi thực tế trước khi mở rộng.

Mỗi tuyến phải có:

- Route ID.
- Route name.
- Start location.
- End location.
- Route geometry.
- Supported directions.
- Distance.
- Estimated travel time.
- Road type.
- Difficulty.
- Weather support.
- Traffic configuration.
- Map version.
- Data source.
- Validation status.

==================================================
15. PHONG CẢNH VIỆT NAM
==================================================

Môi trường phải có đặc trưng Việt Nam.

Không tạo bản đồ mang phong cách đường phố Mỹ hoặc châu Âu rồi chỉ thay đổi ngôn ngữ biển báo.

Môi trường đô thị:

- Nhà ống.
- Nhà mặt phố.
- Cửa hàng nhỏ.
- Quán ăn.
- Quán cà phê.
- Tiệm sửa xe.
- Cửa hàng tạp hóa.
- Hiệu thuốc.
- Chợ.
- Biển hiệu tiếng Việt.
- Vỉa hè.
- Xe máy đỗ.
- Cột điện.
- Dây điện.
- Cây ven đường.
- Ngõ nhỏ.
- Chung cư.
- Tòa nhà văn phòng.
- Xe buýt.
- Nhà chờ xe buýt.

Môi trường ngoại thành:

- Nhà dân.
- Nhà xưởng.
- Khu công nghiệp.
- Đồng ruộng.
- Cây chuối.
- Cây tre.
- Kênh mương.
- Ao hồ.
- Đường bê tông.
- Cầu nhỏ.
- Quán nước ven đường.
- Cửa hàng vật liệu xây dựng.

Môi trường cao tốc:

- Dải phân cách.
- Hộ lan.
- Cọc tiêu.
- Biển chỉ dẫn.
- Cầu vượt.
- Hệ thống thoát nước.
- Camera giao thông.
- Trạm thu phí.
- Trạm dừng nghỉ.
- Làn khẩn cấp.
- Rào chắn.
- Cột kilomet.
- Đèn đường tại khu vực phù hợp.

Môi trường miền núi:

- Vách đá.
- Đèo dốc.
- Taluy.
- Cây rừng.
- Suối.
- Sương mù.
- Hộ lan.
- Khúc cua khuất.
- Biển cảnh báo.
- Xe tải leo dốc.

Môi trường miền Trung:

- Đồi núi.
- Bờ biển.
- Cát.
- Cây ven biển.
- Cửa hầm.
- Đường đèo.
- Vùng dân cư đặc trưng.

Tạo hệ thống procedural placement có kiểm soát.

Tránh việc lặp lại cùng một ngôi nhà liên tục.

Sử dụng nhiều biến thể:

- Hình dạng.
- Màu sắc.
- Kích thước.
- Vật liệu.
- Độ cũ.
- Biển hiệu.
- Cửa sổ.
- Mái nhà.

Đảm bảo sự đa dạng nhưng tối ưu draw call.

==================================================
16. HỆ THỐNG ĐƯỜNG
==================================================

Hỗ trợ:

- Đường một chiều.
- Đường hai chiều.
- Đường nhiều làn.
- Đường có dải phân cách.
- Đường không có dải phân cách.
- Đường dành riêng cho một số phương tiện.
- Đường hỗn hợp.
- Quốc lộ.
- Cao tốc.
- Đường làng.
- Đường đô thị.
- Đường đèo.
- Đường hầm.
- Cầu.
- Cầu vượt.
- Nút giao khác mức.
- Vòng xuyến.
- Ngã ba.
- Ngã tư.
- Ngã năm.
- Đường gom.
- Đường dẫn.
- Làn nhập.
- Làn thoát.
- Làn khẩn cấp.
- Làn rẽ.
- Điểm quay đầu.
- Đường đang thi công.

Mỗi Road Segment cần có:

- ID.
- Geometry.
- Lane count.
- Lane width.
- Lane direction.
- Surface material.
- Speed rules.
- Vehicle restrictions.
- Lane markings.
- Connection graph.
- Elevation.
- Banking.
- Road condition.
- Traffic density.
- Sign references.
- Junction references.

Mô phỏng các bề mặt:

- Nhựa đường mới.
- Nhựa đường cũ.
- Bê tông.
- Đường ướt.
- Đường gồ ghề.
- Đường sỏi khi phù hợp.
- Ổ gà.
- Gờ giảm tốc.
- Nắp cống.
- Vạch rung.

Từng loại mặt đường có ảnh hưởng phù hợp đến:

- Độ bám.
- Âm thanh.
- Độ rung.
- Quãng đường phanh.
- Phản hồi vô lăng.
- Hệ thống treo.

==================================================
17. HỆ THỐNG GARA VÀ CHỌN XE
==================================================

Tạo màn hình gara 3D.

Người chơi có thể:

- Chọn xe.
- Xoay camera quanh xe.
- Zoom.
- Xem ngoại thất.
- Xem nội thất.
- Chọn màu.
- Chọn loại hộp số khi xe hỗ trợ.
- Xem thông số kỹ thuật.
- So sánh xe.
- Chọn xe sử dụng.
- Kiểm tra nhiên liệu.
- Kiểm tra tình trạng xe.

Giai đoạn đầu phải có tối thiểu ba xe khác biệt thực sự:

1. Sedan hạng B số tự động.
2. Hatchback hoặc sedan số sàn.
3. SUV hoặc MPV số tự động.

Thiết kế xe theo các phân khúc phổ biến tại Việt Nam.

Các phân khúc tham khảo về kích thước và đặc tính sử dụng:

- Toyota Vios.
- Hyundai Accent.
- Honda City.
- Kia Morning.
- Hyundai Grand i10.
- Mitsubishi Xpander.
- Toyota Fortuner.
- Mazda CX-5.
- Ford Ranger.
- VinFast VF 3.
- VinFast VF 5.
- VinFast VF 6.

Tạo model xe nguyên bản có đặc tính tương ứng.

Không sao chép asset từ game khác.

Không sử dụng logo, model thương mại hoặc nội thất độc quyền khi chưa có quyền sử dụng.

Có thể đặt tên xe nội bộ:

- CarSML S15.
- CarSML H12.
- CarSML X20.
- CarSML M15.
- CarSML E5.

Mỗi xe có file cấu hình riêng.

Thông số bao gồm:

- Length.
- Width.
- Height.
- Wheelbase.
- Track width.
- Mass.
- Center of mass.
- Engine power.
- Torque curve.
- Idle RPM.
- Maximum RPM.
- Gear ratios.
- Final drive.
- Tire radius.
- Tire width.
- Tire grip.
- Brake force.
- Steering ratio.
- Maximum steering angle.
- Turning radius.
- Suspension stiffness.
- Suspension damping.
- Fuel capacity.
- Fuel consumption.
- Drivetrain.
- Drag coefficient.
- Frontal area.
- Seating position.
- Mirror positions.
- Dashboard configuration.
- Camera positions.

Xe khác nhau phải có cảm giác lái khác nhau.

Không chỉ sử dụng một xe rồi thay đổi model ngoại thất.

==================================================
18. MÔ PHỎNG VẬT LÝ XE
==================================================

Đây là một trong những hệ thống quan trọng nhất.

Sử dụng đơn vị vật lý SI.

Distance: meter.
Time: second.
Mass: kilogram.
Force: newton.
Torque: newton-meter.

Hiển thị tốc độ cho người chơi bằng km/h.

Sử dụng fixed timestep.

Bắt đầu với physics update 60 Hz.

Tăng substep hoặc physics frequency khi có bằng chứng cần thiết.

Mô phỏng:

- Vehicle rigid body.
- Wheel contact.
- Suspension travel.
- Suspension spring.
- Suspension damping.
- Tire friction.
- Longitudinal slip.
- Lateral slip.
- Slip angle.
- Rolling resistance.
- Aerodynamic drag.
- Engine torque.
- Transmission.
- Differential.
- Brake force.
- Weight transfer.
- Steering geometry.
- Ackermann steering.
- Steering return.
- Engine braking.
- Hill climbing.
- Hill descent.
- Collision.
- Ground surface.
- Traction loss.
- Wheel lock khi phù hợp.
- ABS khi xe có trang bị.
- Traction control khi xe có trang bị.

Không di chuyển xe bằng cách thay đổi trực tiếp transform theo phím WASD.

Điều khiển phải thông qua:

- Throttle input.
- Brake input.
- Steering input.
- Clutch input.
- Gear state.
- Applied forces.
- Applied torques.

Khi nhấn ga, xe tăng tốc theo mô-men động cơ.

Khi nhả ga, xe trôi theo quán tính và lực cản.

Khi xuống dốc, xe có xu hướng tăng tốc.

Khi lên dốc, xe cần lực kéo phù hợp.

Khi phanh gấp, tải trọng chuyển về phía trước.

Khi vào cua nhanh, xe có xu hướng mất bám phù hợp với giới hạn lốp.

Mô phỏng ảnh hưởng của:

- Trọng lượng.
- Loại xe.
- Tải trọng.
- Mặt đường ướt.
- Độ dốc.
- Tốc độ.
- Góc lái.
- Thời tiết.

Tạo automated tests cho:

- 0-50 km/h.
- 0-100 km/h khi xe hỗ trợ.
- Quãng đường phanh.
- Quãng đường thả trôi.
- Bán kính quay đầu.
- Độ ổn định khi đi thẳng.
- Độ ổn định ở tốc độ cao.
- Khả năng leo dốc.
- Độ trượt trên đường ướt.
- Độ ổn định khi FPS thay đổi.
- Va chạm với vật thể.
- Phanh trên đường dốc.

Không tự bịa thông số để tuyên bố mô phỏng chính xác tuyệt đối.

Ghi rõ thông số thực tế và thông số ước lượng.

==================================================
19. HỘP SỐ TỰ ĐỘNG VÀ SỐ SÀN
==================================================

Hộp số tự động hỗ trợ:

- P.
- R.
- N.
- D.
- S khi phù hợp.
- Manual mode khi phù hợp.

Mô phỏng:

- Giữ phanh để chuyển số khi cần.
- Creep ở tốc độ thấp.
- Tự động tăng số.
- Tự động giảm số.
- Kickdown.
- Engine braking.
- Shift delay.
- RPM changes.
- Bảo vệ hệ truyền động khi chuyển số nguy hiểm.

Hộp số sàn hỗ trợ:

- Neutral.
- Gear 1.
- Gear 2.
- Gear 3.
- Gear 4.
- Gear 5.
- Gear 6 nếu xe có.
- Reverse.
- Clutch pedal.

Mô phỏng:

- Đạp côn.
- Nhả côn.
- Điểm tiếp xúc côn.
- Côn trượt.
- Chết máy.
- Khởi động lại.
- Vào số khi chưa đạp côn.
- Nhả côn quá nhanh.
- Đề-pa ngang dốc.
- Tụt dốc.
- Phối hợp côn ga.
- Phanh động cơ.
- Quá vòng tua.
- Vào sai số.

Cho phép bật hỗ trợ người mới:

- Automatic clutch.
- Automatic start.
- Anti-stall assistance.
- Hill start assistance.
- Simplified gearbox.

Chế độ Realistic phải cho phép tắt các hỗ trợ nhân tạo.

==================================================
20. GÓC NHÌN THỨ NHẤT VÀ NỘI THẤT
==================================================

Đây là yêu cầu bắt buộc ưu tiên cao nhất về hình ảnh.

Góc nhìn mặc định khi vào game phải là góc nhìn người lái thực tế bên trong cabin.

Camera đặt tại vị trí mắt tài xế.

Xe tại Việt Nam sử dụng vị trí ghế lái bên trái cho các xe tiêu chuẩn trong game.

Người chơi nhìn thấy:

- Vô lăng.
- Táp-lô.
- Đồng hồ tốc độ.
- Đồng hồ vòng tua.
- Kính chắn gió.
- Trụ A.
- Gương chiếu hậu trái.
- Gương chiếu hậu phải khi quay đầu phù hợp.
- Gương chiếu hậu trong xe.
- Màn hình trung tâm.
- Cửa gió điều hòa.
- Cần số.
- Một phần nội thất.
- Một phần nắp ca-pô tùy loại xe.

Không sử dụng camera đặt giữa xe nếu vị trí đó không tương ứng với ghế lái.

Không sử dụng ảnh PNG nội thất tĩnh để giả lập cabin 3D.

Không sử dụng một mẫu táp-lô cho tất cả xe.

Nội thất phải được dựng 3D.

Cho phép người chơi điều chỉnh:

- Chiều cao ghế.
- Tiến ghế.
- Lùi ghế.
- Góc tựa.
- Field of view.
- Góc nhìn dọc.
- Góc nhìn ngang.
- Khoảng cách mắt đến vô lăng.
- Độ rung camera.
- Head movement.
- Camera smoothing.

Hỗ trợ:

- Nhìn trái.
- Nhìn phải.
- Nhìn sau.
- Nhìn nhanh gương.
- Kiểm tra điểm mù.
- Nhìn xuống bảng điều khiển.
- Trở về góc mặc định.

Lưu cấu hình vị trí lái riêng cho từng xe.

Tạo chuyển động camera nhẹ khi:

- Khởi động động cơ.
- Phanh.
- Tăng tốc.
- Vào cua.
- Đi qua ổ gà.
- Qua gờ giảm tốc.
- Va chạm.

Không rung quá mức gây chóng mặt.

Có tùy chọn tắt hoàn toàn hiệu ứng chuyển động đầu.

==================================================
21. CÁC GÓC CAMERA KHÁC
==================================================

Tạo hệ thống camera có thể chuyển đổi.

Camera 1:

Cockpit view.
Góc ngồi sau vô lăng.
Góc mặc định.

Camera 2:

Dashboard hoặc windshield view.
Nhìn qua kính chắn gió.
Giảm phần vô lăng che khuất.

Camera 3:

Third-person chase camera.
Camera bám phía sau xe.

Camera 4:

Hood camera.
Camera trên nắp ca-pô.

Camera 5:

Front bumper camera.

Camera 6:

External orbit camera.
Xoay tự do quanh xe.

Camera 7:

Parking camera.
Camera hỗ trợ đỗ xe cho xe có trang bị.

Camera 8:

Replay cinematic camera.
Dùng trong chế độ xem lại.

Đảm bảo:

- Camera không xuyên tường.
- Camera không xuyên mặt đường.
- Camera không rung bất thường.
- Chuyển góc mượt.
- Camera không nhảy vị trí khi đổi chunk.
- Camera quay theo chuột.
- Có tùy chỉnh độ nhạy.
- Có reset.

Chế độ thi hoặc Realistic có thể khóa các camera ngoài xe.

==================================================
22. TÁP-LÔ VÀ THIẾT BỊ TRONG XE
==================================================

Tất cả đồng hồ phải lấy dữ liệu từ trạng thái simulation.

Bao gồm:

- Speedometer.
- Tachometer.
- Fuel gauge.
- Engine temperature.
- Gear indicator.
- Odometer.
- Trip meter.
- Clock.
- Turn indicator.
- Hazard indicator.
- High beam indicator.
- Low beam indicator.
- Parking brake indicator.
- Seatbelt warning.
- Engine warning.
- Battery warning khi phù hợp.
- ABS indicator khi phù hợp.
- Door warning khi có mô phỏng.
- Remaining range.
- Fuel consumption.

Các chuyển động cần hoạt động:

- Vô lăng quay theo góc lái.
- Kim tốc độ.
- Kim vòng tua.
- Cần số.
- Cần xi nhan.
- Gạt mưa.
- Bàn đạp.
- Nút khởi động.
- Màn hình GPS.
- Đèn nền táp-lô.
- Đồng hồ kỹ thuật số.

Mô phỏng trạng thái:

- Engine off.
- Accessory.
- Ignition.
- Starting.
- Engine running.
- Engine stalled.

Khi xe tắt máy, trạng thái đèn và đồng hồ phải phù hợp.

Khi khởi động, có trình tự kiểm tra đèn báo phù hợp với cấu hình xe.

Tạo chế độ điều khiển bằng chuột với các vị trí tương tác trong cabin.

Ví dụ:

- Nhấn nút Start.
- Bật đèn.
- Bật hazard.
- Điều chỉnh gương.
- Bật gạt mưa.
- Thay đổi màn hình GPS.

Đảm bảo mọi thao tác quan trọng có phím tắt tương ứng.

==================================================
23. HỆ THỐNG GƯƠNG CHIẾU HẬU
==================================================

Tạo ba gương chính:

- Gương ngoài bên trái.
- Gương ngoài bên phải.
- Gương trong cabin.

Gương hiển thị hình ảnh thực tế phía sau xe.

Sử dụng render-to-texture hoặc giải pháp phản chiếu tối ưu tương thích engine.

Không sử dụng hình ảnh có sẵn giả làm gương.

Gương phản ánh:

- Phương tiện phía sau.
- Xe đang vượt.
- Xe máy bên hông.
- Cảnh quan.
- Mặt đường.
- Ánh đèn vào ban đêm.

Cho phép chỉnh góc từng gương.

Tạo cấu hình riêng cho từng xe.

Mô phỏng vùng điểm mù hợp lý.

Tối ưu bằng:

- Mirror-specific culling.
- Mirror LOD.
- Lower mirror resolution.
- Reduced mirror draw distance.
- Reduced mirror refresh rate.
- Staggered mirror rendering.

Preset Low vẫn phải có gương hoạt động đủ để người chơi quan sát trước khi chuyển làn.

==================================================
24. ĐIỀU KHIỂN
==================================================

Hỗ trợ:

- Keyboard.
- Mouse.
- Gamepad.
- Steering wheel.
- Pedal.
- Clutch.
- H-pattern shifter khi thiết bị hỗ trợ.

Phím mặc định đề xuất:

W / Arrow Up       Ga
S / Arrow Down     Phanh
A / Arrow Left     Đánh lái trái
D / Arrow Right    Đánh lái phải
Space              Phanh tay
Q                  Xi nhan trái
E                  Xi nhan phải
H                  Hazard
L                  Đèn
K                  Đèn pha/cốt
V                  Gạt mưa
B                  Còi
I                  Khởi động động cơ
X                  Dây an toàn
C                  Đổi camera
M                  Bản đồ
Tab                Bật tắt HUD
Esc                Tạm dừng
F1                 Hướng dẫn
F2                 Thông tin xe
F3                 Thông tin hiệu năng
F4                 Điều chỉnh ghế
F5                 Điều chỉnh gương

Bổ sung phím phù hợp cho:

- Côn.
- Tăng số.
- Giảm số.
- Vào số lùi.
- Nhìn trái.
- Nhìn phải.
- Nhìn sau.
- Reset camera.
- Cruise control.
- Đèn sương mù.
- Tắt mở GPS.

Không sử dụng mapping xung đột.

Cho phép thay đổi toàn bộ key binding.

Đối với bàn phím:

- Progressive throttle.
- Progressive braking.
- Steering smoothing.
- Speed-sensitive steering.
- Auto-centering.
- Adjustable steering speed.

Không để nhấn phím một lần là bánh xe quay tức thời đến góc tối đa.

Đối với gamepad:

- Analog steering.
- Analog throttle.
- Analog brake.
- Deadzone.
- Sensitivity curve.
- Vibration.

Đối với vô lăng:

- Device detection.
- Steering calibration.
- Pedal calibration.
- Rotation range.
- Invert axis.
- Deadzone.
- Combined pedal support.
- Separate pedal support.
- Force feedback khi có backend hỗ trợ.

Ưu tiên khả năng tương thích với các thiết bị phổ biến.

Chỉ công bố thiết bị đã hỗ trợ sau khi kiểm thử.

==================================================
25. HỆ THỐNG GIAO THÔNG AI
==================================================

Tạo hệ thống giao thông đặc trưng Việt Nam.

Các loại phương tiện:

- Xe máy số.
- Xe tay ga.
- Xe máy điện.
- Xe đạp.
- Xe đạp điện khi phù hợp.
- Ô tô con.
- Sedan.
- SUV.
- MPV.
- Taxi.
- Xe buýt.
- Xe khách.
- Xe tải nhỏ.
- Xe tải lớn.
- Container.
- Xe cứu thương.
- Xe cứu hỏa.
- Xe ưu tiên phù hợp.
- Xe công trình.

Từng loại phương tiện có:

- Kích thước.
- Tốc độ mục tiêu.
- Khả năng tăng tốc.
- Khả năng phanh.
- Bán kính quay.
- Phạm vi quan sát.
- Thời gian phản ứng.
- Khoảng cách bám xe.
- Hành vi chuyển làn.
- Loại đường được phép đi.

AI hỗ trợ:

- Lane following.
- Car following.
- Lane changing.
- Overtaking.
- Merging.
- Yielding.
- Intersection negotiation.
- Roundabout navigation.
- Traffic light compliance.
- Speed limit compliance.
- Obstacle avoidance.
- Emergency braking.
- Route planning.
- Congestion handling.
- Deadlock detection.

Có thể sử dụng các mô hình như IDM, MOBIL hoặc giải pháp phù hợp.

Đảm bảo AI:

- Không xuyên xe.
- Không quay đầu bất thường.
- Không đổi làn tức thời.
- Không spawn ngay trước đầu xe người chơi.
- Không phanh vô lý liên tục.
- Không mắc kẹt vĩnh viễn ở nút giao.
- Không biến mất trước mắt người chơi.
- Không đi xuyên dải phân cách.
- Không đi sai cao độ ở cầu vượt.
- Không đi vào loại đường bị cấm ngoài tình huống có chủ đích.

Mô phỏng đặc trưng giao thông Việt Nam:

- Xe máy đi sát lề.
- Xe máy xuất hiện từ ngõ nhỏ.
- Xe máy đi bên cạnh ô tô.
- Xe máy nằm trong điểm mù.
- Xe buýt tấp vào trạm.
- Xe taxi dừng đón khách.
- Xe tải đi chậm khi lên dốc.
- Xe con chuyển làn.
- Xe phía trước phanh bất ngờ.
- Người đi bộ qua đường.
- Phương tiện rẽ vào nhà dân.

Tạo nhiều mức hành vi:

- Cẩn thận.
- Bình thường.
- Thiếu kiên nhẫn.
- Ít kinh nghiệm.
- Hành vi bất ngờ có kiểm soát.

Không cố tình tạo tình huống bất khả kháng chỉ để phạt người chơi.

==================================================
26. MẬT ĐỘ GIAO THÔNG
==================================================

Cho phép chọn:

- Đường vắng.
- Thưa.
- Bình thường.
- Đông.
- Giờ cao điểm.
- Ùn tắc.

Mật độ phụ thuộc vào:

- Thời gian trong ngày.
- Loại đường.
- Khu vực.
- Thời tiết.
- Kịch bản.
- Graphics settings.

Tối ưu AI theo khoảng cách:

Vùng gần:

- Physics đầy đủ khi cần.
- Steering.
- Braking.
- Collision.
- Lane behavior.
- Decision making.

Vùng trung bình:

- Simplified vehicle movement.
- Reduced update frequency.
- Simplified physics.

Vùng xa:

- Lightweight traffic state.
- Route graph simulation.
- Không cần full physics.

Đảm bảo chuyển đổi giữa các mức không gây hiện tượng teleport.

==================================================
27. HỆ THỐNG NGƯỜI ĐI BỘ
==================================================

Mô phỏng:

- Đi trên vỉa hè.
- Chờ tại vạch qua đường.
- Qua đường theo tín hiệu.
- Đi qua đường ở khu vực được phép.
- Người xuất hiện từ sau vật cản trong bài tập.
- Người đi bộ tại trường học.
- Người đi bộ tại chợ.
- Người đi bộ tại bến xe.

Có nhiều tốc độ đi bộ.

Có animation phù hợp.

Không cần hiệu ứng thương tích đồ họa.

Nếu xảy ra va chạm nghiêm trọng:

- Ghi nhận sự kiện.
- Tạm dừng bài tập khi phù hợp.
- Hiển thị replay.
- Phân tích nguyên nhân.
- Cho người chơi tập lại.

Không tự động kết luận lỗi pháp lý của người chơi khi thiếu dữ kiện.

==================================================
28. BIỂN BÁO GIAO THÔNG VIỆT NAM
==================================================

Xây dựng thư viện biển báo giao thông Việt Nam theo quy chuẩn chính thức còn hiệu lực.

Bắt đầu nghiên cứu từ:

QCVN 41:2024/BGTVT

Thông tư 51/2024/TT-BGTVT

Kiểm tra các văn bản sửa đổi, bổ sung hoặc thay thế tại ngày phát triển.

Sử dụng nguồn chính thức.

Các nhóm biển:

- Biển báo cấm.
- Biển hiệu lệnh.
- Biển cảnh báo nguy hiểm.
- Biển chỉ dẫn.
- Biển phụ.
- Biển chỉ dẫn trên đường cao tốc.
- Biển báo tạm thời.
- Hệ thống vạch kẻ đường.
- Hệ thống đèn tín hiệu.
- Cọc tiêu.
- Rào chắn.
- Dấu hiệu báo đường.

Mỗi biển cần có:

- Standard code.
- Vietnamese name.
- Category.
- Shape.
- Colors.
- Symbol.
- Dimensions.
- Placement rules.
- Orientation.
- Effective direction.
- Effective area.
- Lane applicability.
- Vehicle applicability.
- Time applicability.
- Supplementary sign support.
- Legal reference.
- Version.
- Validation status.

Tạo pipeline sinh biển từ dữ liệu vector hoặc SVG đã kiểm chứng.

Không sử dụng AI image generation để tạo nội dung biển báo cần độ chính xác pháp lý.

Đảm bảo:

- Đúng hình dạng.
- Đúng tỉ lệ.
- Đúng ký hiệu.
- Đúng màu viền.
- Đúng hướng.
- Đúng nội dung.
- Đúng phạm vi hiệu lực.
- Có khả năng phản quang vào ban đêm.
- Đọc được ở các mức đồ họa.

Tạo thư viện tra cứu biển báo trong menu.

Người chơi có thể:

- Tìm theo mã biển.
- Tìm theo tên.
- Xem hình ảnh.
- Xem ý nghĩa.
- Xem phạm vi áp dụng.
- Xem tình huống minh họa.
- Làm bài tập nhận diện.

Theo dõi biển nào đã hoàn thành, đã đối chiếu và còn thiếu.

Không tuyên bố đã hỗ trợ toàn bộ quy chuẩn nếu chưa hoàn thiện thư viện.

==================================================
29. HỆ THỐNG LUẬT GIAO THÔNG VIỆT NAM
==================================================

Xây dựng một Traffic Rule Engine độc lập.

Không hardcode luật trực tiếp vào player controller hoặc UI.

Nghiên cứu văn bản pháp luật chính thức.

Các nguồn khởi đầu:

- Luật Trật tự, an toàn giao thông đường bộ 36/2024/QH15.
- Văn bản hợp nhất 55/VBHN-VPQH.
- QCVN 41:2024/BGTVT.
- Thông tư 38/2024/TT-BGTVT.
- Nghị định 168/2024/NĐ-CP.
- Nghị định 238/2026/NĐ-CP.
- Các văn bản sửa đổi, bổ sung và thay thế liên quan.

Kiểm tra hiệu lực thực tế của từng quy định trước khi đưa vào game.

Nguồn tra cứu ưu tiên:

https://vanban.chinhphu.vn/

https://chinhphu.vn/

https://congbao.chinhphu.vn/

https://vbpl.vn/

https://moc.gov.vn/

https://tieuchuan.vsqi.gov.vn/

Không lấy mức phạt từ trí nhớ.

Không tự suy diễn mức phạt.

Không lấy bài đăng mạng xã hội làm nguồn chính.

Mỗi rule có:

- Rule ID.
- Legal document.
- Article.
- Clause.
- Point.
- Effective from.
- Effective until.
- Vehicle category.
- Road category.
- Location context.
- Trigger conditions.
- Exceptions.
- Required evidence.
- Fine minimum.
- Fine maximum.
- License point deduction.
- Additional consequences.
- Vietnamese description.
- Source URL.
- Last verification date.
- Verification status.

Tạo cấu trúc dữ liệu có phiên bản.

Ví dụ:

data/laws/vietnam/
├── manifest.json
├── speed_limits.json
├── highway_rules.json
├── intersection_rules.json
├── parking_rules.json
├── overtaking_rules.json
├── lane_rules.json
├── vehicle_rules.json
├── penalties.json
├── exceptions.json
└── sources.json

Đây là cấu trúc tham khảo, có thể lựa chọn định dạng phù hợp hơn.

Xây dựng công cụ validate dữ liệu.

Kiểm tra:

- Rule trùng ID.
- Rule không có nguồn.
- Khoảng mức phạt không hợp lệ.
- Ngày hiệu lực sai.
- Quy định hết hiệu lực.
- Điều kiện xung đột.
- Ngưỡng tốc độ chồng nhau.
- Thiếu ngoại lệ.
- Sai loại phương tiện.

Các quy định chưa được xác minh không được dùng để áp dụng mức phạt chính thức trong game.

Có thể dùng làm lời nhắc kỹ năng khi ghi rõ tính chất.

==================================================
30. CÁC HÀNH VI CẦN PHÁT HIỆN
==================================================

Xây dựng hệ thống phát hiện hành vi từ dữ liệu simulation thực tế.

Bao gồm:

- Chạy quá tốc độ.
- Không đáp ứng tốc độ tối thiểu khi quy định áp dụng.
- Vượt đèn đỏ.
- Không chấp hành tín hiệu giao thông.
- Đi sai làn.
- Đi sai phần đường.
- Đè hoặc cắt vạch trái quy định.
- Không tuân thủ biển báo.
- Đi ngược chiều.
- Đi vào đường cấm.
- Đi vào làn cấm.
- Chuyển làn không đúng quy định.
- Chuyển làn không xi nhan.
- Rẽ không xi nhan.
- Không nhường đường khi có nghĩa vụ.
- Không nhường người đi bộ khi có nghĩa vụ.
- Không nhường xe ưu tiên khi có nghĩa vụ.
- Vượt xe sai quy định.
- Dừng xe sai quy định.
- Đỗ xe sai quy định.
- Quay đầu sai quy định.
- Lùi xe sai quy định.
- Không thắt dây an toàn.
- Không sử dụng đèn theo quy định.
- Sử dụng đèn pha không phù hợp.
- Sử dụng còi trái quy định.
- Không giữ khoảng cách an toàn khi đủ dữ kiện.
- Đi vào làn dừng khẩn cấp trái quy định.
- Dừng trên cao tốc trái quy định.
- Quay đầu trên cao tốc.
- Lùi trên cao tốc.
- Nhập làn không đúng quy định.
- Rời cao tốc không đúng quy định.
- Vi phạm quy định trong hầm đường bộ.

Phân biệt rõ:

- Hành vi vi phạm pháp luật đã xác minh.
- Lỗi kỹ năng.
- Tình huống nguy hiểm.
- Va chạm.
- Hành vi cần xem xét thêm.

Điểm kỹ năng không được tự động quy đổi thành tiền phạt.

Mỗi vi phạm cần có đủ dữ liệu chứng minh.

Ví dụ với đèn giao thông:

- Xác định đúng hướng đi.
- Xác định đèn điều khiển làn xe.
- Xác định vạch dừng.
- Xác định thời điểm xe vượt vạch.
- Xác định trạng thái đèn tại thời điểm đó.
- Kiểm tra đèn mũi tên.
- Kiểm tra ngoại lệ.
- Kiểm tra hiệu lệnh điều khiển giao thông khi có.
- Ghi lại dữ liệu.

Không phạt người chơi chỉ vì xe đang nằm trong giao lộ khi đèn chuyển đỏ.

Mỗi lỗi liên tục phải có cơ chế chống ghi nhận lặp lại theo frame.

==================================================
31. CAMERA PHẠT NGUỘI
==================================================

Tạo hệ thống camera giao thông mô phỏng.

Các loại camera:

- Camera tốc độ.
- Camera đèn tín hiệu.
- Camera làn đường.
- Camera giám sát nút giao.
- Camera giám sát cao tốc.
- Camera tại khu vực trạm thu phí.
- Camera quan sát đa làn.

Mỗi camera có:

- Camera ID.
- Location.
- Rotation.
- Field of view.
- Detection area.
- Monitored lanes.
- Monitored directions.
- Supported violations.
- Visibility conditions.
- Detection configuration.

Camera chỉ ghi nhận hành vi trong khu vực quan sát và phạm vi được mô phỏng.

Không tự động cho mọi camera khả năng phát hiện mọi loại lỗi.

Khi phát hiện sự kiện:

1. Lưu thời gian.
2. Lưu vị trí.
3. Lưu tên tuyến.
4. Lưu loại phương tiện.
5. Lưu biển số mô phỏng.
6. Lưu loại vi phạm.
7. Lưu tốc độ tại thời điểm đó.
8. Lưu giới hạn tốc độ khi liên quan.
9. Lưu trạng thái đèn khi liên quan.
10. Lưu dữ liệu biển báo liên quan.
11. Lưu ảnh bằng chứng hoặc replay.
12. Lưu căn cứ pháp lý.
13. Lưu khung tiền phạt.
14. Lưu thông tin trừ điểm nếu áp dụng.

Chế độ Tutorial:

Có thể cảnh báo ngay sau hành vi.

Chế độ Realistic:

Không hiện thông báo phạt ngay giữa màn hình.

Sau chuyến đi hoặc sau một khoảng thời gian trong game, người chơi nhận thông báo phạt nguội.

Tạo màn hình:

"Tra cứu phạt nguội"

Bao gồm:

- Danh sách thông báo.
- Ngày giờ.
- Địa điểm.
- Biển số mô phỏng.
- Phương tiện.
- Hành vi.
- Trạng thái.
- Mức phạt mô phỏng.
- Điểm bị trừ nếu áp dụng.
- Hình ảnh.
- Replay.
- Căn cứ.
- Giải thích lỗi.
- Hướng xử lý đúng.
- Nút tập lại.

Không kết nối cơ sở dữ liệu công dân thật.

Không tra cứu biển số thật.

Không thu tiền thật.

Tất cả phải được ghi rõ là dữ liệu mô phỏng trong game.

==================================================
32. CẢNH SÁT GIAO THÔNG MÔ PHỎNG
==================================================

Tạo các tình huống xử lý vi phạm tại chỗ.

Ví dụ:

- Chốt kiểm tra mô phỏng.
- Xe tuần tra mô phỏng.
- Hiệu lệnh dừng xe.
- Điều tiết giao thông.
- Tình huống nhường đường.
- Phát hiện hành vi có đủ chứng cứ.

Khi được yêu cầu dừng xe trong game:

- Người chơi nhận tín hiệu rõ ràng.
- Có khu vực tấp vào an toàn.
- Người chơi giảm tốc.
- Bật xi nhan phù hợp.
- Dừng tại vị trí cho phép.
- Hiển thị kết quả kiểm tra.
- Hiển thị lỗi nếu có.
- Hiển thị thông tin quy định liên quan.

Xử lý dưới hình thức mô phỏng giáo dục.

Không tạo cơ chế hối lộ.

Không tạo gameplay hướng dẫn trốn tránh kiểm tra.

Không ghi nhận trùng một hành vi giữa xử lý tại chỗ và hệ thống phạt nguội.

==================================================
33. HỆ THỐNG GPS VÀ ĐIỀU HƯỚNG
==================================================

Tạo GPS tích hợp trong màn hình trung tâm của xe.

Không bắt buộc sử dụng minimap lớn phủ lên kính chắn gió.

GPS hỗ trợ:

- Bản đồ 2D.
- Vị trí hiện tại.
- Hướng xe.
- Tuyến đường.
- Điểm đến.
- Khoảng cách còn lại.
- Thời gian dự kiến.
- Hướng rẽ tiếp theo.
- Khoảng cách đến nút giao.
- Hướng dẫn làn.
- Lối ra cao tốc.
- Trạm thu phí.
- Trạm xăng.
- Trạm dừng nghỉ.
- Điểm dừng trung gian.
- Giới hạn tốc độ đã xác minh khi bật hỗ trợ.

Sử dụng graph routing như A*, Dijkstra hoặc thuật toán thích hợp.

Nếu người chơi đi sai đường:

- Không teleport.
- Không tự kết thúc game.
- Tính lại tuyến đường.
- Hướng dẫn cách quay lại hợp pháp.
- Cập nhật khoảng cách.
- Cập nhật thời gian đến.

Nếu người chơi bỏ lỡ lối ra cao tốc, GPS phải điều hướng đến lối ra phù hợp tiếp theo.

Không hướng dẫn lùi xe hoặc quay đầu trái quy định.

Cho phép:

- Tắt GPS.
- Chỉ hiển thị bản đồ.
- Chỉ dẫn bằng âm thanh khi có asset được phép.
- Thay đổi zoom.
- Đổi hướng bản đồ.
- Xem tổng quan tuyến.

==================================================
34. THỜI GIAN VÀ THỜI TIẾT
==================================================

Tạo hệ thống ngày đêm động.

Khung giờ:

- Rạng sáng.
- Bình minh.
- Buổi sáng.
- Buổi trưa.
- Buổi chiều.
- Hoàng hôn.
- Buổi tối.
- Đêm khuya.

Cho phép chọn giờ bắt đầu.

Cho phép chỉnh tốc độ thời gian trong game.

Ánh sáng môi trường thay đổi theo thời gian.

Mặt trời và bóng đổ thay đổi hợp lý theo vị trí địa lý khi dữ liệu hỗ trợ.

Thời tiết:

- Trời nắng.
- Nhiều mây.
- Âm u.
- Mưa nhỏ.
- Mưa vừa.
- Mưa lớn.
- Sương mù.
- Sương mù vùng núi.
- Thời tiết chuyển tiếp.

Ảnh hưởng của thời tiết:

- Tầm nhìn.
- Độ bám đường.
- Quãng đường phanh.
- Màu sắc mặt đường.
- Phản chiếu.
- Ánh sáng.
- Âm thanh.
- Hành vi AI.
- Tốc độ AI.
- Khoảng cách an toàn.

Hiệu ứng kính chắn gió:

- Giọt mưa.
- Vệt nước.
- Gạt mưa.
- Vùng kính được lau.
- Nước bắn từ xe phía trước.
- Kính mờ khi triển khai được mô hình phù hợp.

Hệ thống gạt mưa:

- Off.
- Intermittent.
- Low.
- High.
- Washer.

Khi trời mưa, gạt mưa phải thực sự ảnh hưởng đến khả năng quan sát.

Không chỉ phát animation trang trí.

==================================================
35. HỆ THỐNG ÁNH SÁNG
==================================================

Mô phỏng:

- Đèn pha.
- Đèn cốt.
- Đèn hậu.
- Đèn phanh.
- Đèn lùi.
- Xi nhan.
- Hazard.
- Đèn sương mù khi xe có.
- Đèn nội thất.
- Đèn táp-lô.
- Đèn đường.
- Đèn giao thông.
- Đèn trạm thu phí.
- Đèn trong hầm.

Ban đêm:

- Đèn xe phải chiếu sáng mặt đường.
- Vật liệu phản quang phải nhìn thấy hợp lý.
- Biển báo phải đọc được.
- Đèn xe đối diện gây ảnh hưởng thị giác ở mức phù hợp.
- Ánh sáng cabin không quá chói.
- Có khả năng điều chỉnh độ sáng táp-lô.

Khi đi vào hầm:

- Ánh sáng chuyển đổi.
- Exposure thích nghi.
- Đèn trong hầm hoạt động.
- Âm thanh thay đổi phù hợp.

Tối ưu số lượng đèn động.

Không sử dụng hàng nghìn shadow-casting lights cùng lúc.

==================================================
36. HỆ THỐNG ÂM THANH
==================================================

Xây dựng hệ thống phát âm thanh 3D với asset âm thanh hợp pháp.

Ưu tiên bản thu gốc hoặc thư viện có quyền phân phối.

Các nhóm âm thanh:

- Khởi động động cơ.
- Động cơ không tải.
- Động cơ tăng tốc.
- Động cơ giảm tốc.
- Chuyển số.
- Động cơ chết máy.
- Lốp trên đường nhựa.
- Lốp trên đường bê tông.
- Lốp trên đường ướt.
- Tiếng phanh.
- Tiếng trượt bánh.
- Tiếng gió.
- Tiếng mưa.
- Tiếng gạt mưa.
- Xi nhan.
- Hazard.
- Còi.
- Đóng mở cửa khi có.
- Dây an toàn.
- Cảnh báo.
- Tiếng xe máy.
- Tiếng xe tải.
- Tiếng xe buýt.
- Tiếng phương tiện đi ngang.
- Tiếng môi trường.
- Tiếng va chạm.
- Âm thanh trong hầm.

Âm thanh động cơ thay đổi theo:

- RPM.
- Engine load.
- Throttle.
- Gear.
- Vehicle type.
- Camera position.
- Cabin insulation.

Camera trong cabin và camera ngoài xe phải có cảm giác âm thanh khác nhau.

Tùy chỉnh âm lượng:

- Master.
- Engine.
- Environment.
- Traffic.
- Weather.
- Interface.
- Navigation.
- Interior.

Không sử dụng nhạc có bản quyền không được cấp phép.

Không cần nhạc nền trong gameplay.

Nếu thiếu asset âm thanh, tạo manifest ghi rõ asset cần bổ sung và tiếp tục hoàn thiện hệ thống phát âm thanh.

==================================================
37. NHIÊN LIỆU VÀ HỆ THỐNG XE
==================================================

Tạo hệ thống nhiên liệu mô phỏng.

Mức tiêu thụ phụ thuộc vào:

- Loại xe.
- RPM.
- Engine load.
- Tốc độ.
- Tăng tốc.
- Độ dốc.
- Thời gian chạy không tải.

Có:

- Dung tích bình nhiên liệu.
- Nhiên liệu hiện tại.
- Mức tiêu thụ trung bình.
- Mức tiêu thụ tức thời.
- Quãng đường còn có thể đi.
- Cảnh báo nhiên liệu thấp.

Người chơi có thể vào trạm xăng.

Quy trình:

- Đi vào đúng khu vực.
- Dừng xe.
- Chuyển số phù hợp.
- Kéo phanh tay.
- Tắt động cơ khi bài mô phỏng yêu cầu.
- Chọn lượng nhiên liệu.
- Xác nhận.
- Tiếp tục hành trình.

Tùy chọn bật tắt:

- Fuel consumption.
- Vehicle condition.
- Damage.
- Maintenance.
- Economy simulation.

Các tính năng này không được cản trở người chỉ muốn tập lái.

==================================================
38. TRẠM THU PHÍ VÀ TRẠM DỪNG NGHỈ
==================================================

Tạo hệ thống trạm thu phí phù hợp với tuyến.

Mô phỏng:

- Biển chỉ dẫn từ xa.
- Khu vực giảm tốc.
- Làn thu phí.
- Làn ETC.
- Barrier.
- Đèn báo làn.
- Xe xếp hàng.
- Tình trạng tài khoản mô phỏng.
- Lịch sử giao dịch mô phỏng.

Không sử dụng tài khoản ETC thật.

Không sử dụng tiền thật.

Tại trạm dừng nghỉ:

- Khu vực vào.
- Khu vực đỗ xe.
- Bãi đỗ.
- Trạm xăng khi phù hợp.
- Khu vực nghỉ.
- Lối ra.
- Làn nhập lại cao tốc.

Cho phép người chơi lưu checkpoint khi dừng xe an toàn.

==================================================
39. CHẾ ĐỘ CHƠI
==================================================

MODE 1 - HỌC LÁI XE

Dành cho người mới.

Có:

- Hướng dẫn từng bước.
- Hiển thị phím.
- Chỉ dẫn thao tác.
- Giải thích lỗi.
- Nhắc xi nhan.
- Nhắc quan sát.
- Nhắc tốc độ.
- Nhắc phanh.
- Hướng dẫn căn xe.

MODE 2 - LÁI XE TỰ DO

Không giới hạn nhiệm vụ.

Cho phép tự chọn:

- Xe.
- Map.
- Tuyến.
- Thời gian.
- Thời tiết.
- Giao thông.
- Điểm xuất phát.
- Điểm đến.
- Hỗ trợ lái.

MODE 3 - REALISTIC DRIVING

- Không HUD hỗ trợ khi người chơi chọn.
- Không hiển thị lỗi tức thời.
- Không tự phanh.
- Không tự đánh lái.
- Có phạt nguội.
- Có tình huống giao thông.
- Chỉ sử dụng thiết bị trong xe.
- Có thể khóa góc nhìn cabin.

MODE 4 - INTERCITY JOURNEY

- Lái xe liên tỉnh.
- Nhiều tuyến.
- Đường dài.
- Nhiên liệu.
- Trạm nghỉ.
- Trạm thu phí.
- Thay đổi thời tiết.
- Lưu và tiếp tục chuyến đi.

MODE 5 - DRIVING TEST

- Bài kiểm tra có điều kiện.
- Không gợi ý.
- Tính điểm.
- Ghi nhận lỗi.
- Phân tích cuối bài.
- Có thể thi lại.

MODE 6 - SCENARIO TRAINING

- Các tình huống độc lập.
- Có thể chọn tình huống.
- Có thể đặt lại.
- Có thể thay đổi độ khó.
- Có thể xem replay.
- Có hướng dẫn xử lý.

MODE 7 - PARKING SIMULATOR

- Luyện đỗ xe.
- Luyện lùi xe.
- Luyện ghép xe.
- Luyện quan sát gương.
- Luyện căn khoảng cách.

==================================================
40. HỆ THỐNG BÀI TẬP
==================================================

Xây dựng sân tập với các bài cơ bản:

- Làm quen vị trí lái.
- Chỉnh ghế.
- Chỉnh gương.
- Thắt dây an toàn.
- Khởi động xe.
- Làm quen chân ga.
- Làm quen chân phanh.
- Làm quen chân côn.
- Bắt đầu di chuyển.
- Dừng xe.
- Đi thẳng.
- Giữ làn.
- Đánh lái.
- Trả lái.
- Rẽ trái.
- Rẽ phải.
- Quay đầu.
- Căn lề.
- Căn đầu xe.
- Căn đuôi xe.
- Tiến vào chuồng.
- Lùi vào chuồng.
- Ghép xe ngang.
- Đỗ xe song song.
- Đỗ xe vuông góc.
- Đi đường hẹp.
- Qua đường chữ S.
- Qua đường vuông góc.
- Đề-pa ngang dốc.
- Dừng trên dốc.
- Xuống dốc.
- Phanh khẩn cấp.

Bài tập giao thông:

- Qua ngã tư có đèn.
- Qua ngã tư không đèn.
- Qua vòng xuyến.
- Nhường đường.
- Chuyển làn.
- Vượt xe.
- Quan sát điểm mù.
- Nhường người đi bộ.
- Qua khu dân cư.
- Qua trường học.
- Qua đường sắt khi có mô hình phù hợp.
- Gặp xe ưu tiên.
- Qua khu vực thi công.
- Lái xe trong mưa.
- Lái xe ban đêm.
- Lái xe sương mù.
- Lái xe trong hầm.
- Lái xe đường đèo.

Bài tập cao tốc:

- Đi vào đường dẫn.
- Tăng tốc trên làn nhập.
- Quan sát gương.
- Chọn khoảng trống.
- Nhập làn.
- Giữ tốc độ.
- Giữ khoảng cách.
- Chuyển làn.
- Vượt xe tải.
- Xử lý xe phía trước phanh.
- Nhận biết lối ra.
- Đi vào làn giảm tốc.
- Rời cao tốc.
- Xử lý bỏ lỡ lối ra.
- Xử lý sự cố xe mô phỏng.

Mỗi bài có:

- Lesson ID.
- Title.
- Description.
- Learning objective.
- Vehicle configuration.
- Spawn location.
- Initial conditions.
- Weather.
- Traffic.
- Success conditions.
- Failure conditions.
- Scoring.
- Tutorial guidance.
- Replay support.
- Restart checkpoint.

Không tuyên bố bài thi tương đương kỳ sát hạch chính thức nếu chưa đối chiếu tiêu chuẩn và được xác nhận.

==================================================
41. TÌNH HUỐNG GIAO THÔNG BẤT NGỜ
==================================================

Tạo Scenario Engine cho phép xây dựng tình huống.

Các tình huống mẫu:

- Xe máy từ ngõ đi ra.
- Xe phía trước phanh gấp.
- Xe tải che khuất tầm nhìn.
- Người đi bộ xuất hiện sau xe đỗ.
- Xe buýt rời trạm.
- Taxi dừng đột ngột.
- Xe trong điểm mù.
- Xe chuyển làn thiếu an toàn.
- Xe phía trước rẽ bất ngờ.
- Vật cản trên đường.
- Đường trơn do mưa.
- Đường đang thi công.
- Đường bị thu hẹp.
- Xe chết máy giữa đường.
- Xe cứu thương phía sau.
- Xe tải leo dốc chậm.
- Khúc cua khuất.
- Mưa lớn khi đang ở cao tốc.
- Sương mù trên đèo.
- Lối ra cao tốc sắp tới khi đang ở làn trong.

Tình huống có trigger dựa trên:

- Position.
- Speed.
- Time.
- Player action.
- Traffic state.
- Weather.
- Random seed.

Tình huống huấn luyện phải có khoảng thời gian phản ứng hợp lý.

Có thể tái hiện chính xác bằng seed và snapshot trạng thái.

==================================================
42. HỆ THỐNG CHẤM ĐIỂM TÀI XẾ
==================================================

Tạo hồ sơ tài xế.

Thông tin:

- Tên hiển thị.
- Avatar tùy chọn.
- Tổng kilomet.
- Tổng giờ lái.
- Số chuyến.
- Tuyến đã hoàn thành.
- Xe đã sử dụng.
- Bài tập đã hoàn thành.
- Lịch sử vi phạm.
- Lịch sử va chạm.
- Kỹ năng còn yếu.
- Điểm trung bình.
- Thành tích.

Điểm kỹ năng có thể tính trên thang 100.

Các nhóm đánh giá:

- Tuân thủ giao thông.
- Quan sát.
- Giữ làn.
- Kiểm soát tốc độ.
- Khoảng cách.
- Phanh.
- Chuyển làn.
- Xử lý tình huống.
- Đỗ xe.
- Độ êm khi lái.
- Tiết kiệm nhiên liệu khi bật.

Tách biệt:

- Điểm kỹ năng trong game.
- Điểm giấy phép lái xe mô phỏng.
- Tiền phạt mô phỏng.

Không sử dụng một hệ thống điểm duy nhất cho cả ba.

Sau chuyến đi hiển thị:

- Điểm xuất phát.
- Điểm đến.
- Quãng đường.
- Thời gian.
- Tốc độ trung bình.
- Tốc độ cao nhất.
- Nhiên liệu tiêu thụ.
- Số lần phanh gấp.
- Số lần chuyển làn.
- Số lần vi phạm.
- Số lần va chạm.
- Tổng điểm.
- Các lỗi cần cải thiện.
- Bài tập đề xuất.

Không suy luận người chơi không quan sát gương chỉ từ việc camera không quay nếu người chơi có thể quan sát gương trong FOV.

==================================================
43. REPLAY VÀ PHÂN TÍCH LỖI
==================================================

Xây dựng hệ thống replay nhẹ.

Không ghi toàn bộ video màn hình liên tục nếu không cần thiết.

Ưu tiên lưu:

- Simulation tick.
- Player input.
- Vehicle transform.
- Vehicle velocity.
- Wheel state.
- Vehicle controls.
- Traffic transforms.
- Traffic lights.
- Weather.
- Relevant events.
- Camera state.
- Snapshot định kỳ.
- Random seeds.

Tạo ring buffer.

Khi có vi phạm hoặc tình huống:

- Lưu tối thiểu 10 giây trước sự kiện.
- Lưu tối thiểu 5 giây sau sự kiện.
- Lưu các đối tượng liên quan.
- Lưu dữ liệu rules engine.

Chế độ xem lại:

- Play.
- Pause.
- Seek.
- 0.25x.
- 0.5x.
- 1x.
- 2x.
- Camera người lái.
- Camera bên ngoài.
- Camera từ trên cao.
- Camera giao thông.
- Camera tự do.

Cho phép overlay:

- Tốc độ.
- Giới hạn tốc độ.
- Trạng thái đèn.
- Vị trí xe.
- Vạch dừng.
- Hướng chuyển động.
- Vùng điểm mù.
- Khoảng cách.
- Vùng phát hiện.
- Thời điểm vi phạm.

Có nút:

"Tập lại tình huống này"

Khôi phục checkpoint trước tình huống.

Không cộng trùng lỗi khi người chơi xem replay hoặc luyện lại từ checkpoint.

==================================================
44. HỆ THỐNG LƯU GAME
==================================================

Lưu dữ liệu Windows trong:

%LOCALAPPDATA%/CarSML/

Cấu trúc tham khảo:

CarSML/
├── profiles/
├── saves/
├── settings/
├── replays/
├── screenshots/
├── logs/
├── cache/
└── reports/

Lưu:

- Hồ sơ.
- Cấu hình đồ họa.
- Cấu hình phím.
- Cấu hình vô lăng.
- Vị trí ghế.
- Vị trí gương.
- Xe đang chọn.
- Chuyến đi hiện tại.
- Checkpoint.
- Nhiên liệu.
- Thời gian.
- Tiến độ.
- Phạt nguội.
- Lịch sử.
- Replay.

Triển khai:

- Atomic save.
- Backup.
- Save versioning.
- Migration.
- Corruption detection.
- Recovery.
- Autosave.

Không ghi save trực tiếp vào thư mục Program Files.

Không mất tiến độ khi cập nhật game.

Cho phép người chơi:

- Tạo nhiều hồ sơ.
- Đổi hồ sơ.
- Xóa hồ sơ sau khi xác nhận.
- Xóa replay.
- Reset settings.
- Reset progress sau khi xác nhận.

Giới hạn dung lượng cache và replay.

Không để game tự tăng dung lượng không kiểm soát.

==================================================
45. HUD TRONG GAME
==================================================

Thiết kế HUD tối giản.

Chế độ người mới có thể hiển thị:

- Tốc độ hiện tại.
- Giới hạn tốc độ.
- Số đang sử dụng.
- Xi nhan.
- Đèn.
- Trạng thái dây an toàn.
- Phanh tay.
- GPS.
- Khoảng cách đến điểm tiếp theo.
- Hướng dẫn bài tập.
- Cảnh báo kỹ năng.

Chế độ Realistic:

- Ưu tiên táp-lô thật.
- GPS trong cabin.
- Không hiện đồng hồ tốc độ nổi nếu người chơi tắt.
- Không hiển thị mũi tên lớn giữa đường.
- Không hiển thị thông báo vi phạm liên tục.
- Không có giao diện che khuất tầm nhìn.

Cho phép tùy chỉnh:

- HUD scale.
- HUD opacity.
- HUD position khi phù hợp.
- Tắt từng thành phần.
- Bật tắt toàn bộ HUD.

==================================================
46. GIAO DIỆN CÁC MÀN HÌNH
==================================================

Xây dựng đầy đủ:

01. Splash screen.
02. Loading screen.
03. First-time setup.
04. Hardware detection.
05. Profile selection.
06. Main menu.
07. New journey.
08. Route selection.
09. Map selection.
10. Vehicle selection.
11. Garage.
12. Vehicle information.
13. Interior preview.
14. Weather selection.
15. Time selection.
16. Traffic selection.
17. Driving assistance.
18. Driving gameplay.
19. Pause menu.
20. In-game GPS.
21. Full map.
22. Driving lessons.
23. Practice yard.
24. Scenario selection.
25. Driving test.
26. Parking training.
27. Traffic sign library.
28. Traffic law reference.
29. Violation history.
30. Speed camera review.
31. Replay viewer.
32. Journey summary.
33. Driver profile.
34. Statistics.
35. Graphics settings.
36. Audio settings.
37. Controls.
38. Steering wheel calibration.
39. Accessibility.
40. Credits.
41. Exit confirmation.

Giao diện phải responsive với:

- 1280x720.
- 1366x768.
- 1600x900.
- 1920x1080.
- 1920x1200.
- 2560x1440.
- 3440x1440.
- 3840x2160.

Kiểm tra:

- Không tràn chữ.
- Không mất dấu tiếng Việt.
- Không chồng nút.
- Không cắt giao diện.
- Không có nút không hoạt động.
- Có trạng thái hover.
- Có trạng thái focus.
- Có trạng thái disabled.
- Có phản hồi khi nhấn.
- Có hỗ trợ bàn phím.
- Có nút quay lại.
- Có xác nhận khi thực hiện hành động xóa.

==================================================
47. THIẾT KẾ HÌNH ẢNH CHỦ ĐẠO
==================================================

Tên thương hiệu duy nhất:

CarSML

Tạo:

- Logo nguyên bản.
- Application icon.
- Windows executable icon.
- Installer icon.
- Splash artwork.
- Main menu design.
- Loading artwork.
- UI icon set.

Nếu có ảnh concept đính kèm, sử dụng ảnh đó làm tham khảo bố cục và màu sắc.

Thay mọi tên thương hiệu cũ bằng CarSML.

Bốn màn hình quan trọng nhất:

Màn hình thứ nhất:

Chọn tuyến đường.

Danh sách tuyến ở bên trái.

Bản đồ ở bên phải.

Đường đi highlight màu vàng cam.

Có nút tiếp tục rõ ràng.

Màn hình thứ hai:

Gara xe.

Xe 3D kích thước lớn ở giữa.

Môi trường gara có ánh sáng tự nhiên.

Dải thumbnail xe ở phía dưới.

Nút chọn xe ở phía phải.

Màn hình thứ ba:

Gameplay cockpit.

Tầm nhìn người lái.

Vô lăng và táp-lô chân thực.

Gương hoạt động.

Phía trước là đường cao tốc Việt Nam hoặc đường phố Việt Nam.

Màn hình GPS nằm trong xe.

Màn hình thứ tư:

Phạt nguội.

Khu vực xem lại sự kiện lớn.

Bảng thông tin hành vi ở bên phải.

Thanh thời gian replay phía dưới.

Có nút xem lại và tập lại.

Không sao chép giao diện của game khác.

==================================================
48. ASSET PIPELINE
==================================================

Tạo pipeline tạo và xử lý tài nguyên 3D trên Ubuntu.

Có thể sử dụng Blender ở chế độ background.

Xây dựng script:

tools/asset_pipeline/

Chức năng:

- Import models.
- Validate geometry.
- Fix normals.
- Normalize scale.
- Convert coordinate systems.
- Generate collision geometry.
- Generate LOD.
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

Không sử dụng asset paid khi chưa được tôi cho phép.

Nếu chưa có asset chất lượng cao:

- Tự dựng asset nguyên bản bằng procedural geometry hoặc Blender.
- Tạo asset đúng kích thước.
- Tạo material phù hợp.
- Tạo LOD.
- Tích hợp vào gameplay.
- Ghi nhận phần cần cải thiện chất lượng.

Không để toàn bộ game bằng hình hộp rồi tuyên bố đã hoàn thành.

File theo dõi:

ASSETS_TODO.md

Trước khi release 1.0, kiểm tra toàn bộ asset tạm.

==================================================
49. CÔNG CỤ LÀM MAP VÀ DEBUG
==================================================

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

==================================================
50. XỬ LÝ LỖI VÀ PHỤC HỒI
==================================================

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

==================================================
51. AUTOMATED TESTING
==================================================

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

cargo check --target x86_64-pc-windows-gnu

cargo build --locked --release --target x86_64-pc-windows-gnu

Điều chỉnh command theo workspace thực tế và crate có thể kiểm thử trên Linux.

Không bỏ qua lỗi bằng cách xóa test hoặc tắt tính năng cốt lõi.

==================================================
52. BENCHMARK VÀ KIỂM TRA HIỆU NĂNG
==================================================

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

==================================================
53. WINDOWS APPLICATION
==================================================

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

==================================================
54. INSTALLER VÀ PORTABLE RELEASE
==================================================

Tạo hai hình thức phát hành.

Hình thức 1:

Portable ZIP

Ví dụ:

CarSML-v1.0.0-win64.zip

Bên trong:

CarSML/
├── CarSML.exe
├── assets/
├── data/
├── maps/
├── licenses/
├── README-VI.txt
├── CHANGELOG.txt
└── DLL cần thiết nếu có quyền phân phối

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

==================================================
55. BUILD AUTOMATION
==================================================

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

Không tự động công khai sản phẩm ra Internet.

==================================================
56. RELEASE ARTIFACTS
==================================================

Thư mục dist cuối cùng cần chứa:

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

==================================================
57. LỘ TRÌNH TRIỂN KHAI
==================================================

Đây là roadmap bắt buộc theo hướng mỗi giai đoạn có sản phẩm chơi được.

Không xây dựng toàn bộ tính năng cùng lúc rồi mới thử chạy.

PHASE 0 - ENVIRONMENT AND TOOLCHAIN

- Khảo sát server.
- Kiểm tra repo.
- Tạo project.
- Cài dependency.
- Thiết lập Rust.
- Thiết lập cross compilation.
- Tạo cửa sổ game.
- Tạo scene 3D nhỏ.
- Build được Windows executable.
- Kiểm tra binary.

Deliverable:

CarSML-v0.0.1-win64.zip

PHASE 1 - FIRST DRIVE

- Mặt đường.
- Một chiếc xe.
- Physics cơ bản.
- Ga.
- Phanh.
- Đánh lái.
- Số lùi.
- Camera cabin.
- Camera ngoài.
- Táp-lô cơ bản.
- Input bàn phím.
- Menu cơ bản.
- Settings cơ bản.

Deliverable:

CarSML-v0.1.0-win64.zip

Người chơi phải có thể tự điều khiển xe trên Windows.

PHASE 2 - REALISTIC VEHICLE

- Nâng cấp vehicle dynamics.
- Suspension.
- Tire behavior.
- Hộp số.
- Engine simulation.
- Interior 3D.
- Gương.
- Đèn.
- Xi nhan.
- Gạt mưa.
- Gamepad.
- Điều chỉnh ghế.
- Cấu hình xe.

Deliverable:

CarSML-v0.2.0-win64.zip

PHASE 3 - VIETNAM FIRST ROUTE

Xây dựng đoạn đường đầu tiên dài khoảng 5-8 km mô phỏng hành lang Hà Nội - Hải Phòng.

Bao gồm:

- Bãi đỗ xe.
- Khu phố.
- Ngã tư.
- Đèn tín hiệu.
- Xe máy.
- Biển báo.
- Đường dẫn.
- Cao tốc.
- Camera giao thông.
- Lối ra.
- Đường địa phương.
- Điểm kết thúc.

Có ít nhất một nhánh người chơi có thể đi sai đường và GPS điều hướng lại.

Deliverable:

CarSML-v0.3.0-win64.zip

PHASE 4 - TRAFFIC AI

- Lane graph.
- Traffic spawning.
- Cars.
- Motorcycles.
- Trucks.
- Pedestrians.
- Traffic lights.
- Traffic density.
- Collision avoidance.
- Traffic behavior.

Deliverable:

CarSML-v0.4.0-win64.zip

PHASE 5 - VIETNAM TRAFFIC LAW

- Traffic rule engine.
- Sign database.
- Speed rules.
- Lane rules.
- Intersection rules.
- Violation detection.
- Penalties.
- Speed camera.
- Phạt nguội.
- Replay.
- Penalty review.

Deliverable:

CarSML-v0.5.0-win64.zip

PHASE 6 - TRAINING

- Driving school.
- Parking.
- Clutch training.
- Hill start.
- Highway training.
- Scenario engine.
- Scoring.
- Driver profile.
- Restart checkpoint.

Deliverable:

CarSML-v0.6.0-win64.zip

PHASE 7 - CONTENT EXPANSION

- Hoàn thiện tuyến Hà Nội - Hải Phòng.
- Tuyến quốc lộ thay thế.
- Tuyến Đà Nẵng - Huế.
- Đèo Hải Vân.
- Hầm Hải Vân.
- Ba xe khác nhau.
- Gara.
- Nhiên liệu.
- Trạm thu phí.
- Trạm dừng nghỉ.
- GPS nâng cao.
- Thời tiết.
- Ngày đêm.

Deliverable:

CarSML-v0.7.0-win64.zip

PHASE 8 - OPTIMIZATION

- Graphics presets.
- Streaming.
- LOD.
- Culling.
- Memory optimization.
- AI optimization.
- Mirror optimization.
- Shader optimization.
- Asset compression.
- Benchmark.
- Loading optimization.

Deliverable:

CarSML-v0.8.0-beta-win64.zip

PHASE 9 - POLISH

- Hoàn thiện UI.
- Hoàn thiện cabin.
- Hoàn thiện âm thanh có giấy phép.
- Hoàn thiện environment assets.
- Loại bỏ placeholder.
- Kiểm tra luật.
- Kiểm tra asset license.
- Kiểm tra replay.
- Kiểm tra save.
- Kiểm tra toàn bộ menu.
- Kiểm tra Windows installer.

Deliverable:

CarSML-v0.9.0-rc-win64.zip
CarSML-v0.9.0-rc-Setup.exe

PHASE 10 - PRODUCTION RELEASE

- Windows testing.
- Hardware testing.
- Minimum requirement verification.
- Full journey testing.
- Installer testing.
- Uninstaller testing.
- Offline testing.
- Performance report.
- Final documentation.
- Release packaging.

Deliverable:

CarSML-v1.0.0-win64.zip
CarSML-v1.0.0-Setup.exe

Chỉ phát hành bản 1.0 khi đáp ứng điều kiện kiểm thử.

Nếu thiếu môi trường Windows thực, duy trì trạng thái Release Candidate và ghi rõ bước kiểm tra còn thiếu.

==================================================
58. DEFINITION OF DONE
==================================================

Một tính năng chỉ được coi là hoàn thành khi:

- Có source code thực tế.
- Đã tích hợp vào project.
- Build thành công.
- Có thể tiếp cận từ gameplay hoặc giao diện phù hợp.
- Có xử lý lỗi.
- Có kiểm tra logic khi phù hợp.
- Không sử dụng mock data để giả kết quả.
- Không có nút bấm vô tác dụng.
- Có tài liệu khi cần.
- Có thông tin trạng thái kiểm thử.

Game chỉ được đánh dấu production-ready khi:

- Khởi động được trên Windows thực.
- Có thể chơi offline.
- Không cần cài development tool.
- Chọn được xe.
- Chọn được tuyến.
- Lái được từ điểm đầu đến điểm cuối.
- Physics hoạt động ổn định.
- Góc nhìn cabin hoạt động.
- Táp-lô hoạt động.
- Gương hoạt động.
- Traffic AI hoạt động.
- Luật giao thông đã được đối chiếu.
- Phạt nguội hoạt động.
- Replay hoạt động.
- Graphics settings hoạt động.
- Save và load hoạt động.
- Không còn lỗi crash nghiêm trọng đã biết.
- Không có placeholder ở các phần cốt lõi.
- Có installer.
- Có portable build.
- Có báo cáo kiểm thử.
- Có thông tin giấy phép asset.
- Có benchmark thực tế cho cấu hình được công bố.

==================================================
59. QUẢN LÝ TIẾN ĐỘ GIỮA NHIỀU PHIÊN CLAUDE CODE
==================================================

Đây là project lớn có thể cần nhiều phiên làm việc.

Bạn phải chủ động duy trì bộ nhớ dự án bằng file.

Tạo và cập nhật:

CLAUDE.md

PROJECT_STATE.md

STATUS.md

ROADMAP.md

TASKS.md

ARCHITECTURE.md

DECISIONS.md

BUGS.md

ASSETS_TODO.md

TEST_RESULTS.md

BUILD_STATUS.md

NEXT_SESSION.md

Mỗi khi bắt đầu phiên mới:

1. Đọc CLAUDE.md.
2. Đọc PROJECT_STATE.md.
3. Đọc STATUS.md.
4. Đọc NEXT_SESSION.md.
5. Kiểm tra Git status.
6. Kiểm tra các thay đổi hiện tại.
7. Kiểm tra build gần nhất.
8. Tiếp tục công việc đang dang dở.

Không tự ý tạo lại toàn bộ project từ đầu.

Không viết lại hệ thống đang hoạt động chỉ vì muốn thay đổi kiến trúc.

Giữ tính tương thích với dữ liệu và hệ thống đã có.

Sau mỗi milestone cập nhật:

- Current version.
- Current phase.
- Completed features.
- Partially completed features.
- Untested features.
- Failed tests.
- Known bugs.
- Build commands.
- Build artifacts.
- Current blockers.
- Next tasks.
- Files recently modified.
- Technical decisions.

Dùng trạng thái:

[ ] Not started
[~] In progress
[x] Implemented and verified
[!] Blocked
[?] Implemented but not verified

Không tự đánh dấu [x] nếu chỉ mới viết code nhưng chưa kiểm tra.

Khi context gần hết:

- Hoàn thành công việc nhỏ đang thực hiện nếu có thể.
- Lưu file.
- Ghi trạng thái.
- Ghi lệnh tiếp theo.
- Ghi lỗi còn tồn tại.
- Ghi chính xác phần công việc cần tiếp tục.

Phiên tiếp theo phải có thể tiếp tục dự án mà tôi không cần giải thích lại toàn bộ yêu cầu.

==================================================
60. BÁO CÁO SAU MỖI MILESTONE
==================================================

Sau mỗi milestone, báo cáo bằng tiếng Việt.

Nội dung:

Tên milestone.

Phiên bản hiện tại.

Các tính năng đã hoạt động.

Các tính năng chưa hoạt động.

Những file quan trọng đã tạo.

Kết quả build.

Kết quả test.

Kích thước executable.

Kích thước asset.

Kích thước bản ZIP.

Đường dẫn file trên server.

Những lỗi còn tồn tại.

Những phần chưa kiểm thử trên Windows.

Hướng dẫn tải bản build về Windows bằng SCP hoặc phương thức có sẵn.

Không tự tạo địa chỉ server, username hoặc thông tin đăng nhập giả.

Ví dụ hướng dẫn mẫu:

scp user@server:/path/to/CarSML/dist/CarSML-v0.1.0-win64.zip .

Tiếp tục sang milestone tiếp theo sau khi báo cáo nếu không có blocker thật sự.

Không yêu cầu tôi xác nhận từng bước nhỏ.

==================================================
61. NHỮNG ĐIỀU TUYỆT ĐỐI KHÔNG ĐƯỢC LÀM
==================================================

Không chỉ viết tài liệu rồi dừng.

Không chỉ đưa ra kiến trúc rồi yêu cầu tôi tự code.

Không tự đổi ngôn ngữ chính khỏi Rust.

Không chuyển game thành web app.

Không đưa Unity hoặc Unreal Engine vào project nếu chưa được đồng ý thay đổi công nghệ.

Không làm game 2D thay cho 3D.

Không dùng ảnh tĩnh để giả lập gameplay.

Không sử dụng hình hộp làm xe trong sản phẩm hoàn chỉnh.

Không để xe trượt trên mặt đường theo transform đơn giản.

Không sử dụng vật lý phụ thuộc FPS.

Không tạo bản đồ thẳng vô hạn rồi gọi đó là bản đồ Việt Nam.

Không tạo giao thông AI chạy xuyên nhau.

Không hardcode mọi quy định pháp luật trong source code.

Không bịa luật giao thông.

Không bịa mức phạt.

Không bịa dữ liệu bản đồ.

Không bịa FPS.

Không bịa kết quả test.

Không gọi build thành công là game hoàn chỉnh.

Không đưa asset không có quyền phân phối vào release.

Không để installer phụ thuộc môi trường phát triển.

Không yêu cầu cài development tool trên máy chơi game.

Không bỏ qua yêu cầu hỗ trợ cấu hình thấp.

Không loại bỏ chức năng quan trọng chỉ để tăng FPS.

Không public project khi chưa được phép.

Không tự ý xóa hoặc sửa dữ liệu không liên quan trên server.

Không thay đổi tên CarSML.

Không triển khai Android trong giai đoạn hiện tại.

==================================================
62. YÊU CẦU TRIỂN KHAI NGAY LẬP TỨC
==================================================

Bây giờ hãy bắt đầu trực tiếp phát triển CarSML.

Thực hiện theo thứ tự:

Bước 1.

Khảo sát thư mục hiện tại, source code hiện có và Ubuntu Server.

Bước 2.

Xác định tài nguyên server, quyền cài đặt, RAM, CPU và dung lượng còn trống.

Bước 3.

Lập kế hoạch ngắn gọn dựa trên tình trạng thực tế.

Bước 4.

Tạo các file quản lý tiến độ và kiến trúc project.

Bước 5.

Cài đặt hoặc chuẩn bị các dependency cần thiết trên Ubuntu.

Bước 6.

Khởi tạo Rust Cargo Workspace và engine.

Bước 7.

Thiết lập cross-compilation Windows x64.

Bước 8.

Tạo bản executable Windows đầu tiên có thể hiển thị cửa sổ và scene 3D.

Bước 9.

Kiểm tra pipeline build.

Bước 10.

Bắt đầu xây dựng bản First Drive có thể điều khiển xe.

Bước 11.

Tiếp tục các phase còn lại cho đến khi hoàn thành toàn bộ sản phẩm hoặc gặp blocker thực sự không thể tự giải quyết.

Ưu tiên tạo bản chơi được sớm nhất.

Mỗi lần thêm tính năng cần giữ cho project có khả năng build.

Không trả lời bằng một bài phân tích dài rồi kết thúc công việc.

Hãy sử dụng công cụ terminal và quyền truy cập filesystem của bạn để bắt đầu ngay.

Mục tiêu cuối cùng của dự án:

Tôi có thể tải CarSML từ Ubuntu Server về máy Windows, giải nén hoặc cài đặt, mở CarSML.exe, chọn chiếc xe mình muốn, chọn tuyến đường tại Việt Nam, ngồi vào ghế lái với táp-lô 3D chân thực và bắt đầu một hành trình có giao thông, luật lệ, thời tiết, phạt nguội và phong cảnh Việt Nam.

START IMPLEMENTATION NOW.