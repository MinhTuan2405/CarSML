#!/usr/bin/env bash
# Build DLL Rust bằng MinGW trong container rồi xuất build/windows/CarSML.exe bằng Godot headless.
# --dll-only: chỉ build DLL.
# --allow-missing-models: xuất cả khi thiếu game/models/ (bản để thử trên clone mới, không có hình xe; không đem phát hành).
source "$(dirname "$0")/lib.sh"
cd "$ROOT"
dll_only= allow_missing=
for arg in "$@"; do
  case $arg in
    --dll-only) dll_only=1 ;;
    --allow-missing-models) allow_missing=1 ;;
    *) die "Không hiểu tham số $arg" ;;
  esac
done
# Kiểm trước khi build để khỏi chờ rồi mới biết.
[[ $dll_only || $allow_missing ]] || require_models
target=${WINDOWS_TARGET_DIR:-$ROOT/target/windows}
mkdir -p "$target"
"$ROOT/scripts/setup-windows-target.sh"

step "Build DLL ($WINDOWS_TARGET)"
cargo fetch --locked
# Trong container mọi thứ nằm ở đường dẫn trung tính. --remap-path-prefix không đủ: tên ký hiệu của thư viện import (raw-dylib)
# được đặt theo đường dẫn file tạm trong thư mục target, nên phải giấu chính đường dẫn đó. Vì vậy trong container cũng không cần
# cờ remap, chỉ chuyển RUSTFLAGS của người dựng. Target riêng vì glibc trong container khác máy.
CARGO_ENCODED_RUSTFLAGS=$(IFS=$'\x1f'; echo "${extra_flags[*]}")
docker run --rm --network none -w /carsml \
  -v "$ROOT:/carsml" -v "$target:/carsml-target" -v "$CARGO_HOME:/cargo" -v "$RUSTUP_HOME:/rustup:ro" \
  -e CARGO_HOME=/cargo -e RUSTUP_HOME=/rustup -e CARGO_ENCODED_RUSTFLAGS -e CARGO_TARGET_DIR=/carsml-target \
  "$TOOLCHAIN_IMAGE" bash -euo pipefail -c '
    "$CARGO_HOME/bin/cargo" build --locked --offline --release --target "$1" -p carsml-godot
    dll=$CARGO_TARGET_DIR/$1/release/carsml_godot.dll
    imports=$(x86_64-w64-mingw32-objdump -p "$dll" | sed -n "s/.*DLL Name: //p")
    echo "DLL cần:" $imports
    # DLL của MinGW không có sẵn trên Windows, nếu cần tới thì máy người chơi không mở được game.
    ! grep -iE "libgcc|libwinpthread|libstdc" <<<"$imports"
  ' _ "$WINDOWS_TARGET" || die "Build DLL hỏng hoặc DLL cần thư viện MinGW"
mkdir -p game/bin
cp "$target/$WINDOWS_TARGET/release/carsml_godot.dll" game/bin/
if [[ $dll_only ]]; then exit 0; fi

step "Xuất CarSML.exe"
build_linux_lib
godot_import
mkdir -p "$WINDOWS_OUT"
rm -f "${WINDOWS_OUT:?}"/{CarSML.exe,CarSML.pck,carsml_godot.dll} "${WINDOWS_OUT:?}.stamp"
log=$LOG_DIR/export-windows.log
timeout 300 "$GODOT" --headless --path game --export-release Windows "$WINDOWS_OUT/CarSML.exe" >"$log" 2>&1 \
  || { tail -40 "$log"; die "Xuất bản Windows hỏng, xem $log"; }
# Godot có thể thoát 0 dù thiếu file, nên kiểm tra kết quả.
for f in CarSML.exe CarSML.pck carsml_godot.dll; do
  [[ -s $WINDOWS_OUT/$f ]] || { tail -40 "$log"; die "Thiếu $f sau khi xuất"; }
done
# CarSim đọc thông số xe từ thư mục data cạnh exe.
rm -rf "${WINDOWS_OUT:?}/data"
cp -r data "$WINDOWS_OUT/data"
# Đường vào chế độ an toàn khi driver làm game chết trước cả lúc đọc được --safe-mode; tham số như game/system/safe_mode.gd.
printf '%s\r\n' '@echo off' 'cd /d "%~dp0"' \
  'start "" CarSML.exe --rendering-method gl_compatibility --rendering-driver opengl3 --windowed --resolution 1280x720 -- --safe-mode' \
  >"$WINDOWS_OUT/CarSML-an-toan.bat"
cmp game/bin/carsml_godot.dll "$WINDOWS_OUT/carsml_godot.dll"
# package.sh chỉ dùng lại bản này khi dấu còn khớp. Bản thiếu model không được đánh dấu.
if (require_models) 2>/dev/null; then source_fingerprint >"$WINDOWS_OUT.stamp"; fi
ls -l "$WINDOWS_OUT"
