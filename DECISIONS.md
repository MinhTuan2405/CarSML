# Quyết định kỹ thuật

Các quyết định lớn về sản phẩm nằm ở mục 2 của [MASTER_PROMPT.md](tickets/master-prompt/MASTER_PROMPT.md). File này ghi quyết định khi làm.

## 2026-12-24: gdext 0.5.6 với API 4.7 trên Godot 4.8

Dùng crate `godot` `=0.5.6` từ crates.io, bật `api-4-7`. Bản này chưa có `api-4-8`, chỉ nhánh `master` có. Godot nạp được extension build
theo API cũ hơn, và smoke test đã chạy đúng trên runtime 4.8. Chọn bản phát hành thay vì ghim một commit git để `Cargo.lock` có checksum
và dễ nâng cấp. Khi crates.io có bản hỗ trợ `api-4-8`, hoặc khi cần API chỉ có ở 4.8, thì nâng lên.

## 2026-12-24: Build DLL bằng MinGW trong Docker

Server không có sudo nên MinGW và Wine nằm trong image dựng từ `scripts/docker/Dockerfile` (Ubuntu 26.04, ghim digest).

- Container mount toolchain Rust và cache cargo của máy, nên cả hai phía dùng đúng một bản Rust. Cargo chạy `--offline`, container không có mạng.
- `target/windows` tách khỏi `target/`: build script biên dịch trong container có thể không chạy được trên máy có glibc khác.
- Tag image lấy từ hash của Dockerfile, sửa Dockerfile là tự dựng lại. Gói apt không ghim bản, vì Ubuntu gỡ bản cũ khỏi kho.
- Script kiểm tra DLL không cần `libgcc`, `libwinpthread`, `libstdc++`, vì Windows không có sẵn.
- Script viết cho Docker rootless. Với Docker thường, file trong `target/windows` sẽ thuộc root.

## 2026-12-24: Thử bản Windows bằng Wine, headless

`CarSML.exe --headless --smoke-test` chạy bằng Wine trong container không có mạng, đặt trong thư mục `Trò chơi/CarSML`, gọi từ thư mục khác.
Cách này chứng minh exe mở được, tìm đúng PCK và DLL, hàm Rust chạy đúng. Nó không thay việc thử trên Windows thật: chưa đụng tới Vulkan
hay Direct3D, cửa sổ, âm thanh, tay cầm.

## 2026-12-24: Cảnh khởi động `boot.tscn`

`--smoke-test` phải chạy được trong bản đã xuất và không nạp model. Autoload không ngăn được cảnh chính nạp theo, nên cảnh chính là
`boot.tscn`, rồi mới chuyển sang `sample.tscn`. Smoke test gọi lớp Rust qua `ClassDB` để khi thiếu DLL thì báo FAIL, không hỏng script.

## 2026-12-24: Hai crate, `.so` bản dev và `.dll` bản release

Lõi và cầu nối là hai crate, chưa tách thêm. `.so` để thử dùng profile dev (`opt-level = 1`) để giữ kiểm tra tràn số và các kiểm tra chặt của
gdext; `.dll` cho người chơi dùng profile release. `carsml.gdextension` chỉ khai báo hai thư viện mà script có build. PCK để rời, không nhúng
vào exe.
